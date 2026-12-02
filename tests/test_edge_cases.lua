local realRequire = require
local function loadRelativeModule(modPath)
    if package.loaded[modPath] ~= nil then
        return package.loaded[modPath]
    end
    local filePath = modPath:sub(3)
    local chunk, err = loadfile(filePath)
    assert(chunk ~= nil, "Failed to load relative module '" .. filePath .. "': " .. tostring(err))
    local res = chunk()
    if res == nil then
        res = true
    end
    package.loaded[modPath] = res
    return res
end

_G.require = function(modName)
    if type(modName) == "string" and modName:sub(1, 2) == "./" then
        return loadRelativeModule(modName)
    end
    return realRequire(modName)
end

local Core = require("./quran_core.luau")

print("Test 1: Normal translation")
local t1 = Core.cleanTranslation('“In the Name of Allah, the Most Beneficent, the Most Merciful.”')
assert(t1 == "In the Name of Allah, the Most Beneficent, the Most Merciful.", "Test 1 failed: " .. t1)
print("  Pass: " .. t1)

print("Test 2: Surah Al-Mu'minun 23:72 with Arabic calligraphy")
local raw23_72 = "“Or is it that you (O Muhammad صلى الله عليه وسلم) ask them for some wages? "
    .. "But the recompense of your Lord is better, and He is the Best of those who give sustenance.”"
