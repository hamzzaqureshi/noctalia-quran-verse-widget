--!nonstrict

-- Noctalia Quran Search Panel
-- Supports direct Surah:Ayah jumps, fuzzy Surah matching & ayah browsing, and full-text Quran search.

local Core = require("./quran_core.luau")

local PANEL_WIDTH = 500
local PANEL_HEIGHT = 480
local CONTENT_WIDTH = 472
local DEBOUNCE_MS = 380
local SEARCH_PAGE_SIZE = 15
local CHAPTER_PAGE_SIZE = 20

-- UI & Search State
local openGeneration = 0
local queryText = ""
local parsedQuery = { kind = "empty" }
local debounceDeadlineMs = nil
local activeRequestId = 0

local searching = false
local searchError = nil
local searchData = nil -- { query, totalResults, currentPage, totalPages, results }

local activeSurah = nil -- { number, name, ayahCount }
local chapterLoading = false
local chapterError = nil
local chapterData = nil -- { surah, currentPage, totalPages, totalRecords, results }

local selecting = false
local selectError = nil
local selectSeq = 0

local render -- forward declaration

local function nowMs()
    if noctalia.nowMs ~= nil then
        return noctalia.nowMs()
    end
    return os.time() * 1000
end

local function httpGet(url, callback)
    return noctalia.http({
        url = url,
        method = "GET",
        headers = { "Accept: application/json", "User-Agent: " .. Core.USER_AGENT },
    }, callback)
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

local function publishSelectedVerse(verseObj)
    if verseObj == nil then return end
    local ms = nowMs()
    if ms <= selectSeq then
        selectSeq = selectSeq + 1
    else
        selectSeq = ms
    end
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
end

local function selectVerse(surah, ayah, preloadedVerse)
    if selecting then return end
    selectError = nil

    if preloadedVerse ~= nil and preloadedVerse.hasTranslation ~= false and tostring(preloadedVerse.text or "") ~= "" then
        publishSelectedVerse(preloadedVerse)
        return
    end

    selecting = true
    render()

    Core.fetchVerseData(httpGet, noctalia.json.decode, surah, ayah, function(verseData, err)
        selecting = false
        if verseData ~= nil then
            publishSelectedVerse(verseData)
        else
            selectError = "Could not load " .. tostring(surah) .. ":" .. tostring(ayah) .. " (" .. tostring(err or "network") .. ")"
            render()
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
            searchData = data
            searchError = nil
        else
            searchError = "Search failed (" .. tostring(err or "network") .. ")"
        end
        render()
    end)
end

