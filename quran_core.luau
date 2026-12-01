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
M.MAX_VERSE_RANGE = 20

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
    local str = tostring(s)
    local b, e = 1, #str
    while b <= e do
        local c = string.byte(str, b)
        if c ~= 32 and c ~= 9 and c ~= 10 and c ~= 13 then break end
        b = b + 1
    end
    while e >= b do
        local c = string.byte(str, e)
        if c ~= 32 and c ~= 9 and c ~= 10 and c ~= 13 then break end
        e = e - 1
    end
    if b > e then return "" end
    return str:sub(b, e)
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

local function stripOuterQuotesFast(s)
    -- Strip leading ASCII/UTF-8 curly quotes
    local changed = true
    while changed and #s > 0 do
        changed = false
        local b = string.byte(s, 1)
        if b == 34 or b == 39 then -- " or '
            s = s:sub(2)
            changed = true
        elseif #s >= 3 and s:sub(1, 3) == "\226\128\156" or (#s >= 3 and s:sub(1, 3) == "\226\128\157") then
            s = s:sub(4)
            changed = true
        end
    end
    -- Strip trailing ASCII/UTF-8 curly quotes (and quote before final period)
    changed = true
    while changed and #s > 0 do
        changed = false
        local len = #s
        local last = string.byte(s, len)
        if last == 34 or last == 39 then
            s = s:sub(1, len - 1)
            changed = true
        elseif len >= 3 and (s:sub(len - 2, len) == "\226\128\156" or s:sub(len - 2, len) == "\226\128\157") then
            s = s:sub(1, len - 3)
            changed = true
        elseif last == 46 and len >= 2 then -- ends with '.'
            local prev = string.byte(s, len - 1)
            if prev == 34 or prev == 39 then
                s = s:sub(1, len - 2) .. "."
                changed = true
            elseif len >= 4 and (s:sub(len - 3, len - 1) == "\226\128\156" or s:sub(len - 3, len - 1) == "\226\128\157") then
                s = s:sub(1, len - 4) .. "."
                changed = true
            end
        end
    end
    return s
end

function M.cleanTranslation(text)
    if text == nil then return "" end
    local s = tostring(text)
    if s:find("<", 1, true) ~= nil then
        s = s:gsub("<sup[^>]*>.-</sup>", ""):gsub("<[^>]+>", "")
    end
    s = s:gsub("^%d+%.%s*", "")
    if s:find("%s%s") ~= nil or s:find("[\t\r\n]") ~= nil then
        s = s:gsub("%s+", " ")
    end
    s = M.trim(stripOuterQuotesFast(M.trim(s)))
    return s
end

function M.highlightSearchSnippet(text)
    if text == nil then return "" end
    local s = tostring(text):gsub("<sup[^>]*>.-</sup>", "")
    s = s:gsub("<em>(.-)</em>", "**%1**")
    return M.cleanTranslation(s)
end

function M.cleanVerseLines(text)
    if text == nil then return "" end
    local lines = {}
    for line in tostring(text):gmatch("[^\r\n]+") do
        local c = M.cleanTranslation(line)
        if c ~= "" then
            table.insert(lines, c)
        end
    end
    return table.concat(lines, "\n")
