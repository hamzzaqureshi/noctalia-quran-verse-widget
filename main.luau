--!nonstrict

-- Daily Quran Verse Desktop Widget
-- Author: Hamza Qureshi (hamzzaqureshi)
-- License: MIT

local Core = require("./quran_core.luau")

local FETCH_DEBOUNCE = 30
local REFRESH_COOLDOWN = 1
local ERROR_RETRY_AFTER = 90
local NOTICE_SECONDS = 1.5
local WIDTH, HEIGHT = 420, 260
local SEARCH_PANEL_ID = "hamzzaqureshi/quran-verse:search"

math.randomseed(os.time())

local ERROR_TEXTS = {
    network = "Network error",
    http429 = "Rate limited — please wait",
    http503 = "Server busy",
    http = "API error",
    json = "Malformed response",
    invalid = "Invalid response",
    start = "Failed to start request",
}

-- State
local verse = nil
local todayVerse = nil
local isRandomMode = false
local loading = false
local cachedDay = nil
local lastFetchClock = nil
local lastPollClock = nil
local lastErrorTime = nil
local errorKind = nil
local notice = nil
local noticeUntil = nil
local manualPending = false
local dataFile = nil
local lastHandledSearchSeq = nil
local lastHandledLoadingSeq = nil

local history = Core.createHistory(50)

local DEFAULT_OFFLINE_VERSE = {
    surah = "Al-Fatihah",
    surahNumber = 1,
    number = 1,
    text = "In the Name of Allah, the Most Beneficent, the Most Merciful.",
    author = "Hilali-Khan",
    url = "https://quran.com/1:1",
}

-- Instant Refresh Prefetch Pool
local prefetchPool = {}
local isPrefetching = false

local render -- forward declaration
local refillPrefetchPool -- forward declaration
local fetchDailyVerse -- forward declaration

local function todayKey()
    return os.date("%Y-%j")
end

local function isCurrentVerseToday()
    if verse == nil or todayVerse == nil then return false end
    return verse.surahNumber == todayVerse.surahNumber and verse.number == todayVerse.number and verse.endNumber == nil
end

local function saveVerse(key)
    if dataFile == nil or verse == nil then return end
    local dir = noctalia.pluginDataDir()
    if dir ~= nil and noctalia.mkdirAll ~= nil then
        noctalia.mkdirAll(dir)
    end
    local encoded = noctalia.json.encode({
        day = key or cachedDay,
        verse = verse,
        todayVerse = todayVerse,
        history = Core.exportHistory(history),
    })
    if encoded ~= nil then
        noctalia.writeFile(dataFile, encoded)
    end
end

local function loadCachedVerse()
    if dataFile == nil then return end
    local raw = noctalia.readFile(dataFile)
    if raw == nil then
        if verse == nil then
            verse = DEFAULT_OFFLINE_VERSE
            todayVerse = DEFAULT_OFFLINE_VERSE
            Core.historyPush(history, verse)
        end
        return
    end
    local decoded = noctalia.json.decode(raw)
    if decoded == nil or decoded.verse == nil then
        if verse == nil then
            verse = DEFAULT_OFFLINE_VERSE
            todayVerse = DEFAULT_OFFLINE_VERSE
            Core.historyPush(history, verse)
        end
        return
    end

    Core.importHistory(history, decoded.history)
    cachedDay = decoded.day
    if cachedDay == todayKey() then
        todayVerse = decoded.todayVerse or decoded.verse
        verse = (history.index > 0 and history.items[history.index]) or decoded.verse
        isRandomMode = not isCurrentVerseToday()
    else
        verse = decoded.verse
        if history.index == 0 then
            Core.historyPush(history, verse)
        end
    end
end

local function setNotice(text)
    notice = tostring(text)
    noticeUntil = os.time() + NOTICE_SECONDS
end

local function clearNotice()
    notice = nil
    noticeUntil = nil
end

local function consumeRandomFromPoolOrFetch()
    if #prefetchPool > 0 then
        local nextVerse = table.remove(prefetchPool, 1)
        verse = nextVerse
        Core.historyPush(history, verse)
        isRandomMode = not isCurrentVerseToday()
        errorKind = nil
        lastFetchClock = os.time()
        saveVerse()
        render()
        refillPrefetchPool()
        return
    end

    lastPollClock = nil
    manualPending = true
    update()
