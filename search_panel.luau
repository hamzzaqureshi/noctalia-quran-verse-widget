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
local MAX_CHAPTER_CACHE = 24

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
local widgetVerseFile = nil
local chapterCache = {}
local chapterCacheOrder = {}

-- O(1) LRU verse cache index (head = MRU, tail = LRU)
local verseCache = {}
local verseCacheNodes = {}
local verseCacheHead = nil
local verseCacheTail = nil
local verseCacheCount = 0
local verseCacheLoaded = false
local verseCacheDirty = false
local verseCacheFile = nil

local inFlightFetches = {}
local hoveredCardKey = nil
local allSurahsCatalog = nil
local lastSurahFilterKey = nil
local lastSurahFilterList = nil

local render -- forward declaration

local httpGet = Core.makeHttpGet(noctalia.http)

local function clampInputText(text)
    return Core.clampUtf8(tostring(text or ""), Core.MAX_QUERY_LEN)
end

local function nextMonotonicSeq(prevSeq)
    local ms = Core.nowMs(noctalia)
    if ms <= prevSeq then
        return prevSeq + 1
    end
    return ms
end

local function clearVerseCacheIndex()
    verseCacheNodes = {}
    verseCacheHead = nil
    verseCacheTail = nil
    verseCacheCount = 0
end

local function appendVerseNodeToTail(key)
    local node = { key = key, prev = verseCacheTail, next = nil }
    if verseCacheTail ~= nil then
        verseCacheTail.next = node
    else
        verseCacheHead = node
    end
    verseCacheTail = node
    verseCacheNodes[key] = node
    verseCacheCount = verseCacheCount + 1
end

local function moveVerseNodeToHead(node)
    if node == nil or node == verseCacheHead then
        return
    end
    if node.prev ~= nil then
        node.prev.next = node.next
    end
    if node.next ~= nil then
        node.next.prev = node.prev
    end
    if verseCacheTail == node then
        verseCacheTail = node.prev
    end
    node.prev = nil
    node.next = verseCacheHead
    if verseCacheHead ~= nil then
        verseCacheHead.prev = node
    end
    verseCacheHead = node
    if verseCacheTail == nil then
        verseCacheTail = node
    end
end

local function evictOldestVerseIfNeeded()
    while verseCacheCount > MAX_VERSE_CACHE and verseCacheTail ~= nil do
        local evicted = verseCacheTail
        verseCacheTail = evicted.prev
        if verseCacheTail ~= nil then
            verseCacheTail.next = nil
        else
            verseCacheHead = nil
        end
        evicted.prev = nil
        evicted.next = nil
        verseCacheNodes[evicted.key] = nil
        verseCache[evicted.key] = nil
        verseCacheCount = verseCacheCount - 1
    end
end

local function getVerseCacheOrder()
    local order = {}
    local cur = verseCacheHead
    while cur ~= nil do
        table.insert(order, cur.key)
        cur = cur.next
    end
    return order
end

local function saveRecentVerses()
    recentFile = Core.ensureDataPath(noctalia, recentFile, "search_recent.json")
    Core.writeJsonFile(noctalia, recentFile, { recent = Core.exportRecent(recentVerses) })
end

local function saveVerseCache()
    verseCacheFile = Core.ensureDataPath(noctalia, verseCacheFile, "verse_cache.json")
    verseCacheDirty = false
    Core.writeJsonFile(
        noctalia,
        verseCacheFile,
        { verses = Core.exportVerseCache(verseCache, getVerseCacheOrder(), MAX_VERSE_CACHE) }
    )
end

local function cacheVerse(v, persist)
    if v == nil or v.surahNumber == nil or v.number == nil then
        return
    end
    if v.hasTranslation == false or tostring(v.text or "") == "" then
        return
    end
    local key = Core.verseKeyString(v.surahNumber, v.number, v.endNumber)
    verseCache[key] = v
    verseCacheDirty = true

    local node = verseCacheNodes[key]
    if node ~= nil then
        moveVerseNodeToHead(node)
    else
        node = { key = key, prev = nil, next = verseCacheHead }
        if verseCacheHead ~= nil then
            verseCacheHead.prev = node
        end
        verseCacheHead = node
        if verseCacheTail == nil then
            verseCacheTail = node
        end
        verseCacheNodes[key] = node
        verseCacheCount = verseCacheCount + 1
        evictOldestVerseIfNeeded()
    end

    if persist then
        saveVerseCache()
    end
