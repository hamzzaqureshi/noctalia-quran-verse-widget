--!nonstrict

-- Daily Quran Verse Desktop Widget
-- Author: Hamza Qureshi (hamzzaqureshi)
-- License: MIT

local Core = require("./quran_core.luau")

local FETCH_DEBOUNCE = 30
local REFRESH_COOLDOWN = 1
local ERROR_RETRY_AFTER = 90
local NOTICE_MS = 1500
local LOADING_TIMEOUT_MS = 20000
local WIDTH, HEIGHT = 420, 260
local INNER_WIDTH = WIDTH - 28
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
local loadingSinceMs = nil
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
local activeFetchSeq = 0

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
    if verse == nil or todayVerse == nil then
        return false
    end
    return verse.surahNumber == todayVerse.surahNumber
        and verse.number == todayVerse.number
        and verse.endNumber == todayVerse.endNumber
end

local function applyOfflineFallback()
    if verse == nil then
        verse = DEFAULT_OFFLINE_VERSE
        todayVerse = DEFAULT_OFFLINE_VERSE
        Core.historyPush(history, verse)
    end
end

local function formatBodyText(v)
    if v == nil then
        return ""
    end
    local isRange = (v.endNumber ~= nil and v.endNumber > (v.number or 1))
    local rawText = tostring(v.text or "")
    if isRange then
        rawText = rawText:gsub(" %((%d+)%) ", "\n(%1) ")
        return Core.cleanVerseLines(rawText)
    end
    return Core.cleanTranslation(rawText)
end

local function classifyFetchError(err)
    local st = tonumber(err)
    if st == 429 then
        return "http429"
    elseif st == 503 then
        return "http503"
    elseif st ~= nil and st > 0 then
        return "http"
    end
    local key = tostring(err or "")
    if ERROR_TEXTS[key] ~= nil then
        return key
    end
    return "network"
end

local function saveVerse(key)
    if dataFile == nil or verse == nil then
        return false
    end
    local okPayload, payload = pcall(function()
        return {
            day = key or cachedDay,
            verse = verse,
            todayVerse = todayVerse,
            history = Core.exportHistory(history),
        }
    end)
    if not okPayload or payload == nil then
        return false
    end
    return Core.writeJsonFile(noctalia, dataFile, payload)
end

local function loadCachedVerse()
    if dataFile == nil then
        return
    end
    local decoded = Core.readJsonFile(noctalia, dataFile)
    if
        type(decoded) ~= "table"
        or type(decoded.verse) ~= "table"
        or tonumber(decoded.verse.surahNumber) == nil
        or tonumber(decoded.verse.number) == nil
    then
        applyOfflineFallback()
        return
    end

    local okHistory = pcall(Core.importHistory, history, decoded.history)
    if not okHistory then
        applyOfflineFallback()
        return
    end

    cachedDay = decoded.day
    if cachedDay == todayKey() then
        local expSurah, expAyah = Core.verseForDate(cachedDay)
        local cachedToday = (type(decoded.todayVerse) == "table" and decoded.todayVerse) or decoded.verse
        if cachedToday ~= nil and cachedToday.surahNumber == expSurah and cachedToday.number == expAyah then
            todayVerse = cachedToday
            verse = (history.index > 0 and history.items[history.index]) or cachedToday
            isRandomMode = not isCurrentVerseToday()
        else
            cachedDay = nil
            todayVerse = nil
            local active = (history.index > 0 and history.items[history.index]) or decoded.verse
            local wasShowingStaleToday = (
                active ~= nil
                and cachedToday ~= nil
                and active.surahNumber == cachedToday.surahNumber
                and active.number == cachedToday.number
                and active.endNumber == cachedToday.endNumber
            )
            if wasShowingStaleToday then
                verse = nil
                isRandomMode = false
            else
                verse = active
                isRandomMode = (verse ~= nil)
            end
        end
    else
        verse = decoded.verse
        if history.index == 0 then
            pcall(Core.historyPush, history, verse)
        end
    end
end

local function setNotice(text)
    notice = tostring(text)
    noticeUntil = Core.nowMs(noctalia) + NOTICE_MS
    if noctalia.setUpdateInterval ~= nil then
        noctalia.setUpdateInterval(500)
    end
end

local function clearNotice()
    notice = nil
    noticeUntil = nil
end