end

-- Global Action Handlers (invoked by UI callbacks)
function copyVerseAction()
    if verse == nil or verse.text == nil or tostring(verse.text) == "" then return end
    local isRange = (verse.endNumber ~= nil and verse.endNumber > (verse.number or 1))
    local clean = isRange and Core.cleanVerseLines(verse.text) or Core.cleanTranslation(verse.text)
    local citation = Core.formatVerseCitation(verse)
    local formatted = string.format("“%s”\n— %s", clean, citation)
    if noctalia.copyToClipboard(formatted, "text/plain") then
        setNotice("Verse & citation copied")
        render()
    end
end

-- Instant 0ms refresh handler: consumes pre-fetched verse if available
function manualRefreshAction()
    clearNotice()
    consumeRandomFromPoolOrFetch()
end

function historyBackAction()
    clearNotice()
    local prev = Core.historyBack(history)
    if prev == nil then return end
    verse = prev
    isRandomMode = not isCurrentVerseToday()
    errorKind = nil
    saveVerse()
    render()
end

function historyNextAction()
    clearNotice()
    if Core.historyCanForward(history) then
        local fwd = Core.historyForward(history)
        if fwd ~= nil then
            verse = fwd
            isRandomMode = not isCurrentVerseToday()
            errorKind = nil
            saveVerse()
            render()
            return
        end
    end
    consumeRandomFromPoolOrFetch()
end

function openSearchAction()
    clearNotice()
    noctalia.togglePanel(SEARCH_PANEL_ID)
end

function showTodayVerseAction()
    clearNotice()
    if todayVerse ~= nil then
        verse = todayVerse
        Core.historyPush(history, verse)
        isRandomMode = false
        saveVerse()
        render()
    else
        isRandomMode = false
        fetchDailyVerse(todayKey())
    end
end

function openVerse()
    if verse == nil or verse.url == nil or tostring(verse.url) == "" then return end
    noctalia.runAsync({ "xdg-open", tostring(verse.url) }, nil)
end

local function applyVerseSuccess(verseData, isRandom, key)
    verse = verseData
    Core.historyPush(history, verse)
    errorKind = nil
    lastErrorTime = nil
    lastFetchClock = os.time()

    if isRandom then
        isRandomMode = not isCurrentVerseToday()
        saveVerse()
    else
        todayVerse = verseData
        cachedDay = key
        isRandomMode = false
        saveVerse(key)
    end
    render()
end

local httpGet = Core.makeHttpGet(noctalia.http)

-- Asynchronously keeps 2 random verses in memory for instantaneous (0ms) clicks
refillPrefetchPool = function()
    if isPrefetching or #prefetchPool >= 2 then return end
    isPrefetching = true
    local randSurah, randAyah = Core.pickRandomVerse(verse and verse.surahNumber, verse and verse.number)
    Core.fetchVerseData(httpGet, noctalia.json.decode, randSurah, randAyah, function(verseData, err)
        isPrefetching = false
        if verseData ~= nil then
            table.insert(prefetchPool, verseData)
            if #prefetchPool < 2 then
                refillPrefetchPool()
            end
        end
    end)
end

local function fetchVerse(surah, ayah, isRandom, key)
    if loading then return end
    loading = true
    render()

    Core.fetchVerseData(httpGet, noctalia.json.decode, surah, ayah, function(verseData, err)
        loading = false
        if verseData ~= nil then
            applyVerseSuccess(verseData, isRandom, key)
            refillPrefetchPool()
        else
            local st = tonumber(err) or 0
            errorKind = (st == 429 and "http429") or (st == 503 and "http503") or (st == 0 and "network") or tostring(err or "http")
            lastErrorTime = os.time()
            render()
        end
    end)
end

fetchDailyVerse = function(key)
    local surah, ayah = Core.verseForDate(key)
    fetchVerse(surah, ayah, false, key)
end