end

local function readWidgetSavedVerses()
    widgetVerseFile = Core.ensureDataPath(noctalia, widgetVerseFile, "verse.json")
    local decoded = Core.readJsonFile(noctalia, widgetVerseFile)
    if decoded == nil then
        return {}
    end
    local verses = {}
    if decoded.verse ~= nil then
        table.insert(verses, decoded.verse)
    end
    if decoded.todayVerse ~= nil then
        table.insert(verses, decoded.todayVerse)
    end
    if type(decoded.history) == "table" and type(decoded.history.items) == "table" then
        for _, hv in ipairs(decoded.history.items) do
            table.insert(verses, hv)
        end
    end
    return verses
end

local function loadRecentVerses()
    if recentLoaded then
        return
    end
    recentFile = Core.ensureDataPath(noctalia, recentFile, "search_recent.json")
    if recentFile == nil then
        return
    end
    recentLoaded = true
    local decoded = Core.readJsonFile(noctalia, recentFile)
    if decoded ~= nil and decoded.recent ~= nil then
        recentVerses = Core.importRecent(decoded.recent, MAX_RECENT_VERSES)
        for _, rv in ipairs(recentVerses) do
            local key = Core.verseKeyString(rv.surahNumber, rv.number, rv.endNumber)
            if verseCache[key] == nil then
                cacheVerse(rv, false)
            end
        end
    end
end

local function loadVerseCache()
    if verseCacheLoaded then
        return
    end
    verseCacheFile = Core.ensureDataPath(noctalia, verseCacheFile, "verse_cache.json")
    if verseCacheFile == nil then
        return
    end
    verseCacheLoaded = true
    local decoded = Core.readJsonFile(noctalia, verseCacheFile)
    if decoded ~= nil and decoded.verses ~= nil then
        local importedMap, importedOrder = Core.importVerseCache(decoded.verses, MAX_VERSE_CACHE)
        verseCache = importedMap
        clearVerseCacheIndex()
        for _, key in ipairs(importedOrder) do
            appendVerseNodeToTail(key)
        end
    end
    for _, hv in ipairs(readWidgetSavedVerses()) do
        if hv ~= nil and hv.surahNumber ~= nil and hv.number ~= nil then
            local key = Core.verseKeyString(hv.surahNumber, hv.number, hv.endNumber)
            if verseCache[key] == nil then
                cacheVerse(hv, false)
            end
        end
    end
end

local function getLocalFallbackVerses(query)
    local pool = {}
    for _, rv in ipairs(recentVerses) do
        table.insert(pool, rv)
    end
    for _, hv in ipairs(readWidgetSavedVerses()) do
        table.insert(pool, hv)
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
    debounceDeadlineMs = Core.nowMs(noctalia) + DEBOUNCE_MS
    if panel.setNeedsFrameTick ~= nil then
        panel.setNeedsFrameTick(true)
    end
end

local function recordRecentVerse(v)
    if v == nil or v.surahNumber == nil or v.number == nil then
        return
    end
    loadRecentVerses()
    local targetKey = Core.verseKeyString(v.surahNumber, v.number, v.endNumber)
    for i = #recentVerses, 1, -1 do
        local item = recentVerses[i]
        if Core.verseKeyString(item.surahNumber, item.number, item.endNumber) == targetKey then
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
    if noctalia.state == nil or noctalia.state.set == nil then
        return
    end
    loadingSeq = nextMonotonicSeq(loadingSeq)
    payloadTbl.seq = loadingSeq
    local encoded = noctalia.json.encode(payloadTbl)
    if encoded ~= nil then
        noctalia.state.set("verseLoading", encoded)
    end
end

