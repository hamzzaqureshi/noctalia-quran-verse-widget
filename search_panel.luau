--!nonstrict

-- Noctalia Quran Search Panel
-- Supports direct Surah:Ayah jumps, 114-Surah browser with fuzzy filtering, and full-text search.

local Core = require("./quran_core.luau")

local CONTENT_WIDTH = 664
local DEBOUNCE_MS = 160
local SEARCH_PAGE_SIZE = 15
local CHAPTER_PAGE_SIZE = 25
local SURAH_PAGE_SIZE = 30
local MAX_RECENT_VERSES = 4
local MAX_VERSE_CACHE = 80

-- UI & Search State
local openGeneration = 0
local viewMode = "search" -- "search" | "surahs"
local queryText = ""
local parsedQuery = { kind = "empty" }
local debounceDeadlineMs = nil
local activeRequestId = 0

local searching = false
local searchError = nil
local searchData = nil -- { query, totalResults, currentPage, totalPages, results }

local activeSurah = nil -- { number, name, ayahCount }
local surahPage = 1
local chapterLoading = false
local chapterError = nil
local chapterData = nil -- { surah, currentPage, totalPages, totalRecords, results }

local selecting = false
local selectError = nil
local selectSeq = 0
local loadingSeq = 0
local activeSelectTarget = nil
local recentVerses = {}
local recentLoaded = false
local recentFile = nil
local chapterCache = {}
local verseCache = {}
local verseCacheOrder = {}
local verseCacheLoaded = false
local verseCacheDirty = false
local verseCacheFile = nil
local inFlightFetches = {}
local hoveredCardKey = nil

local render -- forward declaration

local function nowMs()
    if noctalia.nowMs ~= nil then
        return noctalia.nowMs()
    end
    return os.time() * 1000
end

local httpGet = Core.makeHttpGet(noctalia.http)

local function verseKey(surah, ayah, endAyah)
    local s = tonumber(surah) or 1
    local a = tonumber(ayah) or 1
    local e = tonumber(endAyah)
    if e ~= nil and e > a then
        return string.format("%d:%d-%d", s, a, e)
    end
    return string.format("%d:%d", s, a)
end

local function ensureDataPath(cachedPath, filename)
    if cachedPath ~= nil then return cachedPath end
    local dir = noctalia.pluginDataDir()
    if dir == nil then return nil end
    return dir .. "/" .. filename
end

local function writeJsonFile(path, tbl)
    if path == nil then return end
    local dir = noctalia.pluginDataDir()
    if dir ~= nil and noctalia.mkdirAll ~= nil then
        noctalia.mkdirAll(dir)
    end
    local encoded = noctalia.json.encode(tbl)
    if encoded ~= nil then
        noctalia.writeFile(path, encoded)
    end
end

local function saveRecentVerses()
    recentFile = ensureDataPath(recentFile, "search_recent.json")
    writeJsonFile(recentFile, { recent = Core.exportRecent(recentVerses) })
end

local function saveVerseCache()
    verseCacheFile = ensureDataPath(verseCacheFile, "verse_cache.json")
    verseCacheDirty = false
    writeJsonFile(verseCacheFile, { verses = Core.exportVerseCache(verseCache, verseCacheOrder, MAX_VERSE_CACHE) })
end

local function cacheVerse(v, persist)
    if v == nil or v.surahNumber == nil or v.number == nil then return end
    if v.hasTranslation == false or tostring(v.text or "") == "" then return end
    local key = verseKey(v.surahNumber, v.number, v.endNumber)
    verseCache[key] = v
    verseCacheDirty = true
    for i = #verseCacheOrder, 1, -1 do
        if verseCacheOrder[i] == key then
            table.remove(verseCacheOrder, i)
        end
    end
    table.insert(verseCacheOrder, 1, key)
    while #verseCacheOrder > MAX_VERSE_CACHE do
        local evicted = table.remove(verseCacheOrder)
        if evicted ~= nil then
            verseCache[evicted] = nil
        end
    end
    if persist then
        saveVerseCache()
    end
end

local function loadRecentVerses()
    if recentLoaded then return end
    recentFile = ensureDataPath(recentFile, "search_recent.json")
    if recentFile == nil then return end
    recentLoaded = true
    local raw = noctalia.readFile(recentFile)
    if raw == nil then return end
    local decoded = noctalia.json.decode(raw)
    if decoded ~= nil and decoded.recent ~= nil then
        recentVerses = Core.importRecent(decoded.recent, MAX_RECENT_VERSES)
        for _, rv in ipairs(recentVerses) do
            cacheVerse(rv, false)
        end
    end
end