local function makeButton(glyph, tip, fn, enabledOverride)
    local isEnabled = not loading
    if enabledOverride ~= nil then
        isEnabled = enabledOverride and (not loading)
    end
    return ui.button({
        glyph = glyph,
        glyphSize = 14,
        width = 28,
        height = 28,
        variant = "ghost",
        enabled = isEnabled,
        onClick = fn,
        tooltip = tip,
    })
end

render = function()
    local bodyContent
    if verse == nil then
        local msg = loading and "Loading verse…" or (errorKind and ("Unable to load: " .. (ERROR_TEXTS[errorKind] or "unknown error")) or "Daily Quran verse")
        bodyContent = ui.column({ flexGrow = 1, justify = "center", align = "center" }, {
            ui.label({ text = msg, fontSize = 15, color = "on_surface", maxWidth = 370 }),
        })
    else
        local isRange = (verse.endNumber ~= nil and verse.endNumber > (verse.number or 1))
        local rawText = isRange and tostring(verse.text or ""):gsub(" %((%d+)%) ", "\n(%1) ") or verse.text
        local cleanText = isRange and Core.cleanVerseLines(rawText) or Core.cleanTranslation(rawText)
        local mdNodes = {}
        local lines = {}
        for line in cleanText:gmatch("[^\n]+") do
            table.insert(lines, line)
        end
        if #lines <= 1 then
            table.insert(mdNodes, ui.markdown({ text = "**“" .. cleanText .. "”**", width = 352 }))
        else
            for idx, line in ipairs(lines) do
                local prefix = (idx == 1) and "“" or ""
                local suffix = (idx == #lines) and "”" or ""
                table.insert(mdNodes, ui.markdown({ text = "**" .. prefix .. line .. suffix .. "**", width = 352 }))
            end
        end
        bodyContent = ui.column({ onClick = "copyVerseAction", flexGrow = 1, align = "stretch" }, {
            ui.scroll({ flexGrow = 1, align = "stretch" }, {
                ui.column({ gap = 6, align = "stretch" }, mdNodes),
            }),
        })
    end

    local surahTitle = "DAILY QURAN VERSE"
    local verseNumbers = nil
    if verse ~= nil then
        surahTitle = "SURAH " .. string.upper(verse.surah or "")
        verseNumbers = Core.formatVerseRef(verse)
    end
    local titleFontSize = (#surahTitle <= 14 and 18) or (#surahTitle <= 18 and 16) or 15

    -- Consolidated single-row footer: status/attribution on the left, actions on the right
    local leftFooter
    if notice ~= nil then
        leftFooter = ui.label({
            text = notice,
            fontSize = 11,
            fontWeight = "bold",
            color = "primary",
        })
    elseif isRandomMode then
        leftFooter = ui.button({
            text = loading and "Refreshing…" or "Back to Today",
            variant = "ghost",
            controlSize = "sm",
            onClick = "showTodayVerseAction",
            tooltip = "Return to daily verse",
        })
    elseif loading then
        leftFooter = ui.label({
            text = "Refreshing…",
            fontSize = 11,
            color = "primary",
        })
    elseif errorKind ~= nil then
        leftFooter = ui.label({
            text = (ERROR_TEXTS[errorKind] or "Error") .. " · cached",
            fontSize = 11,
            color = "on_surface_variant",
        })
    else
        leftFooter = ui.label({
            text = "English · Hilali-Khan",
            fontSize = 11,
            color = "on_surface_variant",
        })
    end

    desktopWidget.render(
        ui.column(
            {
                width = WIDTH,
                height = HEIGHT,
                gap = 6,
                padding = 14,
                fill = "surface_variant/0.82",
                radius = 20,
                justify = "start",
                align = "stretch",
            },
            {
                -- Header Row: Book Icon + SURAH <NAME> on left, citation on right
                ui.row(
                    { gap = 8, align = "center", justify = "space_between" },
                    {
                        ui.row({ gap = 8, align = "center", flexGrow = 1 }, {
                            ui.glyph({ name = "book", size = 20, color = "primary" }),
                            ui.label({
                                text = surahTitle,
                                fontSize = titleFontSize,
                                fontWeight = "bold",
                                color = "primary",
                                maxWidth = 285,
                            }),
                        }),
                        verseNumbers and ui.label({
                            text = verseNumbers,
                            fontSize = 15,
                            fontWeight = "bold",
                            color = "on_surface_variant",
                        }),
                    }
                ),

                ui.separator({ thickness = 1, color = "outline", spacing = 2 }),

                -- Verse Content (Expanded scroll container)
                bodyContent,

                ui.separator({ thickness = 1, color = "outline", spacing = 2 }),

                -- Consolidated Single Footer Row
                ui.row(
                    { align = "center", justify = "space_between" },
                    {
                        leftFooter,
                        ui.row(
                            { gap = 3, align = "center" },
                            {
                                makeButton("chevron-left", "Previous verse", "historyBackAction", Core.historyCanBack(history)),
                                makeButton("chevron-right", "Next verse", "historyNextAction", true),
                                makeButton("search", "Search any Surah or Ayah", "openSearchAction", true),
                                makeButton("copy", "Copy verse and citation", "copyVerseAction"),
                                makeButton("refresh", "Random verse", "manualRefreshAction"),
                                ui.button({ text = "Open", variant = "secondary", controlSize = "sm", onClick = "openVerse", tooltip = "Open on Quran.com" }),
                            }
                        ),
                    }
                ),
            }
        )
    )
end

-- Receive verse selections from the Search panel
if noctalia.state ~= nil and noctalia.state.watch ~= nil then
    noctalia.state.watch("selectedVerse", function(raw)
        if raw == nil or raw == "" then return end
        local payload = noctalia.json.decode(raw)
        if payload == nil or payload.verse == nil then return end
        if payload.seq ~= nil and payload.seq == lastHandledSearchSeq then return end
        lastHandledSearchSeq = payload.seq

        clearNotice()
        verse = payload.verse
        Core.historyPush(history, verse)
        isRandomMode = not isCurrentVerseToday()
        errorKind = nil
        saveVerse()
        render()
    end)

    noctalia.state.watch("verseLoading", function(raw)
        if raw == nil or raw == "" then return end
        local payload = noctalia.json.decode(raw)
        if payload == nil then return end
        if payload.seq ~= nil and payload.seq == lastHandledLoadingSeq then return end
        lastHandledLoadingSeq = payload.seq

        if payload.error ~= nil then
            setNotice(payload.error)
            render()
        elseif payload.label ~= nil then
            setNotice("Loading " .. tostring(payload.label) .. "…")
            render()
        end
    end)
end

desktopWidget.setWantsSecondTicks(true)

function update()
    local now = os.time()

    if notice ~= nil then
        noctalia.setUpdateInterval(1000)
        if now >= (noticeUntil or 0) then
            clearNotice()
            render()
        end
        return
    else
        noctalia.setUpdateInterval(30000)
    end

    local manual = manualPending
    if not manual and (now - (lastPollClock or 0)) < 60 then
        return
    end
    lastPollClock = now

    local key = todayKey()

    if dataFile == nil then
        local dir = noctalia.pluginDataDir()
        if dir == nil then
            render()
            return
        end
        dataFile = dir .. "/verse.json"
        loadCachedVerse()
    end

    if loading then
        render()
        return
    end

    local cacheValid = (todayVerse ~= nil or (verse ~= nil and not isRandomMode)) and (cachedDay == key)

    if cacheValid and not manualPending and not isRandomMode then
        refillPrefetchPool()
        render()
        return
    end

    local minGap = manualPending and REFRESH_COOLDOWN or FETCH_DEBOUNCE
    local timingOk = (lastFetchClock == nil) or ((now - lastFetchClock) >= minGap)
    local backoffActive = (errorKind ~= nil and lastErrorTime ~= nil and (now - lastErrorTime) < ERROR_RETRY_AFTER)

    if manualPending then
        manualPending = false
        if timingOk then
            local randSurah, randAyah = Core.pickRandomVerse(verse and verse.surahNumber, verse and verse.number)
            fetchVerse(randSurah, randAyah, true, nil)
        else
            setNotice("Please wait a moment")
            render()
        end
        return
    end

    if (not cacheValid) and timingOk and not backoffActive then
        isRandomMode = false
        fetchDailyVerse(key)
    else
        refillPrefetchPool()
        render()
    end
end

update()
