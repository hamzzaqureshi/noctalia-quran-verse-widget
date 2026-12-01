--!nonstrict

-- Shared Quran data, query engine, history stack, and API helpers.
-- Written in standard Lua/Luau-compatible subset so both Noctalia and `lua` tests run it directly.

local M = {}

M.QURAN_COM_API = "https://api.quran.com/api/v4/verses/by_key"
M.QURAN_CHAPTER_API = "https://api.quran.com/api/v4/verses/by_chapter"
M.QURAN_SEARCH_API = "https://api.quran.com/api/v4/search"
M.QURANENC_API = "https://quranenc.com/api/v1/translation/aya/english_hilali_khan"
M.USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) Noctalia-Quran-Verse-Widget/1.0"
M.TOTAL_QURAN_VERSES = 6236

-- 114 Surah transliterations
M.SURAH_NAMES = {
    "Al-Fatihah", "Al-Baqarah", "Ali 'Imran", "An-Nisa", "Al-Ma'idah", "Al-An'am",
    "Al-A'raf", "Al-Anfal", "At-Tawbah", "Yunus", "Hud", "Yusuf",
    "Ar-Ra'd", "Ibrahim", "Al-Hijr", "An-Nahl", "Al-Isra", "Al-Kahf",
    "Maryam", "Taha", "Al-Anbiya", "Al-Hajj", "Al-Mu'minun", "An-Nur",
    "Al-Furqan", "Ash-Shu'ara", "An-Naml", "Al-Qasas", "Al-'Ankabut", "Ar-Rum",
    "Luqman", "As-Sajdah", "Al-Ahzab", "Saba", "Fatir", "Ya-Sin",
    "As-Saffat", "Sad", "Az-Zumar", "Ghafir", "Fussilat", "Ash-Shura",
    "Az-Zukhruf", "Ad-Dukhan", "Al-Jathiyah", "Al-Ahqaf", "Muhammad", "Al-Fath",
    "Al-Hujurat", "Qaf", "Adh-Dhariyat", "At-Tur", "An-Najm", "Al-Qamar",
    "Ar-Rahman", "Al-Waqi'ah", "Al-Hadid", "Al-Mujadila", "Al-Hashr", "Al-Mumtahanah",
    "As-Saff", "Al-Jumu'ah", "Al-Munafiqun", "At-Taghabun", "At-Talaq", "At-Tahrim",
    "Al-Mulk", "Al-Qalam", "Al-Haqqah", "Al-Ma'arij", "Nuh", "Al-Jinn",
    "Al-Muzzammil", "Al-Muddaththir", "Al-Qiyamah", "Al-Insan", "Al-Mursalat", "An-Naba",
    "An-Nazi'at", "'Abasa", "At-Takwir", "Al-Infitar", "Al-Mutaffifin", "Al-Inshiqaq",
    "Al-Buruj", "At-Tariq", "Al-A'la", "Al-Ghashiyah", "Al-Fajr", "Al-Balad",
    "Ash-Shams", "Al-Layl", "Ad-Duha", "Ash-Sharh", "At-Tin", "Al-'Alaq",
    "Al-Qadr", "Al-Bayyinah", "Az-Zalzalah", "Al-'Adiyat", "Al-Qari'ah", "At-Takathur",
    "Al-'Asr", "Al-Humazah", "Al-Fil", "Quraysh", "Al-Ma'un", "Al-Kawthar",
    "Al-Kafirun", "An-Nasr", "Al-Masad", "Al-Ikhlas", "Al-Falaq", "An-Nas",
}

-- 114 Surah verse counts (sum = 6,236)
M.SURAH_VERSE_COUNTS = {
    7, 286, 200, 176, 120, 165, 206, 75, 129, 109,
    123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
    112, 78, 118, 64, 77, 227, 93, 88, 69, 60,
    34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
    54, 53, 89, 59, 37, 35, 38, 29, 18, 45,
    60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
    14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
    28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
    29, 19, 36, 25, 22, 17, 19, 26, 30, 20,
    15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
    11, 8, 3, 9, 5, 4, 7, 3, 6, 3,
    5, 4, 5, 6,
}