local function loadVerseCache()
    if verseCacheLoaded then return end
    verseCacheFile = ensureDataPath(verseCacheFile, "verse_cache.json")
    if verseCacheFile == nil then return end
    verseCacheLoaded = true
    local raw = noctalia.readFile(verseCacheFile)
    if raw ~= nil then
        local decoded = noctalia.json.decode(raw)
        if decoded ~= nil and decoded.verses ~= nil then
            verseCache, verseCacheOrder = Core.importVerseCache(decoded.verses, MAX_VERSE_CACHE)
        end
    end
    local dir = noctalia.pluginDataDir()
    if dir ~= nil then
        local vRaw = noctalia.readFile(dir .. "/verse.json")
        if vRaw ~= nil then
            local vDec = noctalia.json.decode(vRaw)
            if vDec ~= nil then
                if vDec.verse ~= nil then cacheVerse(vDec.verse, false) end
                if vDec.todayVerse ~= nil then cacheVerse(vDec.todayVerse, false) end
                if vDec.history ~= nil and vDec.history.items ~= nil then
                    for _, hv in ipairs(vDec.history.items) do
                        cacheVerse(hv, false)
                    end
                end
            end
        end
    end
end

local function getLocalFallbackVerses(query)
    local pool = {}
    for _, rv in ipairs(recentVerses) do
        table.insert(pool, rv)
    end
    local dir = noctalia.pluginDataDir()
    if dir ~= nil then
        local raw = noctalia.readFile(dir .. "/verse.json")
        if raw ~= nil then
            local decoded = noctalia.json.decode(raw)
            if decoded ~= nil then
                if decoded.verse ~= nil then table.insert(pool, decoded.verse) end
                if decoded.todayVerse ~= nil then table.insert(pool, decoded.todayVerse) end
                if decoded.history ~= nil and decoded.history.items ~= nil then
                    for _, hv in ipairs(decoded.history.items) do
                        table.insert(pool, hv)
                    end
                end
            end
        end
    end
    return Core.searchLocalVerses(pool, query)
end

local function cancelDebounce()
    debounceDeadlineMs = nil
    if panel.setNeedsFrameTick ~= nil then
        panel.setNeedsFrameTick(false)
    end
end

local function scheduleDebounce()
    debounceDeadlineMs = nowMs() + DEBOUNCE_MS
    if panel.setNeedsFrameTick ~= nil then
        panel.setNeedsFrameTick(true)
    end
end

local function recordRecentVerse(v)
    if v == nil or v.surahNumber == nil or v.number == nil then return end
    loadRecentVerses()
    for i = #recentVerses, 1, -1 do
        local item = recentVerses[i]
        if item.surahNumber == v.surahNumber and item.number == v.number and item.endNumber == v.endNumber then
            table.remove(recentVerses, i)
        end
    end
    table.insert(recentVerses, 1, v)
    while #recentVerses > MAX_RECENT_VERSES do
        table.remove(recentVerses)
    end
    saveRecentVerses()
end

local function notifyLoadingState(payloadTbl)
    if noctalia.state == nil or noctalia.state.set == nil then return end
    local ms = nowMs()
    loadingSeq = (ms <= loadingSeq) and (loadingSeq + 1) or ms
    payloadTbl.seq = loadingSeq
    local encoded = noctalia.json.encode(payloadTbl)
    if encoded ~= nil then
        noctalia.state.set("verseLoading", encoded)
    end
end

local function publishSelectedVerse(verseObj)
    if verseObj == nil then return end

    local ms = nowMs()
    selectSeq = (ms <= selectSeq) and (selectSeq + 1) or ms

    if noctalia.state ~= nil and noctalia.state.set ~= nil then
        local payload = noctalia.json.encode({
            seq = selectSeq,
            verse = verseObj,
        })
        if payload ~= nil then
            noctalia.state.set("selectedVerse", payload)
        end
    end
    panel.close()

    cacheVerse(verseObj, true)
    recordRecentVerse(verseObj)
end

local function tryBuildCachedRange(surah, startAyah, endAyah)
    local items = {}
    for a = startAyah, endAyah do
        local single = verseCache[verseKey(surah, a)]
        if single == nil or tostring(single.text or "") == "" then
            return nil
        end
        table.insert(items, single)
    end
    return Core.buildVerseRangeObject(surah, startAyah, endAyah, items)
end