local function publishSelectedVerse(verseObj)
    if verseObj == nil then
        return
    end

    selectSeq = nextMonotonicSeq(selectSeq)

    cacheVerse(verseObj, false)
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

    if verseCacheDirty then
        saveVerseCache()
    end
    recordRecentVerse(verseObj)
end

local function tryBuildCachedRange(surah, startAyah, endAyah)
    local items = {}
    for a = startAyah, endAyah do
        local single = verseCache[Core.verseKeyString(surah, a)]
        if single == nil or tostring(single.text or "") == "" then
            return nil
        end
        table.insert(items, single)
    end
    return Core.buildVerseRangeObject(surah, startAyah, endAyah, items)
end

local function ensureVerseFetch(surah, ayah, endAyah, callback, shouldCancelFn)
    loadVerseCache()
    local eNum = tonumber(endAyah)
    local isRange = (eNum ~= nil and eNum > (tonumber(ayah) or 1))
    local key = Core.verseKeyString(surah, ayah, eNum)

    if verseCache[key] ~= nil then
        if callback ~= nil then
            callback(verseCache[key], nil)
        end
        return
    end

    if isRange then
        local assembled = tryBuildCachedRange(tonumber(surah), tonumber(ayah), eNum)
        if assembled ~= nil then
            cacheVerse(assembled, true)
            if callback ~= nil then
                callback(assembled, nil)
            end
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
        end, shouldCancelFn)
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
    local key = Core.verseKeyString(surah, ayah, endAyah)
    if verseCache[key] ~= nil or inFlightFetches[key] ~= nil then
        return
    end
    ensureVerseFetch(surah, ayah, endAyah, function(verseData)
        if verseData ~= nil and parsedQuery.kind == "verse" then
            local curKey = Core.verseKeyString(parsedQuery.surah, parsedQuery.ayah, parsedQuery.endAyah)
            if curKey == key then
                render()
            end
        end
    end)
end

local function prewarmQuickPicks()
    loadVerseCache()
    local started = 0
    for _, q in ipairs(Core.QUICK_PICKS) do
        local key = Core.verseKeyString(q.surah, q.ayah)
        if verseCache[key] == nil and inFlightFetches[key] == nil then
            ensureVerseFetch(q.surah, q.ayah, nil, nil)
            started = started + 1
            if started >= 3 then
                break
            end
        end
    end
end

local function selectVerse(surah, ayah, preloadedVerse, endAyah)
    selectError = nil
    loadVerseCache()

    local key = Core.verseKeyString(surah, ayah, endAyah)
    local cached = preloadedVerse
    if cached == nil or cached.hasTranslation == false or tostring(cached.text or "") == "" then
        cached = verseCache[key]
        if cached == nil and endAyah ~= nil and tonumber(endAyah) > (tonumber(ayah) or 1) then
            cached = tryBuildCachedRange(tonumber(surah), tonumber(ayah), tonumber(endAyah))
        end
    end

    if cached ~= nil and cached.hasTranslation ~= false and tostring(cached.text or "") ~= "" then
        local cleanTxt = (cached.endNumber ~= nil and cached.endNumber > (cached.number or 1))
                and Core.cleanVerseLines(cached.text)
            or Core.cleanTranslation(cached.text)
        if cleanTxt ~= cached.text then
            cached = Core.buildVerseObject(cached.surahNumber, cached.number, cached.text, cached.endNumber)
        end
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
        if activeSelectTarget ~= key then
            return
        end
        activeSelectTarget = nil
        if verseData ~= nil then
            publishSelectedVerse(verseData)
        else
            notifyLoadingState({ error = "Could not load " .. key })
        end
    end, function()
        return activeSelectTarget ~= key
    end)
end