-- Common alternate spellings, phonetic variants, and English Surah titles -> Surah number
M.SURAH_ALIASES = {
    ["fatiha"] = 1, ["opener"] = 1, ["opening"] = 1,
    ["baqara"] = 2, ["cow"] = 2,
    ["imran"] = 3, ["aal imran"] = 3, ["al imran"] = 3,
    ["nisaa"] = 4, ["women"] = 4,
    ["maida"] = 5, ["table"] = 5,
    ["cattle"] = 6,
    ["heights"] = 7,
    ["spoils"] = 8,
    ["tawba"] = 9, ["tauba"] = 9, ["repentance"] = 9,
    ["jonah"] = 10,
    ["joseph"] = 12,
    ["thunder"] = 13,
    ["abraham"] = 14,
    ["bee"] = 16,
    ["bani israil"] = 17, ["night journey"] = 17,
    ["cave"] = 18,
    ["mary"] = 19,
    ["ta ha"] = 20,
    ["prophets"] = 21,
    ["pilgrimage"] = 22,
    ["muminoon"] = 23, ["believers"] = 23,
    ["noor"] = 24, ["light"] = 24,
    ["ant"] = 27,
    ["spider"] = 29,
    ["room"] = 30, ["romans"] = 30,
    ["sajda"] = 32,
    ["sheba"] = 34,
    ["yasin"] = 36, ["yaseen"] = 36, ["ya seen"] = 36,
    ["saad"] = 38,
    ["mumin"] = 40,
    ["ha mim"] = 41,
    ["jathiya"] = 45,
    ["victory"] = 48,
    ["star"] = 53,
    ["moon"] = 54,
    ["rehman"] = 55,
    ["waqia"] = 56,
    ["iron"] = 57,
    ["mujadilah"] = 58,
    ["mumtahana"] = 60,
    ["jumua"] = 62, ["jummah"] = 62, ["friday"] = 62,
    ["sovereignty"] = 67, ["kingdom"] = 67,
    ["pen"] = 68,
    ["haqqa"] = 69,
    ["noah"] = 71,
    ["muzzamil"] = 73, ["muzammil"] = 73,
    ["mudassir"] = 74, ["muddathir"] = 74,
    ["qiyama"] = 75, ["resurrection"] = 75,
    ["dahr"] = 76,
    ["dawn"] = 89,
    ["city"] = 90,
    ["sun"] = 91,
    ["lail"] = 92, ["night"] = 92,
    ["zuha"] = 93,
    ["inshirah"] = 94, ["alam nashrah"] = 94,
    ["fig"] = 95,
    ["iqra"] = 96,
    ["power"] = 97,
    ["bayyina"] = 98,
    ["zalzala"] = 99, ["zilzal"] = 99,
    ["qaria"] = 101,
    ["time"] = 103,
    ["humaza"] = 104,
    ["feel"] = 105, ["elephant"] = 105,
    ["quraish"] = 106,
    ["kausar"] = 108,
    ["kafiroon"] = 109,
    ["lahab"] = 111,
    ["tawhid"] = 112, ["sincerity"] = 112,
    ["naas"] = 114, ["mankind"] = 114,
}

-- Famous verse shortcuts -> { surah, ayah, label }
M.VERSE_ALIASES = {
    ["kursi"] = { surah = 2, ayah = 255, label = "Ayat al-Kursi" },
    ["ayat al kursi"] = { surah = 2, ayah = 255, label = "Ayat al-Kursi" },
    ["ayatul kursi"] = { surah = 2, ayah = 255, label = "Ayat al-Kursi" },
    ["ayat ul kursi"] = { surah = 2, ayah = 255, label = "Ayat al-Kursi" },
    ["throne verse"] = { surah = 2, ayah = 255, label = "Ayat al-Kursi" },
    ["bismillah"] = { surah = 1, ayah = 1, label = "Al-Fatihah 1:1" },
    ["basmala"] = { surah = 1, ayah = 1, label = "Al-Fatihah 1:1" },
    ["ayat al dayn"] = { surah = 2, ayah = 282, label = "Ayat al-Dayn" },
    ["dayn"] = { surah = 2, ayah = 282, label = "Ayat al-Dayn" },
    ["ayat al nur"] = { surah = 24, ayah = 35, label = "Ayat al-Nur" },
    ["light verse"] = { surah = 24, ayah = 35, label = "Ayat al-Nur" },
    ["amanar rasul"] = { surah = 2, ayah = 285, label = "Al-Baqarah 2:285" },
}

