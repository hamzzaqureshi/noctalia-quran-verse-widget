local Core = dofile("quran_core.luau")

print("Test 1: Normal translation")
local t1 = Core.cleanTranslation('“In the Name of Allah, the Most Beneficent, the Most Merciful.”')
assert(t1 == "In the Name of Allah, the Most Beneficent, the Most Merciful.", "Test 1 failed: " .. t1)
print("  Pass: " .. t1)

print("Test 2: Surah Al-Mu'minun 23:72 with Arabic calligraphy")
local raw23_72 = '“Or is it that you (O Muhammad صلى الله عليه وسلم) ask them for some wages? But the recompense of your Lord is better, and He is the Best of those who give sustenance.”'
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
        { verse_key = "73:1", verse_number = 1, translations = { { text = "O you wrapped in garments!<sup foot_note=1>1</sup>" } } },
    },
    pagination = { current_page = 1, total_pages = 2, total_records = 20 },
}, 73)
assert(#parsedChapter.results == 1 and parsedChapter.results[1].text == "O you wrapped in garments!")
assert(parsedChapter.totalPages == 2)
print("  Pass: Search and chapter payload parsers clean tags and track translation state")

print("Test 14: UTF-8 and Markdown-safe preview truncation")
local arabicMixed = "Verily **Muhammad صلى الله عليه وسلم** is the **Messenger** of Allah to all mankind."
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
                    return { verse = { translations = { { resource_id = 203, text = "When Allah Alone is mentioned." } } } }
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
    local clearBtns = findNodes(panelTree, function(n) return n.type == "button" and n.props.key == "search_clear_btn" end)
    assert(#clearBtns == 1 and clearBtns[1].props.glyph == "x", "Clear button must have key and x glyph")
    inputs[1].props.onSubmit("39:45")
    assert(stateStore.selectedVerse ~= nil and stateStore.selectedVerse:find("|39|45|"), "Search selection failed")

    -- Clear query to empty state, then verify Clear recent appears and clears cleanly
    clearBtns[1].props.onClick()
    local clearRecentBtns = findNodes(panelTree, function(n) return n.type == "button" and n.props.text == "Clear recent" end)
    assert(#clearRecentBtns == 1, "Expected Clear recent button after selection")
    clearRecentBtns[1].props.onClick()
    local clearRecentAfter = findNodes(panelTree, function(n) return n.type == "button" and n.props.text == "Clear recent" end)
    assert(#clearRecentAfter == 0, "Clear recent should disappear once cleared")

    -- Verify SURAH AZ-ZUMAR header caps maxWidth, and long Surahs (e.g. 74:56) scale down fontSize
    local surahLabels = findNodes(widgetTree, function(n) return n.type == "label" and tostring(n.props.text):find("SURAH AZ%-ZUMAR") end)
    assert(#surahLabels == 1 and surahLabels[1].props.fontSize == 18 and surahLabels[1].props.maxWidth == 285)
    stateStore.selectedVerse = nil
    inputs[1].props.onSubmit("74:56")
    local longLabels = findNodes(widgetTree, function(n) return n.type == "label" and tostring(n.props.text):find("SURAH AL%-MUDDATHTHIR") end)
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

print("All edge case unit tests PASSED")