local function runTextSearch(rawText, page)
    local q = Core.clampQuery(rawText, Core.MAX_QUERY_LEN)
    if q == "" then
        return
    end

    cancelDebounce()
    activeRequestId = activeRequestId + 1
    local reqId = activeRequestId

    searching = true
    chapterLoading = false
    searchError = nil
    selectError = nil
    render()

    local encodeFn = noctalia.urlEncode or Core.urlEncode
    Core.searchVersesApi(httpGet, noctalia.json.decode, encodeFn, q, page or 1, SEARCH_PAGE_SIZE, function(data, err)
        if reqId ~= activeRequestId then
            return
        end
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
    searching = false
    chapterError = nil
    render()

    Core.fetchSurahAyahsApi(httpGet, noctalia.json.decode, surahNum, pg, CHAPTER_PAGE_SIZE, function(data, err)
        if reqId ~= activeRequestId then
            return
        end
        chapterLoading = false
        if data ~= nil then
            for _, v in ipairs(data.results or {}) do
                cacheVerse(v, false)
            end
            if chapterCache[cacheKey] == nil then
                table.insert(chapterCacheOrder, cacheKey)
            end
            chapterCache[cacheKey] = data
            while #chapterCacheOrder > MAX_CHAPTER_CACHE do
                local oldest = table.remove(chapterCacheOrder, 1)
                chapterCache[oldest] = nil
            end
            chapterData = data
            chapterError = nil
        else
            chapterError = "Failed to load Surah ayahs (" .. tostring(err or "network") .. ")"
        end
        render()
    end)
end

local function handleQueryChange(text)
    queryText = clampInputText(text)
    activeSurah = nil
    chapterData = nil
    chapterError = nil
    selectError = nil
    searchError = nil
    hoveredCardKey = nil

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
        activeRequestId = activeRequestId + 1
        searching = false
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
        queryText = clampInputText(text)
    else
        queryText = clampInputText(queryText)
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
        -- Render only on actual hover state transitions to avoid re-render loops.
        props.onHover = function(entering)
            if entering then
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
        table.insert(
            cardChildren,
            ui.markdown({
                text = preview,
                width = CONTENT_WIDTH - 32,
            })
        )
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

local function makeRetryRow(message, onRetry)
    return ui.row({ gap = 8, align = "center" }, {
        ui.label({
            text = message,
            fontSize = 14,
            color = "on_surface_variant",
            maxWidth = CONTENT_WIDTH - 100,
        }),
        ui.button({
            text = "Retry",
            variant = "secondary",
            controlSize = "md",
            onClick = onRetry,
        }),
    })
end

local function getFilteredSurahs(trimmed)
    if trimmed == "" then
        if allSurahsCatalog == nil then
            allSurahsCatalog = {}
            for i = 1, 114 do
                table.insert(allSurahsCatalog, {
                    number = i,
                    name = Core.SURAH_NAMES[i],
                    ayahCount = Core.SURAH_VERSE_COUNTS[i],
                })
            end
        end
        return allSurahsCatalog
    end
    if lastSurahFilterKey ~= trimmed then
        lastSurahFilterKey = trimmed
        lastSurahFilterList = Core.matchSurahs(trimmed, 114)
    end
    return lastSurahFilterList
end

local function buildSurahBrowserBody()
    local items = {}

    -- Surah browser bar + quick Ayah jump
    table.insert(
        items,
        ui.row({ gap = 10, align = "center", justify = "space_between" }, {
            ui.button({
                glyph = "chevron-left",
                text = "Back",
                variant = "ghost",
                controlSize = "md",
                onClick = function()
                    activeSurah = nil
                    chapterData = nil
                    chapterError = nil
                    hoveredCardKey = nil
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
                    local raw = Core.clampQuery(val, Core.MAX_QUERY_LEN)
                    if raw == "" then
                        return
                    end
                    local parsed = Core.parseVerseQuery(tostring(activeSurah.number) .. ":" .. raw)
                    if parsed.kind == "verse" then
                        selectVerse(parsed.surah, parsed.ayah, nil, parsed.endAyah)
                    else
                        local fallbackMsg = string.format(
                            "Enter ayah 1–%d or a range like 3-5.",
                            activeSurah.ayahCount
                        )
                        selectError = parsed.message or fallbackMsg
                        render()
                    end
                end,
            }),
        })
    )

    if selectError ~= nil then
        table.insert(
            items,
            ui.label({
                text = selectError,
                fontSize = 14,
                color = "primary",
                maxWidth = CONTENT_WIDTH,
            })
        )
    end

    if chapterLoading then
        table.insert(
            items,
            ui.column({ flexGrow = 1, justify = "center", align = "center" }, {
                ui.label({ text = "Loading ayahs…", fontSize = 15, color = "on_surface_variant" }),
            })
        )
        return items
    end

    if chapterError ~= nil then
        table.insert(
            items,
            makeRetryRow(chapterError, function()
                local curPage = (chapterData and chapterData.currentPage) or 1
                loadChapterPage(activeSurah.number, activeSurah.name, activeSurah.ayahCount, curPage)
            end)
        )
        return items
    end

    if chapterData ~= nil and chapterData.results ~= nil then
        local scrollChildren = {}
        for _, v in ipairs(chapterData.results) do
            table.insert(scrollChildren, makeVerseCard(v))
        end

        table.insert(
            items,
            ui.scroll({ flexGrow = 1, align = "stretch" }, {
                ui.column({ gap = 8, align = "stretch" }, scrollChildren),
            })
        )

        if chapterData.totalPages > 1 then
            local cur = chapterData.currentPage
            local tot = chapterData.totalPages
            table.insert(
                items,
                makePagerRow(cur, tot, function()
                    hoveredCardKey = nil
                    loadChapterPage(activeSurah.number, activeSurah.name, activeSurah.ayahCount, cur - 1)
                end, function()
                    hoveredCardKey = nil
                    loadChapterPage(activeSurah.number, activeSurah.name, activeSurah.ayahCount, cur + 1)
                end)
            )
        end
    end

    return items
end

local function buildAllSurahsBody()
    local items = {}
    local trimmed = Core.trim(queryText)
    local list = getFilteredSurahs(trimmed)

    if #list == 0 then
        table.insert(
            items,
            ui.column({ flexGrow = 1, justify = "center", align = "center" }, {
                ui.label({
                    text = "No Surah matched “" .. trimmed .. "”.",
                    fontSize = 15,
                    color = "on_surface_variant",
                    maxWidth = CONTENT_WIDTH,
                }),
            })
        )
        return items
    end

    local total = #list
    local totalPages = math.max(1, math.ceil(total / SURAH_PAGE_SIZE))
    if surahPage > totalPages then
        surahPage = totalPages
    end
    if surahPage < 1 then
        surahPage = 1
    end

    local startIdx = (surahPage - 1) * SURAH_PAGE_SIZE + 1
    local endIdx = math.min(total, startIdx + SURAH_PAGE_SIZE - 1)

    local cards = {}
    for i = startIdx, endIdx do
        table.insert(cards, makeSurahCard(list[i]))
    end

    table.insert(
        items,
        ui.label({
            text = string.format("%d %s · Click a Surah to browse ayahs", total, total == 1 and "Surah" or "Surahs"),
            fontSize = 13,
            fontWeight = "bold",
            color = "on_surface_variant",
        })
    )

    table.insert(
        items,
        ui.scroll({ flexGrow = 1, align = "stretch" }, {
            ui.column({ gap = 8, align = "stretch" }, cards),
        })
    )

    if totalPages > 1 then
        table.insert(
            items,
            makePagerRow(surahPage, totalPages, function()
                surahPage = surahPage - 1
                hoveredCardKey = nil
                render()
            end, function()
                surahPage = surahPage + 1
                hoveredCardKey = nil
                render()
            end)
        )
    end

    return items
end

local function buildEmptySearchItems(items)
    local scrollChildren = {}

    if #recentVerses > 0 then
        table.insert(
            scrollChildren,
            ui.row({ justify = "space_between", align = "center" }, {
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
            })
        )
        for _, rv in ipairs(recentVerses) do
            table.insert(scrollChildren, makeVerseCard(rv, "recent_"))
        end
    end

    table.insert(scrollChildren, sectionLabel("Quick Picks"))

    for _, q in ipairs(Core.QUICK_PICKS) do
        local qKey = "quick_" .. Core.verseKeyString(q.surah, q.ayah)
        local qHovered = (hoveredCardKey == qKey)
        table.insert(
            scrollChildren,
            makeCard(qKey, function()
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
            }, 13)
        )
    end

    table.insert(
        items,
        ui.scroll({ flexGrow = 1, align = "stretch" }, {
            ui.column({ gap = 8, align = "stretch" }, scrollChildren),
        })
    )

    table.insert(
        items,
        ui.label({
            text = "Examples: 73:19 · fatiha 3-5 · Baqarah 255 · Al-Mulk · patience",
            fontSize = 13,
            color = "on_surface_variant",
            maxWidth = CONTENT_WIDTH,
        })
    )
    return items