-- Popular quick-access entries for empty search state
M.QUICK_PICKS = {
    { surah = 1, ayah = 1, title = "Al-Fatihah 1:1", subtitle = "The Opening" },
    { surah = 2, ayah = 255, title = "Al-Baqarah 2:255", subtitle = "Ayat al-Kursi" },
    { surah = 18, ayah = 10, title = "Al-Kahf 18:10", subtitle = "Surah of the Cave" },
    { surah = 36, ayah = 1, title = "Ya-Sin 36:1", subtitle = "Surah Ya-Sin" },
    { surah = 55, ayah = 13, title = "Ar-Rahman 55:13", subtitle = "The Most Merciful" },
    { surah = 67, ayah = 1, title = "Al-Mulk 67:1", subtitle = "The Sovereignty" },
    { surah = 112, ayah = 1, title = "Al-Ikhlas 112:1", subtitle = "Sincerity" },
}

function M.trim(s)
    if s == nil then return "" end
    return tostring(s):gsub("^%s+", ""):gsub("%s+$", "")
end

function M.urlEncode(str)
    if str == nil then return "" end
    local s = tostring(str)
    s = s:gsub("\n", "\r\n")
    s = s:gsub("([^%w %-%_%.%~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
    s = s:gsub(" ", "+")
    return s
end

function M.cleanTranslation(text)
    if text == nil then return "" end
    local s = tostring(text):gsub("<sup[^>]*>.-</sup>", ""):gsub("<[^>]+>", "")
    s = s:gsub("^%d+%.%s*", ""):gsub("%s+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    -- Strip existing surrounding quotes to prevent double-quote artifacts
    s = s:gsub('^["\'“”]+', ""):gsub('["\'“”]+$', "")
    s = s:gsub('["\'“”]%.$', ".")
    return s:gsub("^%s+", ""):gsub("%s+$", "")
end

function M.formatVerseCitation(v)
    if v == nil then return "" end
    local surahName = tostring(v.surah or "")
    if not surahName:match("^Surah%s+") and not surahName:match("^SURAH%s+") then
        surahName = "Surah " .. surahName
    end
    return string.format("%s %d:%d", surahName, v.surahNumber or 1, v.number or 1)
end

function M.verseForDate(key)
    local yearStr, ydayStr = tostring(key):match("^(%d+)%-(%d+)$")
    local year = tonumber(yearStr) or 2026
    local yday = tonumber(ydayStr) or 1
    local leaps = math.floor((year - 1) / 4) - math.floor((year - 1) / 100) + math.floor((year - 1) / 400)
    local dayNum = (year - 1) * 365 + leaps + yday
    local remaining = ((dayNum - 1) % M.TOTAL_QURAN_VERSES) + 1

    for surah = 1, 114 do
        local count = M.SURAH_VERSE_COUNTS[surah]
        if remaining <= count then
            return surah, remaining
        end
        remaining = remaining - count
    end
    return 1, 1
end

function M.pickRandomVerse(curSurah, curAyah)
    local surah = math.random(1, 114)
    local maxAyah = M.SURAH_VERSE_COUNTS[surah] or 1
    local ayah = math.random(1, maxAyah)
    if curSurah ~= nil and curAyah ~= nil and surah == curSurah and ayah == curAyah and maxAyah > 1 then
        ayah = (ayah % maxAyah) + 1
    end
    return surah, ayah
end

function M.parseVerseKey(key)
    local s, a = tostring(key or ""):match("^(%d+):(%d+)$")
    if s == nil then return nil, nil end
    return tonumber(s), tonumber(a)
end

function M.buildVerseObject(surah, ayah, text)
    local surahNum = tonumber(surah) or 1
    local ayahNum = tonumber(ayah) or 1
    local surahName = M.SURAH_NAMES[surahNum] or ("Surah " .. tostring(surahNum))
    return {
        surah = surahName,
        surahNumber = surahNum,
        number = ayahNum,
        text = M.cleanTranslation(text),
        author = "Hilali-Khan",
        url = string.format("https://quran.com/%d:%d", surahNum, ayahNum),
    }
end

-- Text normalization & fuzzy matching for Surah search
function M.normalizeSearchText(s)
    if s == nil then return "" end
    local norm = string.lower(tostring(s))
    -- Normalize apostrophes/hyphens/punctuation to single spaces
    norm = norm:gsub("['’`%-_:/.,!?]+", " ")
    norm = norm:gsub("%s+", " ")
    return M.trim(norm)
end

local function stripLeadingPrefix(norm)
    local s = norm:gsub("^surah%s+", ""):gsub("^sura%s+", ""):gsub("^chapter%s+", "")
    local noArticle = s:gsub("^a[lndrshzt]+%s+", "")
    return s, noArticle
end

local function phoneticFold(s)
    local p = s:gsub(" ", "")
    p = p:gsub("aa", "a"):gsub("ee", "i"):gsub("oo", "u"):gsub("ou", "u")
    p = p:gsub("dh", "z"):gsub("th", "s")
    p = p:gsub("([a-z])%1", "%1")
    return p
end

local function levenshtein(a, b)
    local la, lb = #a, #b
    if la == 0 then return lb end
    if lb == 0 then return la end
    local prev = {}
    for j = 0, lb do prev[j] = j end
    for i = 1, la do
        local curr = { [0] = i }
        local ca = a:sub(i, i)
        for j = 1, lb do
            local cost = (ca == b:sub(j, j)) and 0 or 1
            local del = prev[j] + 1
            local ins = curr[j - 1] + 1
            local sub = prev[j - 1] + cost
            local m = del < ins and del or ins
            if sub < m then m = sub end
            curr[j] = m
        end
        prev = curr
    end
    return prev[lb]
end

local SURAH_INDEX = nil
local function getSurahIndex()
    if SURAH_INDEX ~= nil then return SURAH_INDEX end
    SURAH_INDEX = {}
    for i = 1, 114 do
        local name = M.SURAH_NAMES[i]
        local norm = M.normalizeSearchText(name)
        local _, noArt = stripLeadingPrefix(norm)
        SURAH_INDEX[i] = {
            number = i,
            name = name,
            ayahCount = M.SURAH_VERSE_COUNTS[i],
            norm = norm,
            compact = norm:gsub(" ", ""),
            noArt = noArt,
            noArtCompact = noArt:gsub(" ", ""),
            phonetic = phoneticFold(noArt),
        }
    end
    return SURAH_INDEX
end

local function scoreSurahCandidate(entry, qNorm, qNoArt, qCompact, qPhonetic)
    if entry.norm == qNorm or entry.noArt == qNoArt or entry.compact == qCompact or entry.noArtCompact == qCompact then
        return 100
    end
    if entry.noArt:sub(1, #qNoArt) == qNoArt and #qNoArt >= 2 then
        return 90
    end
    if entry.norm:sub(1, #qNorm) == qNorm and #qNorm >= 2 then
        return 88
    end
    if entry.compact:sub(1, #qCompact) == qCompact and #qCompact >= 2 then
        return 86
    end
    if #qNoArt >= 3 and (entry.norm:find(qNoArt, 1, true) or entry.compact:find(qCompact, 1, true)) then
        return 75
    end
    if #qPhonetic >= 3 and entry.phonetic == qPhonetic then
        return 82
    end
    if #qPhonetic >= 4 then
        local dist = levenshtein(qPhonetic, entry.phonetic)
        local maxLen = #qPhonetic > #entry.phonetic and #qPhonetic or #entry.phonetic
        local maxAllowed = maxLen <= 5 and 1 or 2
        if dist <= maxAllowed then
            return 72 - dist * 8
        end
    end
    return 0
end

function M.matchSurahs(rawQuery, limit)
    local qNorm = M.normalizeSearchText(rawQuery)
    if qNorm == "" then return {} end
    local qClean, qNoArt = stripLeadingPrefix(qNorm)
    local qCompact = qNoArt:gsub(" ", "")
    local qPhonetic = phoneticFold(qNoArt)

    local bestByNum = {}
    local function consider(num, score)
        if score <= 0 then return end
        local prev = bestByNum[num]
        if prev == nil or score > prev then
            bestByNum[num] = score
        end
    end

    local numExact = tonumber(qClean)
    if numExact ~= nil and numExact >= 1 and numExact <= 114 and math.floor(numExact) == numExact then
        consider(numExact, 120)
    end

    local aliasNum = M.SURAH_ALIASES[qClean] or M.SURAH_ALIASES[qNoArt]
    if aliasNum ~= nil then
        consider(aliasNum, 96)
    else
        for alias, sNum in pairs(M.SURAH_ALIASES) do
            if #qNoArt >= 3 and alias:sub(1, #qNoArt) == qNoArt then
                consider(sNum, 80)
            end
        end
    end

    local idx = getSurahIndex()
    for i = 1, 114 do
        consider(i, scoreSurahCandidate(idx[i], qClean, qNoArt, qCompact, qPhonetic))
    end

    local results = {}
    for num, score in pairs(bestByNum) do
        table.insert(results, {
            number = num,
            name = M.SURAH_NAMES[num],
            ayahCount = M.SURAH_VERSE_COUNTS[num],
            score = score,
        })
    end

    table.sort(results, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.number < b.number
    end)

    local maxItems = limit or 6
    while #results > maxItems do
        table.remove(results)
    end
    return results
end

local function validateVerseRef(surahNum, ayahNum, aliasLabel, surahs)
    if surahNum < 1 or surahNum > 114 then
        return { kind = "error", message = "Surah number must be between 1 and 114." }
    end
    local maxAyah = M.SURAH_VERSE_COUNTS[surahNum]
    if ayahNum < 1 or ayahNum > maxAyah then
        return {
            kind = "error",
            message = string.format("Surah %s (%d) has %d ayahs (1–%d).", M.SURAH_NAMES[surahNum], surahNum, maxAyah, maxAyah),
        }
    end
    return {
        kind = "verse",
        surah = surahNum,
        ayah = ayahNum,
        surahName = M.SURAH_NAMES[surahNum],
        ayahCount = maxAyah,
        aliasLabel = aliasLabel,
        surahs = surahs,
    }
end

function M.parseVerseQuery(rawQuery)
    local trimmed = M.trim(rawQuery)
    if trimmed == "" then
        return { kind = "empty" }
    end

    local norm = M.normalizeSearchText(trimmed)
    local stripped = norm:gsub("^surah%s+", ""):gsub("^sura%s+", ""):gsub("^chapter%s+", "")

    -- 1. Famous verse shortcuts (e.g. "ayat al-kursi", "kursi")
    local aliasHit = M.VERSE_ALIASES[norm] or M.VERSE_ALIASES[stripped]
    if aliasHit ~= nil then
        return validateVerseRef(aliasHit.surah, aliasHit.ayah, aliasHit.label)
    end

    -- 2. Numeric reference: 73:19, 73 19, 73.19, 73/19, s73:19, surah 73 ayah 19, 73:19-20
    local cleanNumRef = trimmed:gsub("^[sS][uU]?[rR]?[aA]?[hH]?%s*", "")
    local sStr, aStr = cleanNumRef:match("^(%d+)%s*[:/%.,%s]+%s*[aA]?[yY]?[aA]?[hH]?%s*(%d+)%s*%-?%s*%d*$")
    if sStr ~= nil and aStr ~= nil then
        return validateVerseRef(tonumber(sStr), tonumber(aStr))
    end

    -- 2b. "<Surah name> S:A" e.g. "Baqarah 2:255"
    local trailingS, trailingA = trimmed:match("%s+(%d+):(%d+)%s*$")
    if trailingS ~= nil and trailingA ~= nil then
        return validateVerseRef(tonumber(trailingS), tonumber(trailingA))
    end

    -- 3. Pure Surah number: 1..114 (or out-of-range number)
    local pureNum = cleanNumRef:match("^(%d+)$")
    if pureNum ~= nil then
        local n = tonumber(pureNum)
        if n < 1 or n > 114 then
            return { kind = "error", message = "Surah number must be between 1 and 114." }
        end
        return {
            kind = "surah",
            query = trimmed,
            surahs = { { number = n, name = M.SURAH_NAMES[n], ayahCount = M.SURAH_VERSE_COUNTS[n], score = 120 } },
        }
    end

    -- 4. "<Surah name or alias> <ayah>" e.g. "Baqarah 255", "Al-Muzzammil:19", "surah yasin ayah 82"
    local prefixPart, tailAyah = trimmed:match("^(.-[%a'’])%s*[:/%.,%s]+%s*[aA]?[yY]?[aA]?[hH]?%s*(%d+)%s*%-?%s*%d*$")
    if prefixPart ~= nil and tailAyah ~= nil then
        local surahMatches = M.matchSurahs(prefixPart, 4)
        if #surahMatches > 0 and surahMatches[1].score >= 60 then
            return validateVerseRef(surahMatches[1].number, tonumber(tailAyah), nil, surahMatches)
        end
    end

    -- 5. Surah name match vs keyword search
    local surahMatches = M.matchSurahs(trimmed, 6)
    if #surahMatches > 0 and surahMatches[1].score >= 85 then
        return {
            kind = "surah",
            query = trimmed,
            surahs = surahMatches,
        }
    end

    return {
        kind = "text",
        query = trimmed,
        surahs = surahMatches,
    }
end

-- Viewing History Stack (pure state machine)
function M.createHistory(maxEntries)
    return {
        items = {},
        index = 0,
        maxEntries = maxEntries or 50,
    }
end

function M.historyPush(hist, verseObj)
    if hist == nil or verseObj == nil then return false end
    if verseObj.surahNumber == nil or verseObj.number == nil then return false end

    if hist.index > 0 then
        local cur = hist.items[hist.index]
        if cur ~= nil and cur.surahNumber == verseObj.surahNumber and cur.number == verseObj.number then
            hist.items[hist.index] = verseObj
            return false
        end
        while #hist.items > hist.index do
            table.remove(hist.items)
        end
    end

    table.insert(hist.items, verseObj)
    while #hist.items > (hist.maxEntries or 50) do
        table.remove(hist.items, 1)
    end
    hist.index = #hist.items
    return true
end

function M.historyCanBack(hist)
    return hist ~= nil and hist.index > 1
end

function M.historyCanForward(hist)
    return hist ~= nil and hist.index > 0 and hist.index < #hist.items
end

function M.historyBack(hist)
    if not M.historyCanBack(hist) then return nil end
    hist.index = hist.index - 1
    return hist.items[hist.index]
end

function M.historyForward(hist)
    if not M.historyCanForward(hist) then return nil end
    hist.index = hist.index + 1
    return hist.items[hist.index]
end

-- API Response Parsers (pure, testable without network)
function M.parseQuranComVerseResponse(decoded, surah, ayah)
    if decoded == nil or decoded.verse == nil or decoded.verse.translations == nil or #decoded.verse.translations == 0 then
        return nil
    end
    local transText = decoded.verse.translations[1].text or ""
    for _, t in ipairs(decoded.verse.translations) do
        if t.resource_id == 203 and t.text then
            transText = t.text
            break
        end
    end
    return M.buildVerseObject(surah, ayah, transText)
end

function M.parseQuranEncVerseResponse(decoded, surah, ayah)
    if decoded == nil or decoded.result == nil or decoded.result.translation == nil then
        return nil
    end
    return M.buildVerseObject(surah, ayah, decoded.result.translation)
end

function M.parseSearchResponse(decoded)
    if decoded == nil or decoded.search == nil then
        return nil
    end
    local s = decoded.search
    local items = {}
    if s.results ~= nil then
        for _, r in ipairs(s.results) do
            local surahNum, ayahNum = M.parseVerseKey(r.verse_key)
            if surahNum ~= nil and ayahNum ~= nil then
                local hasTranslation = (r.translations ~= nil and #r.translations > 0)
                local rawText = ""
                if hasTranslation then
                    rawText = r.translations[1].text or ""
                    for _, t in ipairs(r.translations) do
                        if t.resource_id == 203 and t.text then
                            rawText = t.text
                            break
                        end
                    end
                elseif r.highlighted ~= nil then
                    rawText = r.highlighted
                elseif r.text ~= nil then
                    rawText = r.text
                end
                local v = M.buildVerseObject(surahNum, ayahNum, rawText)
                v.verseKey = r.verse_key
                v.hasTranslation = hasTranslation
                table.insert(items, v)
            end
        end
    end
    return {
        query = s.query or "",
        totalResults = tonumber(s.total_results) or #items,
        currentPage = tonumber(s.current_page) or 1,
        totalPages = tonumber(s.total_pages) or 1,
        results = items,
    }
end

function M.parseChapterResponse(decoded, surah)
    if decoded == nil or decoded.verses == nil then
        return nil
    end
    local items = {}
    for _, v in ipairs(decoded.verses) do
        local sNum, aNum = M.parseVerseKey(v.verse_key)
        sNum = sNum or surah
        aNum = aNum or tonumber(v.verse_number) or 1
        local rawText = ""
        if v.translations ~= nil and #v.translations > 0 then
            rawText = v.translations[1].text or ""
        end
        table.insert(items, M.buildVerseObject(sNum, aNum, rawText))
    end
    local pag = decoded.pagination or {}
    return {
        surah = surah,
        currentPage = tonumber(pag.current_page) or 1,
        totalPages = tonumber(pag.total_pages) or 1,
        totalRecords = tonumber(pag.total_records) or #items,
        results = items,
    }
end

-- Unified network fetchers (dependency-injected for easy testing & Noctalia use)
function M.fetchVerseData(httpGetFn, jsonDecodeFn, surah, ayah, callback)
    local function tryQuranEncFallback()
        local encUrl = string.format("%s/%d/%d", M.QURANENC_API, surah, ayah)
        local started = httpGetFn(encUrl, function(res)
            if not res.ok or res.status < 200 or res.status >= 300 then
                callback(nil, res.status)
                return
            end
            local parsed = M.parseQuranEncVerseResponse(jsonDecodeFn(res.body), surah, ayah)
            if parsed == nil then
                callback(nil, "invalid")
                return
            end
            callback(parsed, nil)
        end)
        if not started then
            callback(nil, "start")
        end
    end

    local primaryUrl = string.format("%s/%d:%d?translations=203", M.QURAN_COM_API, surah, ayah)
    local started = httpGetFn(primaryUrl, function(res)
        if res.ok and res.status >= 200 and res.status < 300 then
            local parsed = M.parseQuranComVerseResponse(jsonDecodeFn(res.body), surah, ayah)
            if parsed ~= nil then
                callback(parsed, nil)
                return
            end
        end
        tryQuranEncFallback()
    end)

    if not started then
        tryQuranEncFallback()
    end
end

function M.searchVersesApi(httpGetFn, jsonDecodeFn, encodeFn, query, page, size, callback)
    local encoder = encodeFn or M.urlEncode
    local q = encoder(query)
    local pg = tonumber(page) or 1
    local sz = tonumber(size) or 15
    local url = string.format("%s?q=%s&size=%d&page=%d&translations=203", M.QURAN_SEARCH_API, q, sz, pg)

    local started = httpGetFn(url, function(res)
        if not res.ok or res.status < 200 or res.status >= 300 then
            callback(nil, res.status)
            return
        end
        local parsed = M.parseSearchResponse(jsonDecodeFn(res.body))
        if parsed == nil then
            callback(nil, "invalid")
            return
        end
        callback(parsed, nil)
    end)
    if not started then
        callback(nil, "start")
    end
end

function M.fetchSurahAyahsApi(httpGetFn, jsonDecodeFn, surah, page, perPage, callback)
    local pg = tonumber(page) or 1
    local pp = tonumber(perPage) or 20
    local url = string.format("%s/%d?translations=203&per_page=%d&page=%d", M.QURAN_CHAPTER_API, surah, pp, pg)

    local started = httpGetFn(url, function(res)
        if not res.ok or res.status < 200 or res.status >= 300 then
            callback(nil, res.status)
            return
        end
        local parsed = M.parseChapterResponse(jsonDecodeFn(res.body), surah)
        if parsed == nil then
            callback(nil, "invalid")
            return
        end
        callback(parsed, nil)
    end)
    if not started then
        callback(nil, "start")
    end
end

return M
