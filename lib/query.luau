--!nonstrict

-- Query clamping, normalization, fuzzy Surah matching, and Surah/Ayah/range parsing.

local M = {}

M.MAX_QUERY_LEN = 200

local Catalog = nil
local Text = nil
local SURAH_INDEX = nil

function M.init(catalogModule, textModule)
    Catalog = catalogModule
    Text = textModule
    SURAH_INDEX = nil
end

local function isAsciiSpace(b)
    return b == 32 or b == 9 or b == 10 or b == 13
end

local function isAsciiDigit(b)
    return b ~= nil and b >= 48 and b <= 57
end

local function isSeparatorByte(b)
    -- ':', '/', '.', ',', or ASCII whitespace
    return b == 58 or b == 47 or b == 46 or b == 44 or isAsciiSpace(b)
end

local function endsWithPrefixLetterOrQuote(s)
    local len = #s
    if len == 0 then
        return false
    end
    local b = string.byte(s, len)
    if (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 39 then
        return true
    end
    if len >= 3 and s:sub(len - 2, len) == "\226\128\153" then
        return true
    end
    return false
end

local function stripTrailingBytes(s, pred)
    local e = #s
    while e >= 1 and pred(string.byte(s, e)) do
        e = e - 1
    end
    if e < 1 then
        return ""
    end
    return s:sub(1, e)
end

function M.clampQuery(rawQuery, maxLen)
    if rawQuery == nil then
        return ""
    end
    local str = tostring(rawQuery)
    if #str > 4096 then
        str = Text.clampUtf8(str, 4096)
    end
    local trimmed = Text.trim(str)
    return Text.clampUtf8(trimmed, maxLen or M.MAX_QUERY_LEN)
end

function M.normalizeSearchText(s)
    local clamped = M.clampQuery(s, M.MAX_QUERY_LEN)
    if clamped == "" then
        return ""
    end
    local norm = string.lower(clamped)
    -- Normalize apostrophes/hyphens/punctuation to single spaces
    norm = norm:gsub("['’`%-_:/.,!?]+", " ")
    norm = norm:gsub("%s+", " ")
    return Text.trim(norm)
end

local ARABIC_ARTICLES = {
    al = true,
    an = true,
    ar = true,
    as = true,
    at = true,
    ad = true,
    az = true,
    ash = true,
    adh = true,
}

local AMBIGUOUS_EN_ARTICLES = {
    an = true,
    as = true,
    at = true,
}

local function normalizeRangeDashes(s)
    -- Replace UTF-8 en-dash (U+2013) and em-dash (U+2014) with ASCII "-" for verse ranges.
    return s:gsub("\226\128\147", "-"):gsub("\226\128\148", "-")
end

local function stripLeadingPrefix(norm)
    local s = norm:gsub("^surah%s+", ""):gsub("^sura%s+", ""):gsub("^chapter%s+", "")
    local head, rest = s:match("^(%a+)%s+(.+)$")
    local noArticle = (head ~= nil and ARABIC_ARTICLES[head]) and rest or s
    local aliasKey = (head == "al") and rest or s
    return s, noArticle, aliasKey, head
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
    if la == 0 then
        return lb
    end
    if lb == 0 then
        return la
    end
    local prev = {}
    for j = 0, lb do
        prev[j] = j
    end
    for i = 1, la do
        local curr = { [0] = i }
        local ca = a:sub(i, i)
        for j = 1, lb do
            local cost = (ca == b:sub(j, j)) and 0 or 1
            local del = prev[j] + 1
            local ins = curr[j - 1] + 1
            local sub = prev[j - 1] + cost
            local m = del < ins and del or ins
            if sub < m then
                m = sub
            end
            curr[j] = m
        end
        prev = curr
    end
    return prev[lb]
end

local function getSurahIndex()
    if SURAH_INDEX ~= nil then
        return SURAH_INDEX
    end
    SURAH_INDEX = {}
    for i = 1, 114 do
        local name = Catalog.SURAH_NAMES[i]
        local norm = M.normalizeSearchText(name)
        local _, noArt = stripLeadingPrefix(norm)
        SURAH_INDEX[i] = {
            number = i,
            name = name,
            ayahCount = Catalog.SURAH_VERSE_COUNTS[i],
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
    if #qPhonetic >= 4 and math.abs(#qPhonetic - #entry.phonetic) <= 2 then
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
    if qNorm == "" then
        return {}
    end
    local qClean, qNoArt, qAliasKey, qHead = stripLeadingPrefix(qNorm)
    local qCompact = qNoArt:gsub(" ", "")
    local qPhonetic = phoneticFold(qNoArt)

    local bestByNum = {}
    local function consider(num, score)
        if score <= 0 then
            return
        end
        local prev = bestByNum[num]
        if prev == nil or score > prev then
            bestByNum[num] = score
        end
    end

    local numExact = tonumber(qClean)
    if numExact ~= nil and numExact >= 1 and numExact <= 114 and math.floor(numExact) == numExact then
        consider(numExact, 120)
    end

    local aliasNum = Catalog.SURAH_ALIASES[qClean] or Catalog.SURAH_ALIASES[qAliasKey]
    if aliasNum == nil and qHead ~= nil and ARABIC_ARTICLES[qHead] and not AMBIGUOUS_EN_ARTICLES[qHead] then
        aliasNum = Catalog.SURAH_ALIASES[qNoArt]
    end
    if aliasNum ~= nil then
        consider(aliasNum, 96)
    else
        local aliasNeedle = (qHead == "al") and qNoArt or qClean
        if qHead ~= nil and ARABIC_ARTICLES[qHead] and not AMBIGUOUS_EN_ARTICLES[qHead] then
            aliasNeedle = qNoArt
        end
        for alias, sNum in pairs(Catalog.SURAH_ALIASES) do
            if #aliasNeedle >= 3 and alias:sub(1, #aliasNeedle) == aliasNeedle then
                consider(sNum, 80)
            end
        end
    end

    local idx = getSurahIndex()
    for i = 1, 114 do
        -- Guard English prepositions ("an ", "as ", "at ") from matching stripped Surah names.
        local candNoArt = (qHead ~= nil and AMBIGUOUS_EN_ARTICLES[qHead]) and qClean or qNoArt
        local candCompact = (qHead ~= nil and AMBIGUOUS_EN_ARTICLES[qHead]) and qClean:gsub(" ", "") or qCompact
        local candPhonetic = (qHead ~= nil and AMBIGUOUS_EN_ARTICLES[qHead])
                and phoneticFold(qClean)
            or qPhonetic
        consider(i, scoreSurahCandidate(idx[i], qClean, candNoArt, candCompact, candPhonetic))
    end

    local results = {}
    for num, score in pairs(bestByNum) do
        table.insert(results, {
            number = num,
            name = Catalog.SURAH_NAMES[num],
            ayahCount = Catalog.SURAH_VERSE_COUNTS[num],
            score = score,
        })
    end

    table.sort(results, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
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
    local maxAyah = Catalog.SURAH_VERSE_COUNTS[surahNum]
    if ayahNum < 1 or ayahNum > maxAyah then
        return {
            kind = "error",
            message = string.format(
                "Surah %s (%d) has %d ayahs (1–%d).",
                Catalog.SURAH_NAMES[surahNum],
                surahNum,
                maxAyah,
                maxAyah
            ),
        }
    end
    if endAyahNum ~= nil then
        if endAyahNum < 1 or endAyahNum > maxAyah then
            return {
                kind = "error",
                message = string.format(
                    "Surah %s (%d) has %d ayahs (1–%d).",
                    Catalog.SURAH_NAMES[surahNum],
                    surahNum,
                    maxAyah,
                    maxAyah
                ),
            }
        end
        if endAyahNum < ayahNum then
            return {
                kind = "error",
                message = string.format("End ayah (%d) must be >= start ayah (%d).", endAyahNum, ayahNum),
            }
        end
        if (endAyahNum - ayahNum + 1) > Catalog.MAX_VERSE_RANGE then
            local exampleEnd = math.min(maxAyah, ayahNum + 4)
            local exampleStart = math.max(1, math.min(ayahNum, exampleEnd - 2))
            return {
                kind = "error",
                message = string.format(
                    "Range is limited to %d ayahs at a time (e.g. %d:%d-%d).",
                    Catalog.MAX_VERSE_RANGE,
                    surahNum,
                    exampleStart,
                    exampleEnd
                ),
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
        surahName = Catalog.SURAH_NAMES[surahNum],
        ayahCount = maxAyah,
        aliasLabel = aliasLabel,
        surahs = surahs,
    }
end

-- Parse trailing "<space><S>:<A>" or "<space><S>:<A>-<B>" without $-anchored + regexes.
local function parseTrailingColonRef(trimmed)
    local colonPos = nil
    for i = #trimmed, 1, -1 do
        if string.byte(trimmed, i) == 58 then
            colonPos = i
            break
        end
    end
    if colonPos == nil or colonPos <= 2 or colonPos >= #trimmed then
        return nil, nil, nil
    end

    local sEnd = colonPos - 1
    local sStart = sEnd
    while sStart >= 1 and isAsciiDigit(string.byte(trimmed, sStart)) do
        sStart = sStart - 1
    end
    sStart = sStart + 1
    if sStart > sEnd or sStart <= 1 or not isAsciiSpace(string.byte(trimmed, sStart - 1)) then
        return nil, nil, nil
    end

    local surahNum = tonumber(trimmed:sub(sStart, sEnd))
    local after = trimmed:sub(colonPos + 1)
    local aStr, eStr, endPos = after:match("^(%d+)%s*%-%s*(%d+)()")
    if aStr ~= nil and endPos == #after + 1 then
        return surahNum, tonumber(aStr), tonumber(eStr)
    end
    local aStr2, endPos2 = after:match("^(%d+)()")
    if aStr2 ~= nil and endPos2 == #after + 1 then
        return surahNum, tonumber(aStr2), nil
    end
    return nil, nil, nil
end

-- Parse "<Surah name or alias> [ayah] <start>[-<end>]" from the trailing digits.
local function parseTrailingSurahAyah(trimmed)
    local len = #trimmed
    if len == 0 or not isAsciiDigit(string.byte(trimmed, len)) then
        return nil, nil, nil
    end

    local n2End = len
    local n2Start = n2End
    while n2Start >= 1 and isAsciiDigit(string.byte(trimmed, n2Start)) do
        n2Start = n2Start - 1
    end
    n2Start = n2Start + 1
    local n2 = tonumber(trimmed:sub(n2Start, n2End))

    local beforeN2 = n2Start - 1
    local pos = beforeN2
    while pos >= 1 and isAsciiSpace(string.byte(trimmed, pos)) do
        pos = pos - 1
    end

    local startAyah, endAyah, beforeDigitsEnd
    if pos >= 2 and string.byte(trimmed, pos) == 45 then
        local dEnd = pos - 1
        while dEnd >= 1 and isAsciiSpace(string.byte(trimmed, dEnd)) do
            dEnd = dEnd - 1
        end
        if dEnd >= 1 and isAsciiDigit(string.byte(trimmed, dEnd)) then
            local n1Start = dEnd
            while n1Start >= 1 and isAsciiDigit(string.byte(trimmed, n1Start)) do
                n1Start = n1Start - 1
            end
            n1Start = n1Start + 1
            startAyah = tonumber(trimmed:sub(n1Start, dEnd))
            endAyah = n2
            beforeDigitsEnd = n1Start - 1
        end
    end
    if startAyah == nil then
        startAyah = n2
        endAyah = nil
        beforeDigitsEnd = beforeN2
    end

    if beforeDigitsEnd < 2 then
        return nil, nil, nil
    end

    local p = trimmed:sub(1, beforeDigitsEnd)
    local pNoSpace = stripTrailingBytes(p, isAsciiSpace)

    -- Check optional trailing "ayah"/"aya"/"ay"/"a" preceded by a separator
    local pLower = string.lower(pNoSpace)
    local suffixLen = 0
    for _, word in ipairs({ "ayah", "aya", "ay", "a" }) do
        if #pLower > #word and pLower:sub(-#word) == word then
            local sepByte = string.byte(pLower, #pLower - #word)
            if isSeparatorByte(sepByte) then
                suffixLen = #word
                break
            end
        end
    end

    local candidate = nil
    if suffixLen > 0 then
        local beforeWord = pNoSpace:sub(1, #pNoSpace - suffixLen)
        local stripped = stripTrailingBytes(beforeWord, isSeparatorByte)
        if #stripped < #beforeWord and endsWithPrefixLetterOrQuote(stripped) then
            candidate = stripped
        end
    end

    if candidate == nil and isSeparatorByte(string.byte(p, #p)) then
        local stripped = stripTrailingBytes(p, isSeparatorByte)
        if endsWithPrefixLetterOrQuote(stripped) then
            candidate = stripped
        end
    end

    if candidate == nil then
        return nil, nil, nil
    end
    return candidate, startAyah, endAyah
end

function M.parseVerseQuery(rawQuery)
    local trimmed = M.clampQuery(rawQuery, M.MAX_QUERY_LEN)
    if trimmed == "" then
        return { kind = "empty" }
    end

    local norm = M.normalizeSearchText(trimmed)
    local stripped = norm:gsub("^surah%s+", ""):gsub("^sura%s+", ""):gsub("^chapter%s+", "")

    -- 1. Famous verse shortcuts (e.g. "ayat al-kursi", "kursi")
    local aliasHit = Catalog.VERSE_ALIASES[norm] or Catalog.VERSE_ALIASES[stripped]
    if aliasHit ~= nil then
        return validateVerseRef(aliasHit.surah, aliasHit.ayah, nil, aliasHit.label)
    end

    -- 2. Numeric reference or range: 73:19, 1:3-5, 73 19, 73.19, 73/19, surah 1 ayah 3-5
    local refText = normalizeRangeDashes(trimmed)
    local cleanNumRef = refText:gsub("^[cC][hH][aA][pP][tT][eE][rR]%s*", "")
    cleanNumRef = cleanNumRef:gsub("^[sS][uU][rR][aA][hH]?%s*", "")
    local sStr, aStr, eStr, endPos =
        cleanNumRef:match("^(%d+)[:/%.,%s]+[aA]?[yY]?[aA]?[hH]?%s*(%d+)%s*%-%s*(%d+)()")
    if sStr ~= nil and endPos == #cleanNumRef + 1 then
        return validateVerseRef(tonumber(sStr), tonumber(aStr), tonumber(eStr))
    end
    local sStr2, aStr2, endPos2 = cleanNumRef:match("^(%d+)[:/%.,%s]+[aA]?[yY]?[aA]?[hH]?%s*(%d+)()")
    if sStr2 ~= nil and endPos2 == #cleanNumRef + 1 then
        return validateVerseRef(tonumber(sStr2), tonumber(aStr2), nil)
    end

    -- 2b. "<Surah name> S:A" or "<Surah name> S:A-B" e.g. "Baqarah 2:255-257"
    local tS, tA, tE = parseTrailingColonRef(refText)
    if tS ~= nil and tA ~= nil then
        return validateVerseRef(tS, tA, tE)
    end

    -- 3. Pure Surah number: 1..114 (or out-of-range number)
    if cleanNumRef ~= "" and cleanNumRef:find("%D") == nil then
        local n = tonumber(cleanNumRef)
        if n < 1 or n > 114 then
            return { kind = "error", message = "Surah number must be between 1 and 114." }
        end
        return {
            kind = "surah",
            query = trimmed,
            surahs = {
                {
                    number = n,
                    name = Catalog.SURAH_NAMES[n],
                    ayahCount = Catalog.SURAH_VERSE_COUNTS[n],
                    score = 120,
                },
            },
        }
    end

    -- 4. "<Surah name or alias> <ayah>" or "<Surah> <start>-<end>" e.g. "fatiha 3-5", "Baqarah 255"
    local prefixPart, tailStart, tailEnd = parseTrailingSurahAyah(refText)
    if prefixPart ~= nil and tailStart ~= nil then
        local surahMatches = M.matchSurahs(prefixPart, 4)
        if #surahMatches > 0 and surahMatches[1].score >= 60 then
            return validateVerseRef(surahMatches[1].number, tailStart, tailEnd, nil, surahMatches)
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

return M