local function ensureVerseFetch(surah, ayah, endAyah, callback)
    loadVerseCache()
    local eNum = tonumber(endAyah)
    local isRange = (eNum ~= nil and eNum > (tonumber(ayah) or 1))
    local key = verseKey(surah, ayah, eNum)

    if verseCache[key] ~= nil then
        if callback ~= nil then callback(verseCache[key], nil) end
        return
    end

    if isRange then
        local assembled = tryBuildCachedRange(tonumber(surah), tonumber(ayah), eNum)
        if assembled ~= nil then
            cacheVerse(assembled, true)
            if callback ~= nil then callback(assembled, nil) end
            return
        end
    end

    if inFlightFetches[key] ~= nil then
        if callback ~= nil then
            table.insert(inFlightFetches[key], callback)
        end
        return
    end

    local waiters = {}
    if callback ~= nil then
        table.insert(waiters, callback)
    end
    inFlightFetches[key] = waiters

    if isRange then
        Core.fetchVerseRangeData(httpGet, noctalia.json.decode, surah, ayah, eNum, function(rangeRes, err)
            local pending = inFlightFetches[key]
            inFlightFetches[key] = nil
            local combined = rangeRes and rangeRes.combined or nil
            if rangeRes ~= nil then
                for _, item in ipairs(rangeRes.items or {}) do
                    cacheVerse(item, false)
                end
                if combined ~= nil then
                    cacheVerse(combined, false)
                end
            end
            if pending ~= nil then
                for _, fn in ipairs(pending) do
                    fn(combined, err)
                end
            end
        end)
    else
        Core.fetchVerseData(httpGet, noctalia.json.decode, surah, ayah, function(verseData, err)
            local pending = inFlightFetches[key]
            inFlightFetches[key] = nil
            if verseData ~= nil then
                cacheVerse(verseData, false)
            end
            if pending ~= nil then
                for _, fn in ipairs(pending) do
                    fn(verseData, err)
                end
            end
        end)
    end
end

local function prefetchVerse(surah, ayah, endAyah)
    local key = verseKey(surah, ayah, endAyah)
    if verseCache[key] ~= nil or inFlightFetches[key] ~= nil then return end
    ensureVerseFetch(surah, ayah, endAyah, function(verseData)
        if verseData ~= nil and parsedQuery.kind == "verse" and verseKey(parsedQuery.surah, parsedQuery.ayah, parsedQuery.endAyah) == key then
            render()
        end
    end)
end

local function prewarmQuickPicks()
    loadVerseCache()
    local started = 0
    for _, q in ipairs(Core.QUICK_PICKS) do
        local key = verseKey(q.surah, q.ayah)
        if verseCache[key] == nil and inFlightFetches[key] == nil then
            ensureVerseFetch(q.surah, q.ayah, nil, nil)
            started = started + 1
            if started >= 3 then break end
        end
    end
end

local function selectVerse(surah, ayah, preloadedVerse, endAyah)
    selectError = nil
    loadVerseCache()

    local key = verseKey(surah, ayah, endAyah)
    local cached = preloadedVerse
    if cached == nil or cached.hasTranslation == false or tostring(cached.text or "") == "" then
        cached = verseCache[key]
        if cached == nil and endAyah ~= nil and tonumber(endAyah) > (tonumber(ayah) or 1) then
            cached = tryBuildCachedRange(tonumber(surah), tonumber(ayah), tonumber(endAyah))
        end
    end

    if cached ~= nil and cached.hasTranslation ~= false and tostring(cached.text or "") ~= "" then
        activeSelectTarget = nil
        selecting = false
        publishSelectedVerse(cached)
        return
    end

    -- Close immediately (0ms perceived panel dismissal) and complete fetch via coalesced in-flight request
    activeSelectTarget = key
    selecting = false
    notifyLoadingState({ label = key })
    panel.close()

    ensureVerseFetch(surah, ayah, endAyah, function(verseData)
        if activeSelectTarget ~= key then return end
        activeSelectTarget = nil
        if verseData ~= nil then
            publishSelectedVerse(verseData)
        else
            notifyLoadingState({ error = "Could not load " .. key })
        end
    end)
end

local function runTextSearch(rawText, page)
    local q = Core.trim(rawText)
    if q == "" then return end

    cancelDebounce()
    activeRequestId = activeRequestId + 1
    local reqId = activeRequestId

    searching = true
    searchError = nil
    selectError = nil
    render()

    local encodeFn = noctalia.urlEncode or Core.urlEncode
    Core.searchVersesApi(httpGet, noctalia.json.decode, encodeFn, q, page or 1, SEARCH_PAGE_SIZE, function(data, err)
        if reqId ~= activeRequestId then return end
        searching = false
        if data ~= nil then
            for _, v in ipairs(data.results or {}) do
                cacheVerse(v, false)
            end
            searchData = data
            searchError = nil
        else
            local offlineHits = getLocalFallbackVerses(q)
            if #offlineHits > 0 then
                searchData = {
                    query = q,
                    totalResults = #offlineHits,
                    currentPage = 1,
                    totalPages = 1,
                    results = offlineHits,
                    isOffline = true,
                }
                searchError = nil
            else
                searchError = "Search failed (" .. tostring(err or "network") .. ")"
            end
        end
        render()
    end)
end