local function consumeRandomFromPoolOrFetch()
    if #prefetchPool > 0 then
        local nextVerse = table.remove(prefetchPool, 1)
        activeFetchSeq = activeFetchSeq + 1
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
    local clean = formatBodyText(verse)
    if clean == "" then
        return
    end
    local citation = Core.formatVerseCitation(verse)
    local formatted = string.format("“%s”\n— %s", clean, citation)
    if noctalia.copyToClipboard ~= nil and noctalia.copyToClipboard(formatted, "text/plain") then
        setNotice("Verse & citation copied")
    else
        setNotice("Clipboard unavailable")
    end
    render()
end

-- Instant 0ms refresh handler: consumes pre-fetched verse if available
function manualRefreshAction()
    if loading then
        return
    end
    clearNotice()
    consumeRandomFromPoolOrFetch()
end

function historyBackAction()
    if loading then
        return
    end
    clearNotice()
    local prev = Core.historyBack(history)
    if prev == nil then
        return
    end
    activeFetchSeq = activeFetchSeq + 1
    verse = prev
    isRandomMode = not isCurrentVerseToday()
    errorKind = nil
    saveVerse()
    render()
end

function historyNextAction()
    if loading then
        return
    end
    clearNotice()
    if Core.historyCanForward(history) then
        local fwd = Core.historyForward(history)
        if fwd ~= nil then
            activeFetchSeq = activeFetchSeq + 1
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
    if loading then
        return
    end
    local hadNotice = (notice ~= nil)
    clearNotice()
    if hadNotice then
        render()
    end
    noctalia.togglePanel(SEARCH_PANEL_ID)
end

function showTodayVerseAction()
    if loading then
        return
    end
    clearNotice()
    if todayVerse ~= nil and cachedDay == todayKey() then
        activeFetchSeq = activeFetchSeq + 1
        verse = todayVerse
        Core.historyPush(history, verse)
        isRandomMode = false
        errorKind = nil
        saveVerse()
        render()
    else
        isRandomMode = false
        fetchDailyVerse(todayKey())
    end
end

function openVerse()
    if verse == nil then
        return
    end
    if not Core.isSafeQuranUrl(verse.url) then
        setNotice("Invalid verse URL")
        render()
        return
    end
    if noctalia.runAsync ~= nil then
        noctalia.runAsync({ "xdg-open", tostring(verse.url) }, nil)
    end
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
    if isPrefetching or #prefetchPool >= 2 then
        return
    end
    isPrefetching = true
    local randSurah, randAyah = Core.pickRandomVerse(verse and verse.surahNumber, verse and verse.number)
    Core.fetchVerseData(httpGet, noctalia.json.decode, randSurah, randAyah, function(verseData)
        isPrefetching = false
        if verseData ~= nil then
            table.insert(prefetchPool, verseData)
            if #prefetchPool < 2 then
                refillPrefetchPool()
            end
        end
    end)
end

local function fetchVerse(surah, ayah, isRandom, key, preserveActive)
    if preserveActive then
        Core.fetchVerseData(httpGet, noctalia.json.decode, surah, ayah, function(verseData)
            if verseData ~= nil and key == todayKey() then
                todayVerse = verseData
                cachedDay = key
                isRandomMode = not isCurrentVerseToday()
                saveVerse(key)
                render()
            end
        end)
        return
    end
    if loading then
        return
    end
    loading = true
    loadingSinceMs = Core.nowMs(noctalia)
    activeFetchSeq = activeFetchSeq + 1
    local reqSeq = activeFetchSeq
    if noctalia.setUpdateInterval ~= nil and notice == nil then
        noctalia.setUpdateInterval(5000)
    end
    render()

    Core.fetchVerseData(httpGet, noctalia.json.decode, surah, ayah, function(verseData, err)
        loading = false
        loadingSinceMs = nil
        if reqSeq ~= activeFetchSeq then
            render()
            return
        end
        if verseData ~= nil then
            applyVerseSuccess(verseData, isRandom, key)
            refillPrefetchPool()
        else
            errorKind = classifyFetchError(err)
            lastErrorTime = os.time()
            render()
        end
    end)
end

fetchDailyVerse = function(key, preserveActive)
    local surah, ayah = Core.verseForDate(key)
    fetchVerse(surah, ayah, false, key, preserveActive)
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