end

local function buildDirectJumpCard()
    local refStr = Core.verseKeyString(parsedQuery.surah, parsedQuery.ayah, parsedQuery.endAyah)
    local jumpLabel = string.format("Go to Surah %s %s", parsedQuery.surahName, refStr)
    if parsedQuery.aliasLabel ~= nil then
        jumpLabel = jumpLabel .. " (" .. parsedQuery.aliasLabel .. ")"
    end
    local cachedJump = verseCache[refStr]
    if cachedJump == nil and parsedQuery.endAyah ~= nil then
        cachedJump = tryBuildCachedRange(parsedQuery.surah, parsedQuery.ayah, parsedQuery.endAyah)
    end
    local subLabel = "Press Enter or click to open on the widget"
    if cachedJump ~= nil and cachedJump.text ~= "" then
        local cleanJump = (cachedJump.endNumber ~= nil and cachedJump.endNumber > (cachedJump.number or 1))
                and Core.cleanVerseLines(cachedJump.text)
            or Core.cleanTranslation(cachedJump.text)
        subLabel = Core.truncateMarkdownPreview(cleanJump, 120)
    end
    return makeCard("direct_jump", function()
        selectVerse(parsedQuery.surah, parsedQuery.ayah, cachedJump, parsedQuery.endAyah)
    end, {
        ui.row({ justify = "space_between", align = "center" }, {
            ui.column({ gap = 3 }, {
                ui.label({ text = jumpLabel, fontSize = 16, fontWeight = "bold", color = "primary" }),
                ui.label({
                    text = subLabel,
                    fontSize = 13,
                    color = cachedJump ~= nil and "on_surface" or "on_surface_variant",
                    maxWidth = CONTENT_WIDTH - 48,
                }),
            }),
            ui.glyph({ name = "chevron-right", size = 18, color = "primary" }),
        }),
    }, 14)