local function loadChapterPage(surahNum, surahName, ayahCount, page)
    cancelDebounce()
    activeRequestId = activeRequestId + 1
    local reqId = activeRequestId
    local pg = page or 1
    local cacheKey = tostring(surahNum) .. ":" .. tostring(pg)

    activeSurah = {
        number = surahNum,
        name = surahName or Core.SURAH_NAMES[surahNum] or ("Surah " .. tostring(surahNum)),
        ayahCount = ayahCount or Core.SURAH_VERSE_COUNTS[surahNum] or 1,
    }
    selectError = nil

    if chapterCache[cacheKey] ~= nil then
        chapterLoading = false
        chapterError = nil
        chapterData = chapterCache[cacheKey]
        render()
        return
    end

    chapterLoading = true
    chapterError = nil
    render()

    Core.fetchSurahAyahsApi(httpGet, noctalia.json.decode, surahNum, pg, CHAPTER_PAGE_SIZE, function(data, err)
        if reqId ~= activeRequestId then return end
        chapterLoading = false
        if data ~= nil then
            for _, v in ipairs(data.results or {}) do
                cacheVerse(v, false)
            end
            chapterCache[cacheKey] = data
            chapterData = data
            chapterError = nil
        else
            chapterError = "Failed to load Surah ayahs (" .. tostring(err or "network") .. ")"
        end
        render()
    end)
end

local function handleQueryChange(text)
    queryText = tostring(text or "")
    activeSurah = nil
    chapterData = nil
    chapterError = nil
    selectError = nil
    searchError = nil

    parsedQuery = Core.parseVerseQuery(queryText)

    if viewMode == "surahs" then
        surahPage = 1
        cancelDebounce()
        render()
        return
    end

    if parsedQuery.kind == "empty" or parsedQuery.kind == "error" then
        searchData = nil
        searching = false
        cancelDebounce()
    elseif parsedQuery.kind == "text" then
        if #Core.trim(queryText) >= 3 then
            scheduleDebounce()
        else
            cancelDebounce()
        end
    elseif parsedQuery.kind == "verse" then
        searchData = nil
        searching = false
        cancelDebounce()
        prefetchVerse(parsedQuery.surah, parsedQuery.ayah, parsedQuery.endAyah)
    else
        searchData = nil
        searching = false
        cancelDebounce()
    end

    render()
end

local function handleQuerySubmit(text)
    if text ~= nil then
        queryText = tostring(text)
    end
    cancelDebounce()
    selectError = nil

    if viewMode == "surahs" then
        local matches = Core.matchSurahs(queryText, 1)
        if #matches > 0 then
            local s = matches[1]
            loadChapterPage(s.number, s.name, s.ayahCount, 1)
        end
        return
    end

    parsedQuery = Core.parseVerseQuery(queryText)

    if parsedQuery.kind == "verse" then
        selectVerse(parsedQuery.surah, parsedQuery.ayah, nil, parsedQuery.endAyah)
    elseif parsedQuery.kind == "surah" and parsedQuery.surahs ~= nil and #parsedQuery.surahs > 0 then
        local s = parsedQuery.surahs[1]
        loadChapterPage(s.number, s.name, s.ayahCount, 1)
    elseif parsedQuery.kind == "text" then
        runTextSearch(parsedQuery.query, 1)
    else
        render()
    end
end

local function clearSearch()
    openGeneration = openGeneration + 1
    queryText = ""
    parsedQuery = { kind = "empty" }
    activeSurah = nil
    chapterData = nil
    chapterError = nil
    searchData = nil
    searchError = nil
    selectError = nil
    hoveredCardKey = nil
    searching = false
    cancelDebounce()
    render()
end

local function sectionLabel(text)
    return ui.label({
        text = text,
        fontSize = 13,
        fontWeight = "bold",
        color = "on_surface_variant",
    })
end

local function makeCard(hoverKey, onClickFn, children, pad)
    local isHovered = (hoverKey ~= nil and hoveredCardKey == hoverKey)
    local props = {
        padding = pad or 14,
        radius = 12,
        fill = isHovered and "surface_container_high" or "surface_container",
        border = isHovered and "primary/0.65" or "outline/0.25",
        borderWidth = 1,
        align = "stretch",
        gap = 6,
    }
    if onClickFn ~= nil then
        props.onClick = onClickFn
    end
    if hoverKey ~= nil then
        props.onHover = function(hovered)
            if hovered then
                if hoveredCardKey ~= hoverKey then
                    hoveredCardKey = hoverKey
                    render()
                end
            elseif hoveredCardKey == hoverKey then
                hoveredCardKey = nil
                render()
            end
        end
    end
    return ui.column(props, children)
end