local function computeHeaderSizing(surahTitle, verseNumbers)
    local refLen = verseNumbers ~= nil and #verseNumbers or 0
    local refFontSize = (refLen >= 9 and 13) or (refLen >= 6 and 14) or 15
    local refReserve = (refLen > 0) and (math.ceil(refLen * refFontSize * 0.68) + 12) or 0
    local titleLen = #surahTitle
    local titleFontSize
    if titleLen <= 14 then
        titleFontSize = (refLen >= 9 and 16) or 18
    elseif titleLen <= 17 then
        titleFontSize = (refLen >= 8 and 15) or 16
    elseif refLen >= 7 then
        titleFontSize = 14
    else
        titleFontSize = 15
    end
    local titleChrome = (refLen > 0) and 36 or 28
    local titleMaxWidth = INNER_WIDTH - titleChrome - refReserve
    if refLen > 0 and titleMaxWidth > 285 then
        titleMaxWidth = 285
    end
    return titleFontSize, titleMaxWidth, refFontSize
end

render = function()
    if notice ~= nil and Core.nowMs(noctalia) >= (noticeUntil or 0) then
        clearNotice()
    end

    local bodyContent
    local hasVerseText = false
    if verse == nil then
        local msg
        if loading then
            msg = "Loading daily verse…"
        elseif errorKind ~= nil then
            msg = "Unable to load: " .. (ERROR_TEXTS[errorKind] or "API error")
        else
            msg = "Waiting for daily verse…"
        end
        bodyContent = ui.column({ flexGrow = 1, justify = "center", align = "center" }, {
            ui.label({ text = msg, fontSize = 15, color = "on_surface", maxWidth = 370 }),
        })
    else
        local cleanText = formatBodyText(verse)
        if cleanText == "" then
            bodyContent = ui.column({ flexGrow = 1, justify = "center", align = "center" }, {
                ui.label({
                    text = "Translation unavailable for this verse",
                    fontSize = 14,
                    color = "on_surface_variant",
                    maxWidth = 370,
                }),
            })
        else
            hasVerseText = true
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
                    table.insert(
                        mdNodes,
                        ui.markdown({ text = "**" .. prefix .. line .. suffix .. "**", width = 352 })
                    )
                end
            end
            bodyContent = ui.column({ onClick = "copyVerseAction", flexGrow = 1, align = "stretch" }, {
                ui.scroll({ flexGrow = 1, align = "stretch" }, {
                    ui.column({ gap = 6, align = "stretch" }, mdNodes),
                }),
            })
        end
    end

    local surahTitle = "DAILY QURAN VERSE"
    local verseNumbers = nil
    if verse ~= nil then
        surahTitle = "SURAH " .. string.upper(verse.surah or "")
        verseNumbers = Core.formatVerseRef(verse)
    end
    local titleFontSize, titleMaxWidth, refFontSize = computeHeaderSizing(surahTitle, verseNumbers)

    local headerChildren = {
        ui.row({ gap = 8, align = "center", flexGrow = 1 }, {
            ui.glyph({ name = "book", size = 20, color = "primary" }),
            ui.label({
                text = surahTitle,
                fontSize = titleFontSize,
                fontWeight = "bold",
                color = "primary",
                maxWidth = titleMaxWidth,
            }),
        }),
    }
    if verseNumbers ~= nil then
        table.insert(
            headerChildren,
            ui.label({
                text = verseNumbers,
                fontSize = refFontSize,
                fontWeight = "bold",
                color = "on_surface_variant",
            })
        )
    end

    -- Consolidated single-row footer: status/attribution on the left, actions on the right
    local leftFooter
    if notice ~= nil then
        leftFooter = ui.label({
            text = notice,
            fontSize = 11,
            fontWeight = "bold",
            color = "primary",
            maxWidth = 175,
        })
    elseif loading then
        leftFooter = ui.label({
            text = "Refreshing…",
            fontSize = 11,
            color = "primary",
        })
    elseif isRandomMode then
        leftFooter = ui.button({
            text = "Back to Today",
            variant = "ghost",
            controlSize = "sm",
            onClick = "showTodayVerseAction",
            tooltip = "Return to daily verse",
        })
    elseif errorKind ~= nil then
        leftFooter = ui.label({
            text = (ERROR_TEXTS[errorKind] or "API error") .. " · cached",
            fontSize = 11,
            color = "on_surface_variant",
            maxWidth = 175,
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
                ui.row({ gap = 8, align = "center", justify = "space_between" }, headerChildren),

                ui.separator({ thickness = 1, color = "outline", spacing = 2 }),

                -- Verse Content (Expanded scroll container)
                bodyContent,

                ui.separator({ thickness = 1, color = "outline", spacing = 2 }),

                -- Consolidated Single Footer Row
                ui.row({ align = "center", justify = "space_between" }, {
                    leftFooter,
                    ui.row({ gap = 3, align = "center" }, {
                        makeButton(
                            "chevron-left",
                            "Previous verse",
                            "historyBackAction",
                            Core.historyCanBack(history)
                        ),
                        makeButton("chevron-right", "Next verse", "historyNextAction", true),
                        makeButton("search", "Search any Surah or Ayah", "openSearchAction", true),
                        makeButton("copy", "Copy verse and citation", "copyVerseAction", hasVerseText),
                        makeButton("refresh", "Random verse", "manualRefreshAction"),
                        ui.button({
                            text = "Open",
                            variant = "secondary",
                            controlSize = "sm",
                            enabled = (verse ~= nil),
                            onClick = "openVerse",
                            tooltip = "Open on Quran.com",
                        }),
                    }),
                }),
            }
        )
    )