end
-- UTF-8 codepoint-safe truncation that keeps Markdown **bold** markers balanced
function M.truncateMarkdownPreview(text, maxChars)
    local s = tostring(text or "")
    local limit = maxChars or 210
    if s == "" or limit <= 0 then return "" end

    local count = 0
    local cutByte = nil
    for i = 1, #s do
        local b = string.byte(s, i)
        if b < 128 or b >= 192 then
            count = count + 1
            if count > limit then
                cutByte = i - 1
                break
            end
        end
    end

    if cutByte == nil then
        return s
    end

    local sliced = s:sub(1, cutByte)
    -- Prefer cutting at a word boundary when near the end
    local lastSpace = sliced:match("^.*()%s+")
    if lastSpace ~= nil and lastSpace > math.floor(#sliced * 0.7) then
        sliced = sliced:sub(1, lastSpace - 1)
    end
    sliced = sliced:gsub("%s+$", ""):gsub("%*$", "")

    local _, boldCount = sliced:gsub("%*%*", "")
    if (boldCount % 2) == 1 then
        sliced = sliced .. "**"
    end
    return sliced .. "…"
end

function M.formatVerseRef(v)
    if v == nil then return "" end
    local s = tonumber(v.surahNumber) or 1
    local a = tonumber(v.number) or 1
    local e = tonumber(v.endNumber)
    if e ~= nil and e > a then
        return string.format("%d:%d-%d", s, a, e)
    end
    return string.format("%d:%d", s, a)
end

function M.formatVerseCitation(v)
    if v == nil then return "" end
    local surahName = tostring(v.surah or "")
    if not surahName:match("^Surah%s+") and not surahName:match("^SURAH%s+") then
        surahName = "Surah " .. surahName
    end
    return string.format("%s %s", surahName, M.formatVerseRef(v))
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

function M.buildVerseObject(surah, ayah, text, endAyah)
    local surahNum = tonumber(surah) or 1
    local ayahNum = tonumber(ayah) or 1
    local endNum = tonumber(endAyah)
    local surahName = M.SURAH_NAMES[surahNum] or ("Surah " .. tostring(surahNum))
    local isRange = (endNum ~= nil and endNum > ayahNum)
    local obj = {
        surah = surahName,
        surahNumber = surahNum,
        number = ayahNum,
        text = isRange and M.cleanVerseLines(text) or M.cleanTranslation(text),
        author = "Hilali-Khan",
        url = string.format("https://quran.com/%d:%d", surahNum, ayahNum),
    }
    if isRange then
        obj.endNumber = endNum
        obj.url = string.format("https://quran.com/%d:%d-%d", surahNum, ayahNum, endNum)
    end
    return obj
end

function M.buildVerseRangeObject(surah, startAyah, endAyah, versesList)
    local sNum = tonumber(surah) or 1
    local startN = tonumber(startAyah) or 1
    local endN = tonumber(endAyah) or startN
    if endN <= startN and type(versesList) == "table" and #versesList == 1 then
        return M.buildVerseObject(sNum, startN, versesList[1].text or "")
    end

    local byNum = {}
    for _, v in ipairs(versesList or {}) do
        if v ~= nil and v.number ~= nil then
            byNum[tonumber(v.number)] = M.cleanTranslation(v.text or "")
        end
    end

    local parts = {}
    for a = startN, endN do
        local t = byNum[a]
        if t ~= nil and t ~= "" then
            table.insert(parts, string.format("(%d) %s", a, t))
        end
    end
    local combinedText = table.concat(parts, "\n")
    return M.buildVerseObject(sNum, startN, combinedText, endN)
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

local function validateVerseRef(surahNum, ayahNum, endAyahNum, aliasLabel, surahs)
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
    if endAyahNum ~= nil then
        if endAyahNum < 1 or endAyahNum > maxAyah then
            return {
                kind = "error",
                message = string.format("Surah %s (%d) has %d ayahs (1–%d).", M.SURAH_NAMES[surahNum], surahNum, maxAyah, maxAyah),
            }
        end
        if endAyahNum < ayahNum then
            return {
                kind = "error",
                message = string.format("End ayah (%d) must be >= start ayah (%d).", endAyahNum, ayahNum),
            }
        end
        if (endAyahNum - ayahNum + 1) > M.MAX_VERSE_RANGE then
            return {
                kind = "error",
                message = string.format("Range is limited to %d ayahs at a time (e.g. %d:%d-%d).", M.MAX_VERSE_RANGE, surahNum, ayahNum, ayahNum + 4),
            }
        end
        if endAyahNum == ayahNum then
            endAyahNum = nil
        end
    end
    return {
        kind = "verse",
        surah = surahNum,
        ayah = ayahNum,
        endAyah = endAyahNum,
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
        return validateVerseRef(aliasHit.surah, aliasHit.ayah, nil, aliasHit.label)
    end

    -- 2. Numeric reference or range: 73:19, 1:3-5, 73 19, 73.19, 73/19, surah 1 ayah 3-5
    local cleanNumRef = trimmed:gsub("^[sS][uU]?[rR]?[aA]?[hH]?%s*", "")
    local sStr, aStr, eStr = cleanNumRef:match("^(%d+)%s*[:/%.,%s]+%s*[aA]?[yY]?[aA]?[hH]?%s*(%d+)%s*%-%s*(%d+)%s*$")
    if sStr ~= nil and aStr ~= nil and eStr ~= nil then
        return validateVerseRef(tonumber(sStr), tonumber(aStr), tonumber(eStr))
    end
    sStr, aStr = cleanNumRef:match("^(%d+)%s*[:/%.,%s]+%s*[aA]?[yY]?[aA]?[hH]?%s*(%d+)%s*$")
    if sStr ~= nil and aStr ~= nil then
        return validateVerseRef(tonumber(sStr), tonumber(aStr), nil)
    end

    -- 2b. "<Surah name> S:A" or "<Surah name> S:A-B" e.g. "Baqarah 2:255-257"
    local tS, tA, tE = trimmed:match("%s+(%d+):(%d+)%s*%-%s*(%d+)%s*$")
    if tS ~= nil and tA ~= nil and tE ~= nil then
        return validateVerseRef(tonumber(tS), tonumber(tA), tonumber(tE))
    end
    tS, tA = trimmed:match("%s+(%d+):(%d+)%s*$")
    if tS ~= nil and tA ~= nil then
        return validateVerseRef(tonumber(tS), tonumber(tA), nil)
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

    -- 4. "<Surah name or alias> <ayah>" or "<Surah> <start>-<end>" e.g. "fatiha 3-5", "Baqarah 255"
    local prefixPart, tailStart, tailEnd = trimmed:match("^(.-[%a'’])%s*[:/%.,%s]+%s*[aA]?[yY]?[aA]?[hH]?%s*(%d+)%s*%-%s*(%d+)%s*$")
    if prefixPart ~= nil and tailStart ~= nil and tailEnd ~= nil then
        local surahMatches = M.matchSurahs(prefixPart, 4)
        if #surahMatches > 0 and surahMatches[1].score >= 60 then
            return validateVerseRef(surahMatches[1].number, tonumber(tailStart), tonumber(tailEnd), nil, surahMatches)
        end
    end
    local tailAyah
    prefixPart, tailAyah = trimmed:match("^(.-[%a'’])%s*[:/%.,%s]+%s*[aA]?[yY]?[aA]?[hH]?%s*(%d+)%s*$")
    if prefixPart ~= nil and tailAyah ~= nil then
        local surahMatches = M.matchSurahs(prefixPart, 4)
        if #surahMatches > 0 and surahMatches[1].score >= 60 then
            return validateVerseRef(surahMatches[1].number, tonumber(tailAyah), nil, nil, surahMatches)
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
        if cur ~= nil and cur.surahNumber == verseObj.surahNumber and cur.number == verseObj.number and cur.endNumber == verseObj.endNumber then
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

local function sanitizePersistedVerse(v, skipClean)
    if type(v) ~= "table" then return nil end
    local sNum = tonumber(v.surahNumber)
    local aNum = tonumber(v.number)
    if sNum == nil or aNum == nil or sNum < 1 or sNum > 114 then return nil end
    local maxAyah = M.SURAH_VERSE_COUNTS[sNum] or 1
    if aNum < 1 or aNum > maxAyah then return nil end
    local eNum = tonumber(v.endNumber)
    local txt = tostring(v.text or "")
    if eNum ~= nil and (eNum <= aNum or eNum > maxAyah) then
        eNum = nil
    elseif eNum ~= nil then
        txt = txt:gsub(" %((%d+)%) ", "\n(%1) ")
    end
    if skipClean then
        local surahName = M.SURAH_NAMES[sNum] or ("Surah " .. tostring(sNum))
        local obj = {
            surah = surahName,
            surahNumber = sNum,
            number = aNum,
            text = txt,
            author = "Hilali-Khan",
            url = (eNum ~= nil)
                and string.format("https://quran.com/%d:%d-%d", sNum, aNum, eNum)
                or string.format("https://quran.com/%d:%d", sNum, aNum),
        }
        if eNum ~= nil then obj.endNumber = eNum end
        return obj
    end
    return M.buildVerseObject(sNum, aNum, txt, eNum)
end

function M.exportHistory(hist)
    if hist == nil or type(hist.items) ~= "table" then
        return { items = {}, index = 0 }
    end
    return {
        items = hist.items,
        index = hist.index or 0,
    }
end

function M.importHistory(hist, data)
    if hist == nil or type(data) ~= "table" or type(data.items) ~= "table" then
        return false
    end
    local cleaned = {}
    local maxEntries = hist.maxEntries or 50
    for _, raw in ipairs(data.items) do
        local v = sanitizePersistedVerse(raw)
        if v ~= nil then
            table.insert(cleaned, v)
        end
    end
    while #cleaned > maxEntries do
        table.remove(cleaned, 1)
    end
    hist.items = cleaned
    if #cleaned == 0 then
        hist.index = 0
        return false
    end
    local idx = tonumber(data.index) or #cleaned
    if idx < 1 then idx = 1 end
    if idx > #cleaned then idx = #cleaned end
    hist.index = math.floor(idx)
    return true
end

function M.exportRecent(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for _, raw in ipairs(list) do
        local v = sanitizePersistedVerse(raw, true)
        if v ~= nil then
            table.insert(out, v)
        end
    end
    return out
end

function M.importRecent(rawList, maxItems)
    local out = {}
    if type(rawList) ~= "table" then return out end
    local seen = {}
    local cap = maxItems or 4
    for _, raw in ipairs(rawList) do
        local v = sanitizePersistedVerse(raw)
        if v ~= nil then
            local key = tostring(v.surahNumber) .. ":" .. tostring(v.number)
            if not seen[key] then
                seen[key] = true
                table.insert(out, v)
                if #out >= cap then break end
            end
        end
    end
    return out
end

function M.exportVerseCache(cacheMap, orderList, maxItems)
    local out = {}
    if type(cacheMap) ~= "table" then return out end
    local cap = maxItems or 250
    local seen = {}
    if type(orderList) == "table" then
        for _, key in ipairs(orderList) do
            local v = sanitizePersistedVerse(cacheMap[key], true)
            if v ~= nil and not seen[key] then
                seen[key] = true
                table.insert(out, v)
                if #out >= cap then return out end
            end
        end
    end
    for key, raw in pairs(cacheMap) do
        if not seen[key] then
            local v = sanitizePersistedVerse(raw, true)
            if v ~= nil then
                seen[key] = true
                table.insert(out, v)
                if #out >= cap then break end
            end
        end
    end
    return out
end

function M.importVerseCache(rawList, maxItems)
    local cacheMap = {}
    local orderList = {}
    if type(rawList) ~= "table" then return cacheMap, orderList end
    local cap = maxItems or 250
    for _, raw in ipairs(rawList) do
        local v = sanitizePersistedVerse(raw, true)
        if v ~= nil then
            local key = tostring(v.surahNumber) .. ":" .. tostring(v.number)
            if cacheMap[key] == nil then
                cacheMap[key] = v
                table.insert(orderList, key)
                if #orderList >= cap then break end
            end
        end
    end
    return cacheMap, orderList
end

function M.searchLocalVerses(verses, rawQuery)
    local q = string.lower(M.trim(rawQuery))
    if q == "" or type(verses) ~= "table" then return {} end
    local matches = {}
    local seen = {}
    for _, v in ipairs(verses) do
        if v ~= nil and v.surahNumber ~= nil and v.number ~= nil then
            local key = tostring(v.surahNumber) .. ":" .. tostring(v.number)
            if not seen[key] then
                local hay = string.lower(tostring(v.surah or "") .. " " .. tostring(v.text or ""))
                if hay:find(q, 1, true) ~= nil then
                    seen[key] = true
                    table.insert(matches, v)
                end
            end
        end
    end
    return matches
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
                v.highlightedText = M.highlightSearchSnippet(rawText)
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
function M.makeHttpGet(httpFn)
    return function(url, callback)
        return httpFn({
            url = url,
            method = "GET",
            headers = { "Accept: application/json", "User-Agent: " .. M.USER_AGENT },
        }, callback)
    end
end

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

function M.fetchVerseRangeData(httpGetFn, jsonDecodeFn, surah, startAyah, endAyah, callback)
    local sNum = tonumber(surah) or 1
    local sAyah = tonumber(startAyah) or 1
    local eAyah = tonumber(endAyah) or sAyah
    if eAyah <= sAyah then
        M.fetchVerseData(httpGetFn, jsonDecodeFn, sNum, sAyah, function(v, err)
            if v ~= nil then
                callback({ combined = v, items = { v } }, nil)
            else
                callback(nil, err)
            end
        end)
        return
    end

    local function fallbackSequential()
        local collected = {}
        local function fetchNext(curAyah)
            if curAyah > eAyah then
                local combined = M.buildVerseRangeObject(sNum, sAyah, eAyah, collected)
                callback({ combined = combined, items = collected }, nil)
                return
            end
            M.fetchVerseData(httpGetFn, jsonDecodeFn, sNum, curAyah, function(v, err)
                if v == nil then
                    callback(nil, err)
                    return
                end
                table.insert(collected, v)
                fetchNext(curAyah + 1)
            end)
        end
        fetchNext(sAyah)
    end

    local url = string.format("%s/%d?translations=203&from=%d&to=%d&per_page=50", M.QURAN_CHAPTER_API, sNum, sAyah, eAyah)
    local started = httpGetFn(url, function(res)
        if res.ok and res.status >= 200 and res.status < 300 then
            local parsed = M.parseChapterResponse(jsonDecodeFn(res.body), sNum)
            if parsed ~= nil and parsed.results ~= nil and #parsed.results > 0 then
                local items = {}
                for _, item in ipairs(parsed.results) do
                    if item.number >= sAyah and item.number <= eAyah then
                        table.insert(items, item)
                    end
                end
                if #items == (eAyah - sAyah + 1) then
                    local combined = M.buildVerseRangeObject(sNum, sAyah, eAyah, items)
                    callback({ combined = combined, items = items }, nil)
                    return
                end
            end
        end
        fallbackSequential()
    end)
    if not started then
        fallbackSequential()
    end
end

return M