local function makeVerseCard(v, keyPrefix)
    local ref = Core.formatVerseRef(v)
    local hoverKey = (keyPrefix or "verse_") .. ref
    local isHovered = (hoveredCardKey == hoverKey)
    local surahLabel = "Surah " .. tostring(v.surah or "")
    local rawPreview = v.highlightedText or Core.cleanTranslation(v.text or "")
    local preview = Core.truncateMarkdownPreview(rawPreview, 210)

    local cardChildren = {
        ui.row({ justify = "space_between", align = "center" }, {
            ui.row({ gap = 8, align = "center" }, {
                ui.label({
                    text = ref,
                    fontSize = 15,
                    fontWeight = "bold",
                    color = "primary",
                }),
                ui.label({
                    text = "· " .. surahLabel,
                    fontSize = 14,
                    color = "on_surface_variant",
                }),
            }),
            ui.glyph({
                name = "chevron-right",
                size = 18,
                color = isHovered and "primary" or "on_surface_variant",
            }),
        }),
    }

    if preview ~= "" then
        table.insert(cardChildren, ui.markdown({
            text = preview,
            width = CONTENT_WIDTH - 32,
        }))
    end

    return makeCard(hoverKey, function()
        selectVerse(v.surahNumber, v.number, v, v.endNumber)
    end, cardChildren, 14)
end

local function makeSurahCard(s)
    local hoverKey = "surah_" .. tostring(s.number)
    local isHovered = (hoveredCardKey == hoverKey)
    return makeCard(hoverKey, function()
        hoveredCardKey = nil
        loadChapterPage(s.number, s.name, s.ayahCount, 1)
    end, {
        ui.row({ justify = "space_between", align = "center" }, {
            ui.row({ gap = 12, align = "center" }, {
                ui.label({
                    text = string.format("%03d", s.number),
                    fontSize = 14,
                    fontWeight = "bold",
                    color = "primary",
                }),
                ui.column({ gap = 2 }, {
                    ui.label({
                        text = "Surah " .. s.name,
                        fontSize = 15,
                        fontWeight = "bold",
                        color = "on_surface",
                    }),
                    ui.label({
                        text = string.format("%d ayahs", s.ayahCount),
                        fontSize = 13,
                        color = "on_surface_variant",
                    }),
                }),
            }),
            ui.glyph({
                name = "chevron-right",
                size = 18,
                color = isHovered and "primary" or "on_surface_variant",
            }),
        }),
    }, 12)
end

local function makePagerRow(cur, tot, onPrev, onNext)
    return ui.row({ justify = "space_between", align = "center" }, {
        ui.button({
            glyph = "chevron-left",
            text = "Prev",
            variant = "ghost",
            controlSize = "md",
            enabled = cur > 1,
            onClick = onPrev,
        }),
        ui.label({
            text = string.format("Page %d of %d", cur, tot),
            fontSize = 13,
            color = "on_surface_variant",
        }),
        ui.button({
            glyph = "chevron-right",
            text = "Next",
            variant = "ghost",
            controlSize = "md",
            enabled = cur < tot,
            onClick = onNext,
        }),
    })
end

local function buildSurahBrowserBody()
    local items = {}

    -- Surah browser bar + quick Ayah jump
    table.insert(items, ui.row({ gap = 10, align = "center", justify = "space_between" }, {
        ui.button({
            glyph = "chevron-left",
            text = "Back",
            variant = "ghost",
            controlSize = "md",
            onClick = function()
                activeSurah = nil
                chapterData = nil
                chapterError = nil
                render()
            end,
        }),
        ui.label({
            text = string.format("%d. %s (%d)", activeSurah.number, activeSurah.name, activeSurah.ayahCount),
            fontSize = 15,
            fontWeight = "bold",
            color = "primary",
        }),
        ui.input({
            key = "ayah_jump_" .. tostring(activeSurah.number),
            value = "",
            placeholder = "e.g. 5 or 3-5",
            fontSize = 14,
            width = 145,
            onSubmit = function(val)
                local raw = Core.trim(val)
                if raw == "" then return end
                local parsed = Core.parseVerseQuery(tostring(activeSurah.number) .. ":" .. raw)
                if parsed.kind == "verse" then
                    selectVerse(parsed.surah, parsed.ayah, nil, parsed.endAyah)
                else
                    selectError = parsed.message or string.format("Enter ayah 1–%d or a range like 3-5.", activeSurah.ayahCount)
                    render()
                end
            end,
        }),
    }))

    if selectError ~= nil then
        table.insert(items, ui.label({ text = selectError, fontSize = 14, color = "primary", maxWidth = CONTENT_WIDTH }))
    end

    if chapterLoading then
        table.insert(items, ui.column({ flexGrow = 1, justify = "center", align = "center" }, {
            ui.label({ text = "Loading ayahs…", fontSize = 15, color = "on_surface_variant" }),
        }))
        return items
    end

    if chapterError ~= nil then
        table.insert(items, ui.row({ gap = 8, align = "center" }, {
            ui.label({ text = chapterError, fontSize = 14, color = "on_surface_variant", maxWidth = CONTENT_WIDTH - 100 }),
            ui.button({
                text = "Retry",
                variant = "secondary",
                controlSize = "md",
                onClick = function()
                    loadChapterPage(activeSurah.number, activeSurah.name, activeSurah.ayahCount, (chapterData and chapterData.currentPage) or 1)
                end,
            }),
        }))
        return items
    end

    if chapterData ~= nil and chapterData.results ~= nil then
        local scrollChildren = {}
        for _, v in ipairs(chapterData.results) do
            table.insert(scrollChildren, makeVerseCard(v))
        end

        table.insert(items, ui.scroll({ flexGrow = 1, align = "stretch" }, {
            ui.column({ gap = 8, align = "stretch" }, scrollChildren),
        }))

        if chapterData.totalPages > 1 then
            local cur = chapterData.currentPage
            local tot = chapterData.totalPages
            table.insert(items, makePagerRow(
                cur,
                tot,
                function()
                    loadChapterPage(activeSurah.number, activeSurah.name, activeSurah.ayahCount, cur - 1)
                end,
                function()
                    loadChapterPage(activeSurah.number, activeSurah.name, activeSurah.ayahCount, cur + 1)
                end
            ))
        end
    end

    return items