end

-- Receive verse selections from the Search panel
if noctalia.state ~= nil and noctalia.state.watch ~= nil then
    noctalia.state.watch("selectedVerse", function(raw)
        if raw == nil or raw == "" then
            return
        end
        local ok, payload = pcall(noctalia.json.decode, raw)
        if not ok or type(payload) ~= "table" or type(payload.verse) ~= "table" then
            return
        end
        if payload.seq ~= nil and payload.seq == lastHandledSearchSeq then
            return
        end
        lastHandledSearchSeq = payload.seq

        activeFetchSeq = activeFetchSeq + 1
        clearNotice()
        verse = payload.verse
        Core.historyPush(history, verse)
        isRandomMode = not isCurrentVerseToday()
        errorKind = nil
        saveVerse()
        render()
    end)

    noctalia.state.watch("verseLoading", function(raw)
        if raw == nil or raw == "" then
            return
        end
        local ok, payload = pcall(noctalia.json.decode, raw)
        if not ok or type(payload) ~= "table" then
            return
        end
        if payload.seq ~= nil and payload.seq == lastHandledLoadingSeq then
            return
        end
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
    local nowSec = os.time()
    local nowMs = Core.nowMs(noctalia)

    if loading and loadingSinceMs ~= nil and (nowMs - loadingSinceMs) >= LOADING_TIMEOUT_MS then
        loading = false
        loadingSinceMs = nil
        activeFetchSeq = activeFetchSeq + 1
        errorKind = "network"
        lastErrorTime = nowSec
        render()
    end

    if notice ~= nil then
        if nowMs >= (noticeUntil or 0) then
            clearNotice()
            if noctalia.setUpdateInterval ~= nil then
                noctalia.setUpdateInterval(loading and 5000 or 30000)
            end
            if not manualPending and (nowSec - (lastPollClock or 0)) < 60 then
                render()
                return
            end
        else
            local remaining = (noticeUntil or nowMs) - nowMs
            if noctalia.setUpdateInterval ~= nil then
                noctalia.setUpdateInterval(math.max(100, math.min(500, remaining)))
            end
            return
        end
    elseif noctalia.setUpdateInterval ~= nil then
        noctalia.setUpdateInterval(loading and 5000 or 30000)
    end

    local manual = manualPending
    if not manual and (nowSec - (lastPollClock or 0)) < 60 then
        return
    end
    lastPollClock = nowSec

    local key = todayKey()

    if dataFile == nil then
        dataFile = Core.ensureDataPath(noctalia, dataFile, "verse.json")
        if dataFile == nil then
            render()
            return
        end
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
    local timingOk = (lastFetchClock == nil) or ((nowSec - lastFetchClock) >= minGap)
    local backoffActive = (errorKind ~= nil and lastErrorTime ~= nil and (nowSec - lastErrorTime) < ERROR_RETRY_AFTER)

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
        local preserveActive = (verse ~= nil and isRandomMode)
        if not preserveActive then
            isRandomMode = false
        end
        fetchDailyVerse(key, preserveActive)
    else
        refillPrefetchPool()
        render()
    end
end

update()