local t2 = Core.cleanTranslation(raw23_72)
assert(string.find(t2, "صلى الله عليه وسلم"), "Test 2 missing Arabic")
print("  Pass: Length " .. #t2 .. " chars")

print("Test 3: Footnotes and tags")
local t3 = Core.cleanTranslation('<sup foot_note=1>1</sup>23. Some verse text<span class="arabic">test</span>.')
assert(t3 == "Some verse texttest.", "Test 3 failed: " .. t3)
print("  Pass: " .. t3)

print("Test 4: Citation formatting without Surah prefix")
local c1 = Core.formatVerseCitation({ surah = "Sad", surahNumber = 38, number = 88 })
assert(c1 == "Surah Sad 38:88", "Test 4 failed: " .. c1)
print("  Pass: " .. c1)

print("Test 5: Citation formatting with existing Surah prefix")
local c2 = Core.formatVerseCitation({ surah = "Surah Al-Baqarah", surahNumber = 2, number = 255 })
assert(c2 == "Surah Al-Baqarah 2:255", "Test 5 failed: " .. c2)
print("  Pass: " .. c2)

print("Test 6: Copy formatted output verification")
local mockVerse = {
    surah = "Sad",
    surahNumber = 38,
    number = 88,
    text = "“And you shall certainly know the truth of it after a while.”",
    author = "Hilali-Khan",
    url = "https://quran.com/38:88",
}
local cleanMock = Core.cleanTranslation(mockVerse.text)
local citationMock = Core.formatVerseCitation(mockVerse)
local copyText = string.format("“%s”\n— %s", cleanMock, citationMock)
assert(string.find(copyText, "— Surah Sad 38:88"), "Test 6 missing citation: " .. copyText)
print("  Pass: Copy formatted output contains Surah name and verse number")

print("Test 7: Quran catalog invariants (114 Surahs, 6236 ayahs)")
assert(#Core.SURAH_NAMES == 114, "Expected 114 surah names")
assert(#Core.SURAH_VERSE_COUNTS == 114, "Expected 114 surah verse counts")
local totalAyahs = 0
for i = 1, 114 do totalAyahs = totalAyahs + Core.SURAH_VERSE_COUNTS[i] end
assert(totalAyahs == Core.TOTAL_QURAN_VERSES, "Expected 6236 ayahs, got " .. totalAyahs)
print("  Pass: 114 Surahs summing to " .. totalAyahs .. " ayahs")

print("Test 8: History back/forward navigation and branching")
local hist = Core.createHistory(3)
assert(not Core.historyCanBack(hist))
assert(not Core.historyCanForward(hist))

local v1 = Core.buildVerseObject(1, 1, "Verse 1")
local v2 = Core.buildVerseObject(73, 19, "Verse 2")
local v3 = Core.buildVerseObject(2, 255, "Verse 3")
local v4 = Core.buildVerseObject(112, 1, "Verse 4")

assert(Core.historyPush(hist, v1) == true)
assert(Core.historyPush(hist, v1) == false, "Consecutive duplicate should not push")
assert(not Core.historyCanBack(hist))

assert(Core.historyPush(hist, v2) == true)
assert(Core.historyPush(hist, v3) == true)
assert(Core.historyCanBack(hist))
assert(not Core.historyCanForward(hist))

local back1 = Core.historyBack(hist)
assert(back1.surahNumber == 73 and back1.number == 19)
assert(Core.historyCanBack(hist))
assert(Core.historyCanForward(hist))

local fwd1 = Core.historyForward(hist)
assert(fwd1.surahNumber == 2 and fwd1.number == 255)
assert(not Core.historyCanForward(hist))

-- Branch truncation when pushing after stepping back
Core.historyBack(hist)
assert(Core.historyPush(hist, v4) == true)
assert(not Core.historyCanForward(hist), "Forward branch should be cleared")
assert(Core.historyBack(hist).surahNumber == 73)
Core.historyForward(hist)
assert(hist.items[hist.index].surahNumber == 112)

-- Max entries eviction (maxEntries = 3)
local v5 = Core.buildVerseObject(55, 13, "Verse 5")
Core.historyPush(hist, v5)
assert(#hist.items == 3, "History should cap at maxEntries=3")
assert(hist.items[1].surahNumber == 73, "Oldest entry should be evicted")
print("  Pass: History push, duplicate suppression, back, forward, branch truncation, eviction")

print("Test 9: Direct numeric reference queries")
local q1 = Core.parseVerseQuery("73:19")
assert(q1.kind == "verse" and q1.surah == 73 and q1.ayah == 19)
local q2 = Core.parseVerseQuery("  2 255  ")
assert(q2.kind == "verse" and q2.surah == 2 and q2.ayah == 255)
local q3 = Core.parseVerseQuery("114.6")
assert(q3.kind == "verse" and q3.surah == 114 and q3.ayah == 6)
local q4 = Core.parseVerseQuery("surah 73 ayah 19")
assert(q4.kind == "verse" and q4.surah == 73 and q4.ayah == 19)
local q5 = Core.parseVerseQuery("Baqarah 2:255")
assert(q5.kind == "verse" and q5.surah == 2 and q5.ayah == 255)
print("  Pass: Numeric reference formats resolved accurately")

print("Test 10: Surah name + ayah and fuzzy typo matching")
local q6 = Core.parseVerseQuery("Al-Muzzammil 19")
assert(q6.kind == "verse" and q6.surah == 73 and q6.ayah == 19)
local q7 = Core.parseVerseQuery("muzzamil 19")
assert(q7.kind == "verse" and q7.surah == 73 and q7.ayah == 19, "Fuzzy typo muzzamil failed")
local q8 = Core.parseVerseQuery("baqarah:255")
assert(q8.kind == "verse" and q8.surah == 2 and q8.ayah == 255)
local q9 = Core.parseVerseQuery("yaseen 82")
assert(q9.kind == "verse" and q9.surah == 36 and q9.ayah == 82)
local q10 = Core.parseVerseQuery("ayat al-kursi")
assert(q10.kind == "verse" and q10.surah == 2 and q10.ayah == 255)
print("  Pass: Surah name, fuzzy typo, alias, and Ayah shortcuts resolved")

print("Test 11: Validation errors for out-of-range Surah/Ayah")
local e1 = Core.parseVerseQuery("1:8")
assert(e1.kind == "error" and string.find(e1.message, "7 ayahs"), "Expected Fatiha range error")
local e2 = Core.parseVerseQuery("115:1")
assert(e2.kind == "error" and string.find(e2.message, "1 and 114"), "Expected surah range error")
local e3 = Core.parseVerseQuery("2:0")
assert(e3.kind == "error")
local e4 = Core.parseVerseQuery("0")
assert(e4.kind == "error")
print("  Pass: Out-of-range references produce helpful errors")

print("Test 12: Surah-only and full-text keyword queries")
local s1 = Core.parseVerseQuery("73")
assert(s1.kind == "surah" and s1.surahs[1].number == 73)
local s2 = Core.parseVerseQuery("Al-Mulk")
assert(s2.kind == "surah" and s2.surahs[1].number == 67)
local s3 = Core.parseVerseQuery("rehman")
assert(s3.kind == "surah" and s3.surahs[1].number == 55)
local k1 = Core.parseVerseQuery("verily this is an admonition")
assert(k1.kind == "text" and k1.query == "verily this is an admonition")
local k2 = Core.parseVerseQuery("patience")
assert(k2.kind == "text" and k2.query == "patience")
print("  Pass: Surah browse and keyword queries classified properly")

print("Test 13: Search & chapter API payload parsing and URL encoding")
assert(Core.urlEncode("patience & prayer") == "patience+%26+prayer")
local parsedSearch = Core.parseSearchResponse({
    search = {
        query = "admonition",
        total_results = 38,
        current_page = 1,
        total_pages = 3,
        results = {
            {
                verse_key = "73:19",
                translations = {
                    { resource_id = 84, text = "Other" },
                    { resource_id = 203, text = "Verily, this is an <em>admonition</em>!" },
                },
            },
            {
                verse_key = "42:43",
                highlighted = "Arabic <em>text</em>",
                translations = {},
            },
        },
    },
})
assert(parsedSearch.totalResults == 38 and #parsedSearch.results == 2)
assert(parsedSearch.results[1].surahNumber == 73 and parsedSearch.results[1].number == 19)
assert(parsedSearch.results[1].text == "Verily, this is an admonition!")
assert(parsedSearch.results[1].highlightedText == "Verily, this is an **admonition**!")
assert(parsedSearch.results[1].hasTranslation == true)
assert(parsedSearch.results[2].hasTranslation == false)

local parsedChapter = Core.parseChapterResponse({
    verses = {
        {
            verse_key = "73:1",
            verse_number = 1,
            translations = { { text = "O you wrapped in garments!<sup foot_note=1>1</sup>" } },
        },
    },
    pagination = { current_page = 1, total_pages = 2, total_records = 20 },
}, 73)
assert(#parsedChapter.results == 1 and parsedChapter.results[1].text == "O you wrapped in garments!")
assert(parsedChapter.totalPages == 2)
print("  Pass: Search and chapter payload parsers clean tags and track translation state")

print("Test 14: UTF-8 and Markdown-safe preview truncation")
local arabicMixed = "Verily **Muhammad صلى الله عليه وسلم** "
    .. "is the **Messenger** of Allah to all mankind."
local trunc1 = Core.truncateMarkdownPreview(arabicMixed, 28)
assert(trunc1:sub(-3) == "…" or trunc1:sub(-3) == "\226\128\166", "Expected ellipsis")
local _, boldCount1 = trunc1:gsub("%*%*", "")
assert((boldCount1 % 2) == 0, "Bold markers must stay balanced: " .. trunc1)
-- Ensure no dangling half-UTF-8 byte at boundary before ellipsis
local prefixOnly = trunc1:gsub("…$", "")
local validUtf8 = true
local idx = 1
while idx <= #prefixOnly do
    local b = string.byte(prefixOnly, idx)
    if b < 128 then idx = idx + 1
    elseif b >= 194 and b <= 223 then idx = idx + 2
    elseif b >= 224 and b <= 239 then idx = idx + 3
    elseif b >= 240 and b <= 244 then idx = idx + 4
    else validUtf8 = false; break end
end
assert(validUtf8 and idx == #prefixOnly + 1, "Invalid UTF-8 boundary produced by truncateMarkdownPreview")
print("  Pass: UTF-8 and Markdown **bold** tags stay intact on truncation")

print("Test 15: History & recent persistence round-trip and local offline search")
local hPersist = Core.createHistory(3)
Core.historyPush(hPersist, Core.buildVerseObject(1, 1, "First"))
Core.historyPush(hPersist, Core.buildVerseObject(39, 45, "When Allah Alone is mentioned"))
Core.historyBack(hPersist)
local exportedH = Core.exportHistory(hPersist)
local hRestored = Core.createHistory(3)
assert(Core.importHistory(hRestored, exportedH) == true)
assert(#hRestored.items == 2 and hRestored.index == 1)
assert(Core.historyForward(hRestored).surahNumber == 39)

local rec = Core.importRecent({
    Core.buildVerseObject(1, 1, "Fatihah"),
    Core.buildVerseObject(1, 1, "Duplicate"),
    Core.buildVerseObject(2, 255, "Kursi"),
    { surahNumber = 999, number = 1, text = "Invalid" },
}, 4)
assert(#rec == 2 and rec[1].surahNumber == 1 and rec[2].surahNumber == 2)

local offlineHits = Core.searchLocalVerses(hRestored.items, "mentioned")
assert(#offlineHits == 1 and offlineHits[1].surahNumber == 39 and offlineHits[1].number == 45)

local vcMap = {
    ["1:1"] = Core.buildVerseObject(1, 1, "Fatihah"),
    ["73:19"] = Core.buildVerseObject(73, 19, "Admonition"),
    ["999:1"] = { surahNumber = 999, number = 1, text = "Bad" },
}
local vcExport = Core.exportVerseCache(vcMap, { "73:19", "1:1" }, 10)
assert(#vcExport == 2 and vcExport[1].surahNumber == 73 and vcExport[2].surahNumber == 1)
local vcRestored, vcOrder = Core.importVerseCache(vcExport, 10)
assert(vcRestored["73:19"] ~= nil and vcRestored["1:1"] ~= nil and vcOrder[1] == "73:19")
print("  Pass: History/recent/verse-cache serialization and local offline fallback search work")

print("Test 16: Mocked runtime smoke test for main.luau & search_panel.luau")
do
    local realRequire = require
    local savedFiles = {}
    local stateStore = {}
    local watchers = {}
    local widgetTree = nil
    local panelTree = nil

    local function findNodes(node, pred, out)
        out = out or {}
        if type(node) ~= "table" then return out end
        if pred(node) then table.insert(out, node) end
        for _, ch in ipairs(node.children or {}) do
            findNodes(ch, pred, out)
        end
        return out
    end

    local savedNoctalia = _G.noctalia
    local savedUi = _G.ui
    local savedDesktopWidget = _G.desktopWidget
    local savedPanel = _G.panel

    _G.require = function(p)
        if p == "./quran_core.luau" then return Core end
        return realRequire(p)
    end
    _G.noctalia = {
        pluginDataDir = function() return "/tmp/quran_smoke" end,
        mkdirAll = function() end,
        readFile = function(p) return savedFiles[p] end,
        writeFile = function(p, c) savedFiles[p] = c end,
        copyToClipboard = function() return true end,
        runAsync = function() end,
        setUpdateInterval = function() end,
        togglePanel = function() end,
        nowMs = function() return 1000000 end,
        json = {
            encode = function(t)
                if t.seq and t.verse then
                    return string.format("SEL|%d|%d|%d|%s", t.seq, t.verse.surahNumber, t.verse.number, t.verse.text)
                end
                return "JSON"
            end,
            decode = function(s)
                if type(s) ~= "string" then return nil end
                local seq, sn, an, tx = s:match("^SEL|(%d+)|(%d+)|(%d+)|(.*)$")
                if seq then
                    return { seq = tonumber(seq), verse = Core.buildVerseObject(tonumber(sn), tonumber(an), tx) }
                end
                if s == "MOCK_AZ_ZUMAR" then
                    return {
                        verse = {
                            translations = { { resource_id = 203, text = "When Allah Alone is mentioned." } },
                        },
                    }
                end
                return nil
            end,
        },
        http = function(req, cb)
            cb({ ok = true, status = 200, body = "MOCK_AZ_ZUMAR" })
            return true
        end,
        state = {
            set = function(k, v)
                stateStore[k] = v
                for _, fn in ipairs(watchers[k] or {}) do fn(v) end
            end,
            watch = function(k, fn)
                watchers[k] = watchers[k] or {}
                table.insert(watchers[k], fn)
            end,
        },
    }
    local function ctor(t)
        return function(props, children) return { type = t, props = props or {}, children = children or {} } end
    end
    _G.ui = {
        column = ctor("column"), row = ctor("row"), box = ctor("box"),
        label = ctor("label"), glyph = ctor("glyph"), separator = ctor("separator"),
        button = ctor("button"), input = ctor("input"), markdown = ctor("markdown"),
        scroll = ctor("scroll"),
    }
    _G.desktopWidget = {
        setWantsSecondTicks = function() end,
        render = function(tree) widgetTree = tree end,
    }
    _G.panel = {
        render = function(tree) panelTree = tree end,
        close = function() end,
        setNeedsFrameTick = function() end,
    }

    dofile("main.luau")
    assert(widgetTree ~= nil, "main.luau did not render")
    local mds = findNodes(widgetTree, function(n) return n.type == "markdown" end)
    assert(#mds == 1 and mds[1].props.width == 352, "Expected scrollbar-safe 352px markdown width")

    dofile("search_panel.luau")
    onOpen()
    local inputs = findNodes(panelTree, function(n) return n.type == "input" end)
    assert(#inputs == 1)
    inputs[1].props.onChange("39:45")
    local clearBtns = findNodes(panelTree, function(n)
        return n.type == "button" and n.props.key == "search_clear_btn"
    end)
    assert(#clearBtns == 1 and clearBtns[1].props.glyph == "x", "Clear button must have key and x glyph")
    inputs[1].props.onSubmit("39:45")
    assert(stateStore.selectedVerse ~= nil and stateStore.selectedVerse:find("|39|45|"), "Search selection failed")

    -- Clear query to empty state, then verify Clear recent appears and clears cleanly
    clearBtns[1].props.onClick()
    local clearRecentBtns = findNodes(panelTree, function(n)
        return n.type == "button" and n.props.text == "Clear recent"
    end)
    assert(#clearRecentBtns == 1, "Expected Clear recent button after selection")
    clearRecentBtns[1].props.onClick()
    local clearRecentAfter = findNodes(panelTree, function(n)
        return n.type == "button" and n.props.text == "Clear recent"
    end)
    assert(#clearRecentAfter == 0, "Clear recent should disappear once cleared")

    -- Verify SURAH AZ-ZUMAR header caps maxWidth, and long Surahs (e.g. 74:56) scale down fontSize
    local surahLabels = findNodes(widgetTree, function(n)
        return n.type == "label" and tostring(n.props.text):find("SURAH AZ%-ZUMAR")
    end)
    assert(#surahLabels == 1 and surahLabels[1].props.fontSize == 18 and surahLabels[1].props.maxWidth == 285)
    stateStore.selectedVerse = nil
    inputs[1].props.onSubmit("74:56")
    local longLabels = findNodes(widgetTree, function(n)
        return n.type == "label" and tostring(n.props.text):find("SURAH AL%-MUDDATHTHIR")
    end)
    assert(#longLabels == 1 and longLabels[1].props.fontSize == 15 and longLabels[1].props.maxWidth == 285)

    _G.require = realRequire
    _G.noctalia = savedNoctalia
    _G.ui = savedUi
    _G.desktopWidget = savedDesktopWidget
    _G.panel = savedPanel
end
print("  Pass: End-to-end mocked UI & state smoke test passed")

print("Test 17: Multi-verse range parsing, formatting, history, and fetching")
local r1 = Core.parseVerseQuery("fatiha 3-5")
assert(r1.kind == "verse" and r1.surah == 1 and r1.ayah == 3 and r1.endAyah == 5)
local r2 = Core.parseVerseQuery("1:3-5")
assert(r2.kind == "verse" and r2.surah == 1 and r2.ayah == 3 and r2.endAyah == 5)
local r3 = Core.parseVerseQuery("baqarah 2:255-257")
assert(r3.kind == "verse" and r3.surah == 2 and r3.ayah == 255 and r3.endAyah == 257)
local rSame = Core.parseVerseQuery("1:3-3")
assert(rSame.kind == "verse" and rSame.surah == 1 and rSame.ayah == 3 and rSame.endAyah == nil)

local rErrRev = Core.parseVerseQuery("fatiha 5-3")
assert(rErrRev.kind == "error" and string.find(rErrRev.message, "End ayah"))
local rErrOob = Core.parseVerseQuery("fatiha 3-9")
assert(rErrOob.kind == "error" and string.find(rErrOob.message, "7 ayahs"))
local rErrCap = Core.parseVerseQuery("baqarah 1-30")
assert(rErrCap.kind == "error" and string.find(rErrCap.message, "limited to 20"))

local combinedRange = Core.buildVerseRangeObject(1, 3, 5, {
    Core.buildVerseObject(1, 3, "The Most Gracious, the Most Merciful."),
    Core.buildVerseObject(1, 4, "The Only Owner of the Day of Recompense."),
    Core.buildVerseObject(1, 5, "You (Alone) we worship, and You (Alone) we ask for help."),
})
assert(Core.formatVerseRef(combinedRange) == "1:3-5")
assert(Core.formatVerseCitation(combinedRange) == "Surah Al-Fatihah 1:3-5")
assert(combinedRange.url == "https://quran.com/1:3-5")
assert(string.find(combinedRange.text, "%(3%).-\n%(4%).-\n%(5%)"))

local hRange = Core.createHistory(10)
assert(Core.historyPush(hRange, Core.buildVerseObject(1, 3, "Single")) == true)
assert(Core.historyPush(hRange, combinedRange) == true, "Range 1:3-5 must be distinct from single 1:3")

local fetchedRange = nil
Core.fetchVerseRangeData(
    function(url, cb)
        assert(string.find(url, "from=3&to=5"))
        cb({ ok = true, status = 200, body = "RANGE" })
        return true
    end,
    function()
        return {
            verses = {
                { verse_key = "1:3", verse_number = 3, translations = { { text = "Ayah 3" } } },
                { verse_key = "1:4", verse_number = 4, translations = { { text = "Ayah 4" } } },
                { verse_key = "1:5", verse_number = 5, translations = { { text = "Ayah 5" } } },
            },
        }
    end,
    1, 3, 5,
    function(res) fetchedRange = res end
)
assert(fetchedRange ~= nil and fetchedRange.combined.endNumber == 5 and #fetchedRange.items == 3)
-- Regression: M.trim must return a single string so tonumber(Core.trim(x)) never passes gsub count as radix
local trimmedNum = tonumber(Core.trim("  5  "))
assert(trimmedNum == 5, "tonumber(Core.trim(...)) regression failed")
print("  Pass: Multi-verse ranges parse, validate, format, cache, and fetch cleanly")

print("Test 18: QuranEnc HTTP failover for single verse and multi-verse range")
do
    -- Single verse failover: Quran.com 503 -> QuranEnc 200
    local singleUrls = {}
    local singleRes, singleErr
    Core.fetchVerseData(
        function(url, cb)
            table.insert(singleUrls, url)
            if url:find("api.quran.com", 1, true) then
                cb({ ok = false, status = 503, body = "" })
                return true
            end
            if url:find("quranenc.com", 1, true) then
                cb({ ok = true, status = 200, body = "ENC_SINGLE" })
                return true
            end
            cb({ ok = false, status = 404, body = "" })
            return true
        end,
        function(body)
            if body == "ENC_SINGLE" then
                return { result = { translation = "Fallback QuranEnc single verse text." } }
            end
            return nil
        end,
        2,
        255,
        function(res, err)
            singleRes, singleErr = res, err
        end
    )
    assert(#singleUrls == 2, "Expected Quran.com attempt followed by QuranEnc fallback")
    assert(singleUrls[1]:find("api.quran.com", 1, true) ~= nil)
    assert(singleUrls[2]:find("quranenc.com/api/v1/translation/aya/english_hilali_khan/2/255", 1, true) ~= nil)
    assert(singleErr == nil and singleRes ~= nil)
    assert(singleRes.surahNumber == 2 and singleRes.number == 255)
    assert(singleRes.text == "Fallback QuranEnc single verse text.")

    -- Single verse failover when both primary and fallback return 503
    local bothFailRes, bothFailErr
    Core.fetchVerseData(
        function(_, cb)
            cb({ ok = false, status = 503, body = "" })
            return true
        end,
        function()
            return nil
        end,
        1,
        1,
        function(res, err)
            bothFailRes, bothFailErr = res, err
        end
    )
    assert(bothFailRes == nil and bothFailErr == 503, "Expected error propagation when both providers fail")

    -- Multi-verse range failover: by_chapter 503 + by_key 503 -> QuranEnc 200 per ayah
    local rangeUrls = {}
    local rangeRes, rangeErr
    Core.fetchVerseRangeData(
        function(url, cb)
            table.insert(rangeUrls, url)
            if url:find("api.quran.com", 1, true) then
                cb({ ok = false, status = 503, body = "" })
                return true
            end
            local sStr, aStr = url:match("quranenc%.com/.+/(%d+)/(%d+)$")
            if sStr and aStr then
                cb({ ok = true, status = 200, body = "ENC_" .. sStr .. "_" .. aStr })
                return true
            end
            cb({ ok = false, status = 500, body = "" })
            return true
        end,
        function(body)
            local aStr = body and body:match("^ENC_60_(%d+)$")
            if aStr then
                return { result = { translation = "QuranEnc ayah " .. aStr .. "." } }
            end
            return nil
        end,
        60,
        12,
        13,
        function(res, err)
            rangeRes, rangeErr = res, err
        end
    )
    assert(rangeErr == nil and rangeRes ~= nil and rangeRes.combined ~= nil)
    assert(rangeRes.combined.surahNumber == 60 and rangeRes.combined.number == 12)
    assert(rangeRes.combined.endNumber == 13 and #rangeRes.items == 2)
    assert(rangeRes.combined.text:find("(12) QuranEnc ayah 12.", 1, true) ~= nil)
    assert(rangeRes.combined.text:find("(13) QuranEnc ayah 13.", 1, true) ~= nil)
    assert(rangeRes.combined.url == "https://quran.com/60:12-13")
    assert(rangeUrls[1]:find("by_chapter/60", 1, true) ~= nil)
end
print("  Pass: QuranEnc HTTP failover succeeds for single verse and multi-verse ranges")

print("Test 19: Security URL validation (Core.isSafeQuranUrl)")
do
    assert(Core.isSafeQuranUrl("https://quran.com/1:1") == true)
    assert(Core.isSafeQuranUrl("https://quran.com/60:12-13") == true)
    assert(Core.isSafeQuranUrl("https://quran.com") == true)

    local badUrls = {
        "file:///etc/passwd",
        "javascript:alert(1)",
        "http://quran.com/1:1",
        "https://evil.com/1:1",
        "https://quran.com.evil.com/1:1",
        "https://quran.com/1:1\n",
        "https://quran.com/1:1\r",
        "https://quran.com/1:1\t",
        "https://quran.com/1:1 ",
        " https://quran.com/1:1",
        "https://quran.com/1:1\0",
        "https://quran.com/1:1\127",
        "",
        nil,
        123,
        {},
    }
    for _, bad in ipairs(badUrls) do
        assert(Core.isSafeQuranUrl(bad) == false, "Expected unsafe URL rejection for: " .. tostring(bad))
    end
end
print("  Pass: Core.isSafeQuranUrl accepts valid HTTPS quran.com URLs and rejects unsafe inputs")

print("Test 20: Query length bounds (MAX_QUERY_LEN = 200)")
do
    assert(Core.MAX_QUERY_LEN == 200, "Expected Core.MAX_QUERY_LEN == 200")
    local longAscii = "   " .. string.rep("patience ", 40)
    local parsedLong = Core.parseVerseQuery(longAscii)
    assert(parsedLong.kind == "text")
    assert(#parsedLong.query <= Core.MAX_QUERY_LEN, "parseVerseQuery output exceeded MAX_QUERY_LEN")

    -- Multi-byte UTF-8 boundary clamp check (3-byte Arabic / Unicode chars)
    local longUtf8 = string.rep("\226\128\166", 90) -- 270 bytes (90 * 3 bytes)
    local clampedUtf8 = Core.clampQuery(longUtf8)
    assert(#clampedUtf8 <= 200 and (#clampedUtf8 % 3) == 0, "UTF-8 boundary split during clampQuery")
    local parsedUtf8 = Core.parseVerseQuery(longUtf8)
    assert(#parsedUtf8.query <= 200 and (#parsedUtf8.query % 3) == 0)

    local encodedInput = nil
    local requestedUrl = nil
    Core.searchVersesApi(
        function(url, cb)
            requestedUrl = url
            cb({ ok = true, status = 200, body = "SEARCH_OK" })
            return true
        end,
        function()
            return { search = { query = "bounded", total_results = 0, results = {} } }
        end,
        function(q)
            encodedInput = q
            return Core.urlEncode(q)
        end,
        string.rep("mercy ", 60),
        1,
        15,
        function(res, err)
            assert(err == nil and res ~= nil)
        end
    )
    assert(encodedInput ~= nil and #encodedInput <= Core.MAX_QUERY_LEN, "searchVersesApi did not cap query")
    assert(requestedUrl ~= nil and requestedUrl:find("api.quran.com/api/v4/search", 1, true) ~= nil)
end
print("  Pass: parseVerseQuery, clampQuery, and searchVersesApi enforce MAX_QUERY_LEN")

print("Test 21: Shared Core runtime helpers (verseKeyString, nowMs, ensureDataPath, read/writeJsonFile)")
do
    assert(Core.verseKeyString(1, 1) == "1:1")
    assert(Core.verseKeyString(60, 12, 13) == "60:12-13")
    assert(Core.verseKeyString(60, 12, 12) == "60:12")
    assert(Core.verseKeyString(60, 12, nil) == "60:12")

    assert(Core.nowMs({ nowMs = function() return 987654 end }) == 987654)
    local fallbackMs = Core.nowMs({})
    assert(type(fallbackMs) == "number" and fallbackMs > 0)
    local errFallbackMs = Core.nowMs({ nowMs = function() error("clock error") end })
    assert(type(errFallbackMs) == "number" and errFallbackMs > 0)

    local dirMock = {
        pluginDataDir = function()
            return "/tmp/qdir"
        end,
    }
    local slashDirMock = {
        pluginDataDir = function()
            return "/tmp/qdir/"
        end,
    }
    assert(Core.ensureDataPath(dirMock, nil, "v.json") == "/tmp/qdir/v.json")
    assert(Core.ensureDataPath(slashDirMock, nil, "v.json") == "/tmp/qdir/v.json")
    assert(Core.ensureDataPath(dirMock, "/cached/v.json", "v.json") == "/cached/v.json")

    local memFs = {}
    local mkCalled = nil
    local mockApi = {
        pluginDataDir = function() return "/tmp/qtest" end,
        mkdirAll = function(d) mkCalled = d end,
        readFile = function(p) return memFs[p] end,
        writeFile = function(p, c) memFs[p] = c; return true end,
        json = {
            encode = function(t) return "OK:" .. tostring(t.key) end,
            decode = function(s)
                local k = s:match("^OK:(.*)$")
                if k then return { key = k } end
                error("bad json")
            end,
        },
    }
    assert(Core.writeJsonFile(mockApi, "/tmp/qtest/data.json", { key = "abc" }) == true)
    assert(mkCalled == "/tmp/qtest")
    local readBack = Core.readJsonFile(mockApi, "/tmp/qtest/data.json")
    assert(readBack ~= nil and readBack.key == "abc")

    memFs["/tmp/qtest/bad.json"] = "{corrupt"
    assert(Core.readJsonFile(mockApi, "/tmp/qtest/bad.json") == nil)
    assert(Core.readJsonFile(mockApi, "/tmp/qtest/missing.json") == nil)
    assert(Core.writeJsonFile(mockApi, "", { key = "x" }) == false)
    assert(Core.writeJsonFile(mockApi, "/tmp/qtest/x.json", "not-a-table") == false)
end
print("  Pass: Shared runtime helpers handle valid, fallback, and error paths safely")

print("Test 22: Mocked main.luau widget integration (navigation, URL guard, 1.5s nowMs, long header)")
do
    local function findNodes(node, pred, out)
        out = out or {}
        if type(node) ~= "table" then
            return out
        end
        if pred(node) then
            table.insert(out, node)
        end
        for _, ch in ipairs(node.children or {}) do
            findNodes(ch, pred, out)
        end
        return out
    end

    local savedNoctalia = _G.noctalia
    local savedUi = _G.ui
    local savedDesktopWidget = _G.desktopWidget
    local savedPanel = _G.panel

    local mockFiles = {}
    local watchers = {}
    local openedCmds = {}
    local intervals = {}
    local widgetTree = nil
    local mockNowMs = 1000000

    local payloadStore = {}
    local function regPayload(tag, tbl)
        payloadStore[tag] = tbl
        return tag
    end

    local dailyVerse = Core.buildVerseObject(2, 255, "Allah! La ilaha illa Huwa.")
    local rangeVerse = Core.buildVerseRangeObject(60, 12, 13, {
        Core.buildVerseObject(60, 12, "O Prophet! When believing women come to you."),
        Core.buildVerseObject(60, 13, "O you who believe! Take not as friends a people."),
    })
    local unsafeVerse = Core.buildVerseObject(1, 1, "Unsafe url test")
    unsafeVerse.url = "javascript:alert(1)"

    _G.noctalia = {
        pluginDataDir = function()
            return "/tmp/quran_widget_int"
        end,
        mkdirAll = function() end,
        readFile = function(p)
            return mockFiles[p]
        end,
        writeFile = function(p, c)
            mockFiles[p] = c
            return true
        end,
        copyToClipboard = function()
            return true
        end,
        runAsync = function(cmd)
            table.insert(openedCmds, cmd)
        end,
        setUpdateInterval = function(ms)
            table.insert(intervals, ms)
        end,
        togglePanel = function() end,
        nowMs = function()
            return mockNowMs
        end,
        json = {
            encode = function(t)
                local tag = "JSON_" .. tostring(#openedCmds) .. "_" .. tostring(mockNowMs)
                payloadStore[tag] = t
                return tag
            end,
            decode = function(s)
                if type(s) == "string" and payloadStore[s] ~= nil then
                    return payloadStore[s]
                end
                if s == "MOCK_DAILY" then
                    return { verse = { translations = { { resource_id = 203, text = dailyVerse.text } } } }
                end
                return nil
            end,
        },
        http = function(_, cb)
            cb({ ok = true, status = 200, body = "MOCK_DAILY" })
            return true
        end,
        state = {
            set = function(k, v)
                for _, fn in ipairs(watchers[k] or {}) do
                    fn(v)
                end
            end,
            watch = function(k, fn)
                watchers[k] = watchers[k] or {}
                table.insert(watchers[k], fn)
            end,
        },
    }

    local function ctor(t)
        return function(props, children)
            return { type = t, props = props or {}, children = children or {} }
        end
    end
    _G.ui = {
        column = ctor("column"),
        row = ctor("row"),
        box = ctor("box"),
        label = ctor("label"),
        glyph = ctor("glyph"),
        separator = ctor("separator"),
        button = ctor("button"),
        input = ctor("input"),
        markdown = ctor("markdown"),
        scroll = ctor("scroll"),
    }
    _G.desktopWidget = {
        setWantsSecondTicks = function() end,
        render = function(tree)
            widgetTree = tree
        end,
    }
    _G.panel = {
        render = function() end,
        close = function() end,
        setNeedsFrameTick = function() end,
    }

    dofile("main.luau")
    assert(widgetTree ~= nil, "main.luau failed initial render")
    local initialRefNodes = findNodes(widgetTree, function(n)
        local s, a = Core.parseVerseKey(n.props.text)
        return n.type == "label" and s ~= nil and a ~= nil
    end)
    assert(#initialRefNodes == 1, "Expected initial daily verse ref label")
    local dailyRefText = initialRefNodes[1].props.text

    -- Select long Surah + multi-verse range (SURAH AL-MUMTAHANAH / 60:12-13)
    local selTag1 = regPayload("SEL_RANGE", { seq = 1, verse = rangeVerse })
    noctalia.state.set("selectedVerse", selTag1)

    local mumLabels = findNodes(widgetTree, function(n)
        return n.type == "label" and tostring(n.props.text):find("SURAH AL%-MUMTAHANAH")
    end)
    assert(#mumLabels == 1, "Expected SURAH AL-MUMTAHANAH header label")
    assert(mumLabels[1].props.fontSize == 14 and mumLabels[1].props.maxWidth == 267)

    local refLabels = findNodes(widgetTree, function(n)
        return n.type == "label" and n.props.text == "60:12-13"
    end)
    assert(#refLabels == 1 and refLabels[1].props.fontSize == 14)

    local rangeMds = findNodes(widgetTree, function(n)
        return n.type == "markdown"
    end)
    assert(#rangeMds == 2, "Expected 2 markdown lines for 60:12-13")

    -- Safe URL opens via xdg-open
    openVerse()
    assert(#openedCmds == 1 and openedCmds[1][1] == "xdg-open" and openedCmds[1][2] == "https://quran.com/60:12-13")

    -- historyBackAction -> daily verse, historyNextAction -> range verse, showTodayVerseAction -> daily verse
    historyBackAction()
    local backRef = findNodes(widgetTree, function(n)
        return n.type == "label" and n.props.text == dailyRefText
    end)
    assert(#backRef == 1, "historyBackAction should return to daily verse " .. tostring(dailyRefText))
    local backTodayBtn = findNodes(widgetTree, function(n)
        return n.type == "button" and n.props.text == "Back to Today"
    end)
    assert(#backTodayBtn == 0, "Returning to today's verse should clear Back to Today button")

    historyNextAction()
    local fwdRef = findNodes(widgetTree, function(n)
        return n.type == "label" and n.props.text == "60:12-13"
    end)
    assert(#fwdRef == 1, "historyNextAction should move forward to 60:12-13")

    showTodayVerseAction()
    local todayRefAfter = findNodes(widgetTree, function(n)
        return n.type == "label" and n.props.text == dailyRefText
    end)
    assert(#todayRefAfter == 1, "showTodayVerseAction should return to daily verse")
    local afterTodayBtn = findNodes(widgetTree, function(n)
        return n.type == "button" and n.props.text == "Back to Today"
    end)
    assert(#afterTodayBtn == 0, "showTodayVerseAction should clear Back to Today button")

    -- Unsafe URL rejection sets notice and never calls xdg-open
    local selTag2 = regPayload("SEL_UNSAFE", { seq = 2, verse = unsafeVerse })
    noctalia.state.set("selectedVerse", selTag2)
    openVerse()
    assert(#openedCmds == 1, "Unsafe URL must not invoke xdg-open")
    local errNotices = findNodes(widgetTree, function(n)
        return n.type == "label" and n.props.text == "Invalid verse URL"
    end)
    assert(#errNotices == 1, "Expected Invalid verse URL notice")

    -- 1.5s nowMs notice expiry: active at +1499ms, cleared at +1500ms
    mockNowMs = 1001499
    update()
    local stillNotices = findNodes(widgetTree, function(n)
        return n.type == "label" and n.props.text == "Invalid verse URL"
    end)
    assert(#stillNotices == 1, "Notice should remain active at +1499ms")

    mockNowMs = 1001500
    update()
    local expiredNotices = findNodes(widgetTree, function(n)
        return n.type == "label" and n.props.text == "Invalid verse URL"
    end)
    assert(#expiredNotices == 0, "Notice must expire cleanly at +1500ms")

    _G.noctalia = savedNoctalia
    _G.ui = savedUi
    _G.desktopWidget = savedDesktopWidget
    _G.panel = savedPanel
end
print("  Pass: main.luau navigation, URL security guard, 1.5s notice expiry, and 60:12-13 layout pass")

print("Test 23: Mocked search_panel.luau hover guard, query clamp, and 80-item LRU cache")
do
    local function findNodes(node, pred, out)
        out = out or {}
        if type(node) ~= "table" then
            return out
        end
        if pred(node) then
            table.insert(out, node)
        end
        for _, ch in ipairs(node.children or {}) do
            findNodes(ch, pred, out)
        end
        return out
    end

    local savedNoctalia = _G.noctalia
    local savedUi = _G.ui
    local savedDesktopWidget = _G.desktopWidget
    local savedPanel = _G.panel

    local mockFiles = {}
    local panelRenders = 0
    local panelTree = nil
    local mockNowMs = 5000000
    local jsonPayloads = {}
    local jsonSeq = 0

    _G.noctalia = {
        pluginDataDir = function()
            return "/tmp/quran_panel_test"
        end,
        mkdirAll = function() end,
        readFile = function(p)
            return mockFiles[p]
        end,
        writeFile = function(p, c)
            mockFiles[p] = c
            return true
        end,
        nowMs = function()
            return mockNowMs
        end,
        json = {
            encode = function(t)
                jsonSeq = jsonSeq + 1
                local tag = "P_" .. tostring(jsonSeq)
                jsonPayloads[tag] = t
                return tag
            end,
            decode = function(s)
                if type(s) == "string" and jsonPayloads[s] ~= nil then
                    return jsonPayloads[s]
                end
                if s == "MOCK_QURAN" then
                    return { verse = { translations = { { resource_id = 203, text = "Test ayah text." } } } }
                end
                return nil
            end,
        },
        http = function(_, cb)
            cb({ ok = true, status = 200, body = "MOCK_QURAN" })
            return true
        end,
        state = {
            set = function() end,
            watch = function() end,
        },
    }
    local function ctor(t)
        return function(props, children)
            return { type = t, props = props or {}, children = children or {} }
        end
    end
    _G.ui = {
        column = ctor("column"),
        row = ctor("row"),
        box = ctor("box"),
        label = ctor("label"),
        glyph = ctor("glyph"),
        separator = ctor("separator"),
        button = ctor("button"),
        input = ctor("input"),
        markdown = ctor("markdown"),
        scroll = ctor("scroll"),
    }
    _G.desktopWidget = {
        setWantsSecondTicks = function() end,
        render = function() end,
    }
    _G.panel = {
        render = function(tree)
            panelRenders = panelRenders + 1
            panelTree = tree
        end,
        close = function() end,
        setNeedsFrameTick = function() end,
    }

    dofile("search_panel.luau")
    onOpen()
    assert(panelTree ~= nil, "search_panel.luau did not render on open")

    -- Verify hover transition deduplication and leave reset
    local hoverCards = findNodes(panelTree, function(n)
        return n.type == "column" and type(n.props.onHover) == "function"
    end)
    assert(#hoverCards >= 1, "Expected hoverable cards in search panel")
    local rendersBefore = panelRenders
    hoverCards[1].props.onHover(true)
    assert(panelRenders == rendersBefore + 1, "First hover enter should trigger render")
    hoverCards[1].props.onHover(true)
    assert(panelRenders == rendersBefore + 1, "Repeated hover enter on same card must not re-render")
    hoverCards[1].props.onHover(false)
    assert(panelRenders == rendersBefore + 2, "Hover leave on active card must trigger render")
    hoverCards[1].props.onHover(false)
    assert(panelRenders == rendersBefore + 2, "Repeated hover leave must not re-render")

    -- Verify input clamping to Core.MAX_QUERY_LEN (200)
    local inputs = findNodes(panelTree, function(n)
        return n.type == "input"
    end)
    assert(#inputs == 1)
    inputs[1].props.onChange(string.rep("z", 260))
    local updatedInputs = findNodes(panelTree, function(n)
        return n.type == "input"
    end)
    assert(#updatedInputs == 1 and #updatedInputs[1].props.value == Core.MAX_QUERY_LEN)

    -- Verify 80-item LRU cache cap across 85 selections and onClose persistence
    inputs[1].props.onChange("")
    for a = 1, 85 do
        inputs[1].props.onSubmit("2:" .. tostring(a))
    end
    onClose()
    local savedCache = Core.readJsonFile(_G.noctalia, "/tmp/quran_panel_test/verse_cache.json")
    assert(savedCache ~= nil and type(savedCache.verses) == "table", "Expected verse_cache.json write")
    assert(#savedCache.verses == 80, "Expected 80-item LRU cap, got " .. tostring(#savedCache.verses))
    assert(savedCache.verses[1].number == 85 and savedCache.verses[80].number == 6)

    _G.noctalia = savedNoctalia
    _G.ui = savedUi
    _G.desktopWidget = savedDesktopWidget
    _G.panel = savedPanel
end
print("  Pass: search_panel.luau hover deduplication, 200-char clamp, and 80-item LRU eviction pass")

print("Test 24: Static hygiene & architecture audit across production Luau files")
do
    local prodFiles = {
        "main.luau",
        "search_panel.luau",
        "quran_core.luau",
        "lib/catalog.luau",
        "lib/text.luau",
        "lib/query.luau",
        "lib/storage.luau",
        "lib/api.luau",
    }
    for _, path in ipairs(prodFiles) do
        local chunk, loadErr = loadfile(path)
        assert(chunk ~= nil, "Syntax error in " .. path .. ": " .. tostring(loadErr))

        local fh = assert(io.open(path, "r"), "Could not open " .. path)
        local lineNo = 0
        for line in fh:lines() do
            lineNo = lineNo + 1
            if lineNo == 1 then
                assert(line == "--!nonstrict", path .. " must start with --!nonstrict")
            end
            -- Check for $-anchored + Lua patterns (e.g. %s+$)
            assert(
                line:find("+$", 1, true) == nil,
                string.format("Forbidden +$ Lua pattern in %s:%d: %s", path, lineNo, line)
            )
            -- Enforce .stylua.toml column_width = 120
            assert(
                #line <= 120,
                string.format("Line exceeds 120 cols (%d) in %s:%d", #line, path, lineNo)
            )
            -- Submodules under lib/ must never call require()
            if path:sub(1, 4) == "lib/" then
                assert(
                    line:find("require%s*%(") == nil,
                    string.format("Forbidden require() inside %s:%d", path, lineNo)
                )
            end
        end
        fh:close()
    end

    -- Enforce .stylua.toml column_width = 120 on the test suite too
    local tfh = assert(io.open("tests/test_edge_cases.lua", "r"))
    local tLineNo = 0
    for line in tfh:lines() do
        tLineNo = tLineNo + 1
        assert(
            #line <= 120,
            string.format("Line exceeds 120 cols (%d) in tests/test_edge_cases.lua:%d", #line, tLineNo)
        )
    end
    tfh:close()
end
print("  Pass: All 8 production .luau files pass --!nonstrict, <=120 cols, zero +$, and lib/ isolation")

print("All edge case unit tests PASSED")