end

local function buildAllSurahsBody()
    local items = {}
    local trimmed = Core.trim(queryText)
    local list = {}

    if trimmed == "" then
        for i = 1, 114 do
            table.insert(list, {
                number = i,
                name = Core.SURAH_NAMES[i],
                ayahCount = Core.SURAH_VERSE_COUNTS[i],
            })
        end
    else
        list = Core.matchSurahs(trimmed, 114)
    end

    if #list == 0 then
        table.insert(items, ui.column({ flexGrow = 1, justify = "center", align = "center" }, {
            ui.label({ text = "No Surah matched “" .. trimmed .. "”.", fontSize = 15, color = "on_surface_variant" }),
        }))
        return items
    end

    local total = #list
    local totalPages = math.max(1, math.ceil(total / SURAH_PAGE_SIZE))
    if surahPage > totalPages then surahPage = totalPages end
    if surahPage < 1 then surahPage = 1 end

    local startIdx = (surahPage - 1) * SURAH_PAGE_SIZE + 1
    local endIdx = math.min(total, startIdx + SURAH_PAGE_SIZE - 1)

    local cards = {}
    for i = startIdx, endIdx do
        table.insert(cards, makeSurahCard(list[i]))
    end

    table.insert(items, ui.label({
        text = string.format("%d %s · Click a Surah to browse ayahs", total, total == 1 and "Surah" or "Surahs"),
        fontSize = 13,
        fontWeight = "bold",
        color = "on_surface_variant",
    }))

    table.insert(items, ui.scroll({ flexGrow = 1, align = "stretch" }, {
        ui.column({ gap = 8, align = "stretch" }, cards),
    }))

    if totalPages > 1 then
        table.insert(items, makePagerRow(
            surahPage,
            totalPages,
            function()
                surahPage = surahPage - 1
                hoveredCardKey = nil
                render()
            end,
            function()
                surahPage = surahPage + 1
                hoveredCardKey = nil
                render()
            end
        ))
    end

    return items
end