end

local function buildSearchBody()
    local items = {}

    if selectError ~= nil then
        table.insert(
            items,
            ui.label({
                text = selectError,
                fontSize = 14,
                color = "primary",
                maxWidth = CONTENT_WIDTH,
            })
        )
    end

    if selecting then
        table.insert(items, ui.label({ text = "Loading selected verse…", fontSize = 14, color = "primary" }))
    end

    if parsedQuery.kind == "empty" then
        return buildEmptySearchItems(items)
    end

    if parsedQuery.kind == "error" then
        table.insert(
            items,
            makeCard(nil, nil, {
                ui.label({
                    text = parsedQuery.message,
                    fontSize = 15,
                    color = "primary",
                    maxWidth = CONTENT_WIDTH - 28,
                }),
            }, 14)
        )
        return items
    end

    local scrollChildren = {}

    -- Direct Verse Jump Card
    if parsedQuery.kind == "verse" then
        table.insert(scrollChildren, buildDirectJumpCard())
    end

    -- Matching Surahs
    if parsedQuery.surahs ~= nil and #parsedQuery.surahs > 0 then
        table.insert(scrollChildren, sectionLabel("Matching Surahs"))
        for _, s in ipairs(parsedQuery.surahs) do
            table.insert(scrollChildren, makeSurahCard(s))
        end
        if parsedQuery.kind == "surah" and searchData == nil and not searching then
            table.insert(
                scrollChildren,
                ui.button({
                    glyph = "search",
                    text = "Search verse text for “" .. Core.trim(queryText) .. "”",
                    variant = "ghost",
                    controlSize = "md",
                    onClick = function()
                        runTextSearch(queryText, 1)
                    end,
                })
            )
        end
    end

    -- Full-Text Search Results
    if searching then
        table.insert(
            scrollChildren,
            ui.label({
                text = "Searching Quran…",
                fontSize = 14,
                color = "primary",
            })
        )
    elseif searchError ~= nil then
        table.insert(
            scrollChildren,
            makeRetryRow(searchError, function()
                runTextSearch(queryText, 1)
            end)
        )
    elseif searchData ~= nil then
        if #searchData.results == 0 then
            table.insert(
                scrollChildren,
                ui.label({
                    text = "No verses matched “" .. tostring(searchData.query) .. "”.",
                    fontSize = 14,
                    color = "on_surface_variant",
                    maxWidth = CONTENT_WIDTH,
                })
            )
        else
            local countText = string.format(
                "%d results · Page %d of %d",
                searchData.totalResults,
                searchData.currentPage,
                searchData.totalPages
            )
            if searchData.isOffline then
                local noun = searchData.totalResults == 1 and "match" or "matches"
                countText = string.format("%d offline cached %s", searchData.totalResults, noun)
            end
            table.insert(scrollChildren, sectionLabel(countText))
            for _, v in ipairs(searchData.results) do
                table.insert(scrollChildren, makeVerseCard(v))
            end
        end
    elseif parsedQuery.kind == "text" then
        local hint = #Core.trim(queryText) < 3
                and "Type at least 3 characters or press Enter to search."
            or "Press Enter to search."
        table.insert(
            scrollChildren,
            ui.label({
                text = hint,
                fontSize = 14,
                color = "on_surface_variant",
            })
        )
    end

    table.insert(
        items,
        ui.scroll({ flexGrow = 1, align = "stretch" }, {
            ui.column({ gap = 10, align = "stretch" }, scrollChildren),
        })
    )

    if searchData ~= nil and searchData.totalPages > 1 and not searching then
        local cur = searchData.currentPage
        local tot = searchData.totalPages
        table.insert(
            items,
            makePagerRow(cur, tot, function()
                hoveredCardKey = nil
                runTextSearch(searchData.query, cur - 1)
            end, function()
                hoveredCardKey = nil
                runTextSearch(searchData.query, cur + 1)
            end)
        )
    elseif searchData ~= nil and #searchData.results > 0 and not searching then
        table.insert(
            items,
            ui.label({
                text = "Click any result to open it on the widget · Esc to close",
                fontSize = 13,
                color = "on_surface_variant",
            })
        )
    end

    return items