local function loadChapterPage(surahNum, surahName, ayahCount, page)
    cancelDebounce()
    activeRequestId = activeRequestId + 1
    local reqId = activeRequestId

    activeSurah = {
        number = surahNum,
        name = surahName or Core.SURAH_NAMES[surahNum] or ("Surah " .. tostring(surahNum)),
        ayahCount = ayahCount or Core.SURAH_VERSE_COUNTS[surahNum] or 1,
    }
    chapterLoading = true
    chapterError = nil
    selectError = nil
    render()

    Core.fetchSurahAyahsApi(httpGet, noctalia.json.decode, surahNum, page or 1, CHAPTER_PAGE_SIZE, function(data, err)
        if reqId ~= activeRequestId then return end
        chapterLoading = false
        if data ~= nil then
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
    else
        -- Direct verse reference or Surah match: clear stale text results while keeping instant local cards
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

    parsedQuery = Core.parseVerseQuery(queryText)

    if parsedQuery.kind == "verse" then
        selectVerse(parsedQuery.surah, parsedQuery.ayah, nil)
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
    searching = false
    cancelDebounce()
    render()
end

local function truncatePreview(text, maxLen)
    local clean = Core.cleanTranslation(text)
    if #clean <= maxLen then return clean end
    return clean:sub(1, maxLen - 1) .. "…"
end

local function makeCard(onClickFn, children, pad)
    return ui.column(
        {
            padding = pad or 10,
            radius = 10,
            fill = "surface_container",
            align = "stretch",
            gap = 4,
            onClick = onClickFn,
        },
        children
    )
end

local function makeVerseCard(v, badgeExtra)
    local title = string.format("%s %d:%d", v.surah or "", v.surahNumber or 1, v.number or 1)
    if badgeExtra ~= nil and badgeExtra ~= "" then
        title = title .. " · " .. badgeExtra
    end
    local preview = truncatePreview(v.text or "", 155)
    local cardChildren = {
        ui.row({ justify = "space_between", align = "center" }, {
            ui.label({
                text = title,
                fontSize = 13,
                fontWeight = "bold",
                color = "primary",
            }),
            ui.glyph({ name = "chevron-right", size = 14, color = "on_surface_variant" }),
        }),
    }
    if preview ~= "" then
        table.insert(cardChildren, ui.label({
            text = preview,
            fontSize = 12,
            color = "on_surface",
            maxWidth = CONTENT_WIDTH - 24,
        }))
    end
    return makeCard(function()
        selectVerse(v.surahNumber, v.number, v)
    end, cardChildren, 10)
end

local function makeSurahCard(s)
    return makeCard(function()
        loadChapterPage(s.number, s.name, s.ayahCount, 1)
    end, {
        ui.row({ justify = "space_between", align = "center" }, {
            ui.column({ gap = 2 }, {
                ui.label({
                    text = string.format("%d. Surah %s", s.number, s.name),
                    fontSize = 13,
                    fontWeight = "bold",
                    color = "primary",
                }),
                ui.label({
                    text = string.format("%d ayahs · Browse all ayahs", s.ayahCount),
                    fontSize = 11,
                    color = "on_surface_variant",
                }),
            }),
            ui.glyph({ name = "chevron-right", size = 16, color = "on_surface_variant" }),
        }),
    }, 10)
end

local function buildSurahBrowserBody()
    local items = {}

    -- Surah browser bar + quick Ayah jump
    table.insert(items, ui.row({ gap = 8, align = "center", justify = "space_between" }, {
        ui.button({
            glyph = "chevron-left",
            text = "Back",
            variant = "ghost",
            controlSize = "sm",
            onClick = function()
                activeSurah = nil
                chapterData = nil
                chapterError = nil
                render()
            end,
        }),
        ui.label({
            text = string.format("%d. %s (%d)", activeSurah.number, activeSurah.name, activeSurah.ayahCount),
            fontSize = 13,
            fontWeight = "bold",
            color = "primary",
        }),
        ui.input({
            key = "ayah_jump_" .. tostring(activeSurah.number),
            value = "",
            placeholder = "Ayah 1–" .. tostring(activeSurah.ayahCount),
            width = 112,
            onSubmit = function(val)
                local ayahNum = tonumber(Core.trim(val))
                if ayahNum == nil or ayahNum < 1 or ayahNum > activeSurah.ayahCount then
                    selectError = string.format("Enter ayah 1–%d for Surah %s.", activeSurah.ayahCount, activeSurah.name)
                    render()
                    return
                end
                selectVerse(activeSurah.number, math.floor(ayahNum), nil)
            end,
        }),
    }))

    if selectError ~= nil then
        table.insert(items, ui.label({ text = selectError, fontSize = 12, color = "primary", maxWidth = CONTENT_WIDTH }))
    end

    if chapterLoading then
        table.insert(items, ui.column({ padding = 20, align = "center" }, {
            ui.label({ text = "Loading ayahs…", fontSize = 13, color = "on_surface_variant" }),
        }))
        return items
    end

    if chapterError ~= nil then
        table.insert(items, ui.row({ gap = 8, align = "center" }, {
            ui.label({ text = chapterError, fontSize = 12, color = "on_surface_variant", maxWidth = CONTENT_WIDTH - 90 }),
            ui.button({
                text = "Retry",
                variant = "secondary",
                controlSize = "sm",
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
            ui.column({ gap = 6, align = "stretch" }, scrollChildren),
        }))

        if chapterData.totalPages > 1 then
            local cur = chapterData.currentPage
            local tot = chapterData.totalPages
            table.insert(items, ui.row({ justify = "space_between", align = "center" }, {
                ui.button({
                    glyph = "chevron-left",
                    text = "Prev",
                    variant = "ghost",
                    controlSize = "sm",
                    enabled = cur > 1,
                    onClick = function()
                        loadChapterPage(activeSurah.number, activeSurah.name, activeSurah.ayahCount, cur - 1)
                    end,
                }),
                ui.label({
                    text = string.format("Page %d of %d", cur, tot),
                    fontSize = 11,
                    color = "on_surface_variant",
                }),
                ui.button({
                    glyph = "chevron-right",
                    text = "Next",
                    variant = "ghost",
                    controlSize = "sm",
                    enabled = cur < tot,
                    onClick = function()
                        loadChapterPage(activeSurah.number, activeSurah.name, activeSurah.ayahCount, cur + 1)
                    end,
                }),
            }))
        end
    end

    return items
end

local function buildSearchBody()
    local items = {}

    if selectError ~= nil then
        table.insert(items, ui.label({ text = selectError, fontSize = 12, color = "primary", maxWidth = CONTENT_WIDTH }))
    end

    if selecting then
        table.insert(items, ui.label({ text = "Loading selected verse…", fontSize = 12, color = "primary" }))
    end

    if parsedQuery.kind == "empty" then
        table.insert(items, ui.label({
            text = "Try “73:19”, “Baqarah 255”, “Al-Mulk”, “Ayat al-Kursi”, or keywords like “patience”.",
            fontSize = 12,
            color = "on_surface_variant",
            maxWidth = CONTENT_WIDTH,
        }))
        local quickChildren = {}
        for _, q in ipairs(Core.QUICK_PICKS) do
            table.insert(quickChildren, makeCard(function()
                selectVerse(q.surah, q.ayah, nil)
            end, {
                ui.row({ justify = "space_between", align = "center" }, {
                    ui.row({ gap = 8, align = "center" }, {
                        ui.label({ text = q.title, fontSize = 13, fontWeight = "bold", color = "primary" }),
                        ui.label({ text = "· " .. q.subtitle, fontSize = 12, color = "on_surface_variant" }),
                    }),
                    ui.glyph({ name = "chevron-right", size = 14, color = "on_surface_variant" }),
                }),
            }, 9))
        end
        table.insert(items, ui.scroll({ flexGrow = 1, align = "stretch" }, {
            ui.column({ gap = 6, align = "stretch" }, quickChildren),
        }))
        return items
    end

    if parsedQuery.kind == "error" then
        table.insert(items, makeCard(nil, {
            ui.label({ text = parsedQuery.message, fontSize = 13, color = "primary", maxWidth = CONTENT_WIDTH - 24 }),
        }, 12))
        return items
    end

    local scrollChildren = {}

    -- Direct Verse Jump Card
    if parsedQuery.kind == "verse" then
        local jumpLabel = string.format("Go to Surah %s %d:%d", parsedQuery.surahName, parsedQuery.surah, parsedQuery.ayah)
        if parsedQuery.aliasLabel ~= nil then
            jumpLabel = jumpLabel .. " (" .. parsedQuery.aliasLabel .. ")"
        end
        table.insert(scrollChildren, makeCard(function()
            selectVerse(parsedQuery.surah, parsedQuery.ayah, nil)
        end, {
            ui.row({ justify = "space_between", align = "center" }, {
                ui.column({ gap = 2 }, {
                    ui.label({ text = jumpLabel, fontSize = 14, fontWeight = "bold", color = "primary" }),
                    ui.label({ text = "Press Enter or click to open this ayah on the widget", fontSize = 11, color = "on_surface_variant" }),
                }),
                ui.glyph({ name = "chevron-right", size = 16, color = "primary" }),
            }),
        }, 12))
    end

    -- Matching Surahs
    if parsedQuery.surahs ~= nil and #parsedQuery.surahs > 0 then
        table.insert(scrollChildren, ui.label({
            text = "Matching Surahs",
            fontSize = 11,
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
                controlSize = "sm",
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
            fontSize = 12,
            color = "primary",
        }))
    elseif searchError ~= nil then
        table.insert(scrollChildren, ui.row({ gap = 8, align = "center" }, {
            ui.label({ text = searchError, fontSize = 12, color = "on_surface_variant" }),
            ui.button({
                text = "Retry",
                variant = "secondary",
                controlSize = "sm",
                onClick = function()
                    runTextSearch(queryText, 1)
                end,
            }),
        }))
    elseif searchData ~= nil then
        if #searchData.results == 0 then
            table.insert(scrollChildren, ui.label({
                text = "No verses matched “" .. tostring(searchData.query) .. "”.",
                fontSize = 12,
                color = "on_surface_variant",
            }))
        else
            table.insert(scrollChildren, ui.label({
                text = string.format("%d results · Page %d of %d", searchData.totalResults, searchData.currentPage, searchData.totalPages),
                fontSize = 11,
                fontWeight = "bold",
                color = "on_surface_variant",
            }))
            for _, v in ipairs(searchData.results) do
                table.insert(scrollChildren, makeVerseCard(v))
            end
        end
    elseif parsedQuery.kind == "text" then
        table.insert(scrollChildren, ui.label({
            text = #Core.trim(queryText) < 3 and "Type at least 3 characters or press Enter to search." or "Press Enter to search.",
            fontSize = 12,
            color = "on_surface_variant",
        }))
    end

    table.insert(items, ui.scroll({ flexGrow = 1, align = "stretch" }, {
        ui.column({ gap = 6, align = "stretch" }, scrollChildren),
    }))

    if searchData ~= nil and searchData.totalPages > 1 and not searching then
        local cur = searchData.currentPage
        local tot = searchData.totalPages
        table.insert(items, ui.row({ justify = "space_between", align = "center" }, {
            ui.button({
                glyph = "chevron-left",
                text = "Prev",
                variant = "ghost",
                controlSize = "sm",
                enabled = cur > 1,
                onClick = function()
                    runTextSearch(searchData.query, cur - 1)
                end,
            }),
            ui.label({
                text = string.format("Page %d of %d", cur, tot),
                fontSize = 11,
                color = "on_surface_variant",
            }),
            ui.button({
                glyph = "chevron-right",
                text = "Next",
                variant = "ghost",
                controlSize = "sm",
                enabled = cur < tot,
                onClick = function()
                    runTextSearch(searchData.query, cur + 1)
                end,
            }),
        }))
    end

    return items
end

render = function()
    local bodyItems = activeSurah ~= nil and buildSurahBrowserBody() or buildSearchBody()

    local children = {
        -- Header
        ui.row({ justify = "space_between", align = "center" }, {
            ui.row({ gap = 8, align = "center" }, {
                ui.glyph({ name = "book", size = 18, color = "primary" }),
                ui.label({ text = "SEARCH QURAN", fontSize = 15, fontWeight = "bold", color = "primary" }),
            }),
            ui.button({
                glyph = "x",
                glyphSize = 14,
                width = 28,
                height = 28,
                variant = "ghost",
                tooltip = "Close search",
                onClick = function()
                    panel.close()
                end,
            }),
        }),

        -- Search Input Bar
        (function()
            local barChildren = {
                ui.input({
                    key = "quran_search_input_" .. tostring(openGeneration),
                    value = queryText,
                    placeholder = "73:19, Baqarah 255, Al-Mulk, or keywords…",
                    focus = true,
                    flexGrow = 1,
                    onChange = handleQueryChange,
                    onSubmit = handleQuerySubmit,
                }),
            }
            if queryText ~= "" then
                table.insert(barChildren, ui.button({
                    glyph = "x",
                    glyphSize = 13,
                    width = 28,
                    height = 30,
                    variant = "ghost",
                    tooltip = "Clear search",
                    onClick = clearSearch,
                }))
            end
            table.insert(barChildren, ui.button({
                glyph = "search",
                text = "Go",
                variant = "primary",
                controlSize = "sm",
                onClick = function()
                    handleQuerySubmit(queryText)
                end,
            }))
            return ui.row({ gap = 6, align = "center" }, barChildren)
        end)(),

        ui.separator({ thickness = 1, color = "outline", spacing = 1 }),
    }

    for _, item in ipairs(bodyItems) do
        table.insert(children, item)
    end

    panel.render(
        ui.column(
            {
                width = PANEL_WIDTH,
                height = PANEL_HEIGHT,
                padding = 14,
                gap = 8,
                justify = "start",
                align = "stretch",
            },
            children
        )
    )
end

function onOpen()
    openGeneration = openGeneration + 1
    selectError = nil
    selecting = false
    render()
end

function onClose()
    cancelDebounce()
end

function onFrameTick()
    if debounceDeadlineMs == nil then
        cancelDebounce()
        return
    end
    if nowMs() >= debounceDeadlineMs then
        cancelDebounce()
        if parsedQuery.kind == "text" and #Core.trim(queryText) >= 3 then
            runTextSearch(queryText, 1)
        end
    end
end