local function buildSearchBody()
    local items = {}

    if selectError ~= nil then
        table.insert(items, ui.label({ text = selectError, fontSize = 14, color = "primary", maxWidth = CONTENT_WIDTH }))
    end

    if selecting then
        table.insert(items, ui.label({ text = "Loading selected verse…", fontSize = 14, color = "primary" }))
    end

    if parsedQuery.kind == "empty" then
        local scrollChildren = {}

        if #recentVerses > 0 then
            table.insert(scrollChildren, ui.row({ justify = "space_between", align = "center" }, {
                sectionLabel("Recent"),
                ui.button({
                    text = "Clear recent",
                    variant = "ghost",
                    controlSize = "sm",
                    tooltip = "Clear recent verses",
                    onClick = function()
                        recentVerses = {}
                        hoveredCardKey = nil
                        saveRecentVerses()
                        render()
                    end,
                }),
            }))
            for _, rv in ipairs(recentVerses) do
                table.insert(scrollChildren, makeVerseCard(rv, "recent_"))
            end
        end

        table.insert(scrollChildren, sectionLabel("Quick Picks"))

        for _, q in ipairs(Core.QUICK_PICKS) do
            local qKey = "quick_" .. tostring(q.surah) .. ":" .. tostring(q.ayah)
            local qHovered = (hoveredCardKey == qKey)
            table.insert(scrollChildren, makeCard(qKey, function()
                selectVerse(q.surah, q.ayah, nil)
            end, {
                ui.row({ justify = "space_between", align = "center" }, {
                    ui.row({ gap = 8, align = "center" }, {
                        ui.label({ text = q.title, fontSize = 15, fontWeight = "bold", color = "primary" }),
                        ui.label({ text = "· " .. q.subtitle, fontSize = 14, color = "on_surface_variant" }),
                    }),
                    ui.glyph({
                        name = "chevron-right",
                        size = 18,
                        color = qHovered and "primary" or "on_surface_variant",
                    }),
                }),
            }, 13))
        end

        table.insert(items, ui.scroll({ flexGrow = 1, align = "stretch" }, {
            ui.column({ gap = 8, align = "stretch" }, scrollChildren),
        }))

        table.insert(items, ui.label({
            text = "Examples: 73:19 · fatiha 3-5 · Baqarah 255 · Al-Mulk · patience",
            fontSize = 13,
            color = "on_surface_variant",
            maxWidth = CONTENT_WIDTH,
        }))
        return items
    end

    if parsedQuery.kind == "error" then
        table.insert(items, makeCard(nil, nil, {
            ui.label({ text = parsedQuery.message, fontSize = 15, color = "primary", maxWidth = CONTENT_WIDTH - 28 }),
        }, 14))
        return items
    end

    local scrollChildren = {}

    -- Direct Verse Jump Card
    if parsedQuery.kind == "verse" then
        local refStr = parsedQuery.endAyah ~= nil
            and string.format("%d:%d-%d", parsedQuery.surah, parsedQuery.ayah, parsedQuery.endAyah)
            or string.format("%d:%d", parsedQuery.surah, parsedQuery.ayah)
        local jumpLabel = string.format("Go to Surah %s %s", parsedQuery.surahName, refStr)
        if parsedQuery.aliasLabel ~= nil then
            jumpLabel = jumpLabel .. " (" .. parsedQuery.aliasLabel .. ")"
        end
        local cachedJump = verseCache[verseKey(parsedQuery.surah, parsedQuery.ayah, parsedQuery.endAyah)]
        if cachedJump == nil and parsedQuery.endAyah ~= nil then
            cachedJump = tryBuildCachedRange(parsedQuery.surah, parsedQuery.ayah, parsedQuery.endAyah)
        end
        local subLabel = (cachedJump ~= nil and cachedJump.text ~= "")
            and Core.truncateMarkdownPreview(cachedJump.text, 120)
            or "Press Enter or click to open on the widget"
        table.insert(scrollChildren, makeCard("direct_jump", function()
            selectVerse(parsedQuery.surah, parsedQuery.ayah, cachedJump, parsedQuery.endAyah)
        end, {
            ui.row({ justify = "space_between", align = "center" }, {
                ui.column({ gap = 3 }, {
                    ui.label({ text = jumpLabel, fontSize = 16, fontWeight = "bold", color = "primary" }),
                    ui.label({ text = subLabel, fontSize = 13, color = cachedJump ~= nil and "on_surface" or "on_surface_variant", maxWidth = CONTENT_WIDTH - 48 }),
                }),
                ui.glyph({ name = "chevron-right", size = 18, color = "primary" }),
            }),
        }, 14))
    end

    -- Matching Surahs
    if parsedQuery.surahs ~= nil and #parsedQuery.surahs > 0 then
        table.insert(scrollChildren, ui.label({
            text = "Matching Surahs",
            fontSize = 13,
            fontWeight = "bold",
            color = "on_surface_variant",
        }))
        for _, s in ipairs(parsedQuery.surahs) do
            table.insert(scrollChildren, makeSurahCard(s))
        end
        if parsedQuery.kind == "surah" and searchData == nil and not searching then
            table.insert(scrollChildren, ui.button({
                glyph = "search",
                text = "Search verse text for “" .. Core.trim(queryText) .. "”",
                variant = "ghost",
                controlSize = "md",
                onClick = function()
                    runTextSearch(queryText, 1)
                end,
            }))
        end
    end

    -- Full-Text Search Results
    if searching then
        table.insert(scrollChildren, ui.label({
            text = "Searching Quran…",
            fontSize = 14,
            color = "primary",
        }))
    elseif searchError ~= nil then
        table.insert(scrollChildren, ui.row({ gap = 8, align = "center" }, {
            ui.label({ text = searchError, fontSize = 14, color = "on_surface_variant" }),
            ui.button({
                text = "Retry",
                variant = "secondary",
                controlSize = "md",
                onClick = function()
                    runTextSearch(queryText, 1)
                end,
            }),
        }))
    elseif searchData ~= nil then
        if #searchData.results == 0 then
            table.insert(scrollChildren, ui.label({
                text = "No verses matched “" .. tostring(searchData.query) .. "”.",
                fontSize = 14,
                color = "on_surface_variant",
            }))
        else
            local countText = string.format("%d results · Page %d of %d", searchData.totalResults, searchData.currentPage, searchData.totalPages)
            if searchData.isOffline then
                countText = string.format("%d offline cached %s", searchData.totalResults, searchData.totalResults == 1 and "match" or "matches")
            end
            table.insert(scrollChildren, sectionLabel(countText))
            for _, v in ipairs(searchData.results) do
                table.insert(scrollChildren, makeVerseCard(v))
            end
        end
    elseif parsedQuery.kind == "text" then
        table.insert(scrollChildren, ui.label({
            text = #Core.trim(queryText) < 3 and "Type at least 3 characters or press Enter to search." or "Press Enter to search.",
            fontSize = 14,
            color = "on_surface_variant",
        }))
    end

    table.insert(items, ui.scroll({ flexGrow = 1, align = "stretch" }, {
        ui.column({ gap = 10, align = "stretch" }, scrollChildren),
    }))

    if searchData ~= nil and searchData.totalPages > 1 and not searching then
        local cur = searchData.currentPage
        local tot = searchData.totalPages
        table.insert(items, makePagerRow(
            cur,
            tot,
            function()
                runTextSearch(searchData.query, cur - 1)
            end,
            function()
                runTextSearch(searchData.query, cur + 1)
            end
        ))
    elseif searchData ~= nil and #searchData.results > 0 and not searching then
        table.insert(items, ui.label({
            text = "Click any result to open it on the widget · Esc to close",
            fontSize = 13,
            color = "on_surface_variant",
        }))
    end

    return items