end

local function renderSearchHeader()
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
        table.insert(
            barChildren,
            ui.button({
                key = "search_clear_btn",
                glyph = "x",
                text = "Clear",
                variant = "ghost",
                controlSize = "md",
                tooltip = "Clear search",
                onClick = clearSearch,
            })
        )
    end
    table.insert(
        barChildren,
        ui.button({
            key = "search_submit_btn",
            glyph = "search",
            text = "Search",
            variant = "primary",
            controlSize = "md",
            onClick = function()
                handleQuerySubmit(queryText)
            end,
        })
    )

    return {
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
                        activeRequestId = activeRequestId + 1
                        searching = false
                        chapterLoading = false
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
                        activeRequestId = activeRequestId + 1
                        searching = false
                        chapterLoading = false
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

    local children = renderSearchHeader()

    for _, item in ipairs(bodyItems) do
        table.insert(children, item)
    end

    panel.render(ui.column({
        flexGrow = 1,
        gap = 10,
        justify = "start",
        align = "stretch",
    }, children))
end

function onOpen()
    openGeneration = openGeneration + 1
    loadVerseCache()
    loadRecentVerses()
    selectError = nil
    hoveredCardKey = nil
    selecting = false
    searching = false
    chapterLoading = false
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
    if Core.nowMs(noctalia) >= debounceDeadlineMs then
        cancelDebounce()
        if viewMode == "search" and parsedQuery.kind == "text" and #Core.trim(queryText) >= 3 then
            runTextSearch(queryText, 1)
        end
    end
end
