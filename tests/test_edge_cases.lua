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

print("All edge case unit tests PASSED")