end

render = function()
    local bodyItems
    if activeSurah ~= nil then
        bodyItems = buildSurahBrowserBody()
    elseif viewMode == "surahs" then
        bodyItems = buildAllSurahsBody()
    else
        bodyItems = buildSearchBody()
    end

    local barChildren = {
        ui.input({
            key = "quran_search_input_" .. tostring(openGeneration),
            value = queryText,
            placeholder = viewMode == "surahs"
                and "Filter Surahs by name or number…"
                or "73:19, fatiha 3-5, Baqarah 255, or keywords…",
            fontSize = 15,
            focus = true,
            flexGrow = 1,
            onChange = handleQueryChange,
            onSubmit = handleQuerySubmit,
        }),
    }
    if queryText ~= "" then
        table.insert(barChildren, ui.button({
            key = "search_clear_btn",
            glyph = "x",
            text = "Clear",
            variant = "ghost",
            controlSize = "md",
            tooltip = "Clear search",
            onClick = clearSearch,
        }))
    end
    table.insert(barChildren, ui.button({
        key = "search_submit_btn",
        glyph = "search",
        text = "Search",
        variant = "primary",
        controlSize = "md",
        onClick = function()
            handleQuerySubmit(queryText)
        end,
    }))

    local children = {
        -- Header with mode switcher
        ui.row({ justify = "space_between", align = "center" }, {
            ui.row({ gap = 10, align = "center" }, {
                ui.glyph({ name = "book", size = 22, color = "primary" }),
                ui.label({ text = "QURAN SEARCH", fontSize = 18, fontWeight = "bold", color = "primary" }),
            }),
            ui.row({ gap = 6, align = "center" }, {
                ui.button({
                    text = "Search",
                    variant = viewMode == "search" and activeSurah == nil and "secondary" or "ghost",
                    controlSize = "md",
                    onClick = function()
                        viewMode = "search"
                        activeSurah = nil
                        hoveredCardKey = nil
                        handleQueryChange(queryText)
                    end,
                }),
                ui.button({
                    text = "114 Surahs",
                    variant = (viewMode == "surahs" or activeSurah ~= nil) and "secondary" or "ghost",
                    controlSize = "md",
                    onClick = function()
                        viewMode = "surahs"
                        activeSurah = nil
                        hoveredCardKey = nil
                        cancelDebounce()
                        render()
                    end,
                }),
                ui.button({
                    glyph = "x",
                    glyphSize = 16,
                    width = 32,
                    height = 32,
                    variant = "ghost",
                    tooltip = "Close (Esc)",
                    onClick = function()
                        panel.close()
                    end,
                }),
            }),
        }),

        -- Search Input Bar
        ui.row({ gap = 8, align = "center" }, barChildren),

        ui.separator({ thickness = 1, color = "outline", spacing = 2 }),
    }

    for _, item in ipairs(bodyItems) do
        table.insert(children, item)
    end

    panel.render(
        ui.column(
            {
                flexGrow = 1,
                gap = 10,
                justify = "start",
                align = "stretch",
            },
            children
        )
    )
end

function onOpen()
    openGeneration = openGeneration + 1
    loadRecentVerses()
    loadVerseCache()
    selectError = nil
    hoveredCardKey = nil
    selecting = false
    render()
    prewarmQuickPicks()
end

function onClose()
    hoveredCardKey = nil
    cancelDebounce()
    if verseCacheDirty then
        saveVerseCache()
    end
end

function onFrameTick()
    if debounceDeadlineMs == nil then
        cancelDebounce()
        return
    end
    if nowMs() >= debounceDeadlineMs then
        cancelDebounce()
        if viewMode == "search" and parsedQuery.kind == "text" and #Core.trim(queryText) >= 3 then
            runTextSearch(queryText, 1)
        end
    end
end
