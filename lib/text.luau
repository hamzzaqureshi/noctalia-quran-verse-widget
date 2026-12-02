--!nonstrict

-- Text normalization, HTML/translation cleanup, URL safety validation, and verse formatting.

local M = {}

local Catalog = nil

function M.init(catalogModule)
    Catalog = catalogModule
end

function M.trim(s)
    if s == nil then
        return ""
    end
    local str = tostring(s)
    local b, e = 1, #str
    while b <= e do
        local c = string.byte(str, b)
        if c ~= 32 and c ~= 9 and c ~= 10 and c ~= 13 then
            break
        end
        b = b + 1
    end
    while e >= b do
        local c = string.byte(str, e)
        if c ~= 32 and c ~= 9 and c ~= 10 and c ~= 13 then
            break
        end
        e = e - 1
    end
    if b > e then
        return ""
    end
    return str:sub(b, e)
end

-- Slice UTF-8 text to at most `maxBytes` without splitting a multi-byte codepoint.
function M.clampUtf8(s, maxBytes)
    if s == nil then
        return ""
    end
    local str = tostring(s)
    local limit = tonumber(maxBytes) or 200
    if limit <= 0 or str == "" then
        return ""
    end
    if #str <= limit then
        return str
    end

    local i = 1
    local lastGood = 0
    local len = #str
    while i <= len and i <= limit do
        local b = string.byte(str, i)
        local charLen = 1
        if b >= 240 then
            charLen = 4
        elseif b >= 224 then
            charLen = 3
        elseif b >= 192 then
            charLen = 2
        end
        if (i + charLen - 1) > limit then
            break
        end
        lastGood = i + charLen - 1
        i = i + charLen
    end
    return str:sub(1, lastGood)
end

function M.urlEncode(str)
    if str == nil then
        return ""
    end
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
        if b == 34 or b == 39 then
            s = s:sub(2)
            changed = true
        elseif #s >= 3 and (s:sub(1, 3) == "\226\128\156" or s:sub(1, 3) == "\226\128\157") then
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
        elseif last == 46 and len >= 2 then
            local prev = string.byte(s, len - 1)
            if prev == 34 or prev == 39 then
                s = s:sub(1, len - 2) .. "."
                changed = true
            elseif
                len >= 4
                and (s:sub(len - 3, len - 1) == "\226\128\156" or s:sub(len - 3, len - 1) == "\226\128\157")
            then
                s = s:sub(1, len - 4) .. "."
                changed = true
            end
        end
    end
    return s
end

function M.cleanTranslation(text)
    if text == nil then
        return ""
    end
    local s = tostring(text)
    if s:find("\1", 1, true) ~= nil then
        s = s:gsub("\1", "")
    end
    if s:find("<", 1, true) ~= nil then
        s = s:gsub("<sup[^>]*>.-</sup>", "\1"):gsub("<[^>]+>", "")
    end
    if s:find("[", 1, true) ~= nil then
        s = s:gsub("%[%s*%d+%s*%]", "\1")
    end
    if s:find("\1", 1, true) ~= nil then
        -- Merge consecutive footnote markers separated only by whitespace/commas (e.g. ". [6], [7]").
        while s:find("\1[%s,]*\1") ~= nil do
            s = s:gsub("\1[%s,]*\1", "\1")
        end
        s = s:gsub("([%.%!%?%;%:])%s*\1%s*,", "%1")
        s = s:gsub("%s*\1%s*([,;%!%?%.])", "%1")
        -- Preserve spacing when a footnote sat tightly between a word and "(" (e.g. 4:125).
        s = s:gsub("([%w\128-\255])%s*\1%s*([%w\128-\255%(])", "%1 %2")
        s = s:gsub("\1", "")
    end
    s = s:gsub("^%d+%.%s*", "")
    if s:find("%s%s") ~= nil or s:find("[\t\r\n]") ~= nil then
        s = s:gsub("%s+", " ")
    end
    return M.trim(stripOuterQuotesFast(M.trim(s)))
end

function M.highlightSearchSnippet(text)
    if text == nil then
        return ""
    end
    local s = tostring(text):gsub("<em>(.-)</em>", "**%1**")
    return M.cleanTranslation(s)
end

function M.cleanVerseLines(text)
    if text == nil then
        return ""
    end
    local lines = {}
    for line in tostring(text):gmatch("[^\r\n]+") do
        local c = M.cleanTranslation(line)
        if c ~= "" then
            table.insert(lines, c)
        end
    end
    return table.concat(lines, "\n")
end

-- UTF-8 codepoint-safe truncation that keeps Markdown **bold** markers balanced.
function M.truncateMarkdownPreview(text, maxChars)
    local s = tostring(text or "")
    local limit = maxChars or 210
    if s == "" or limit <= 0 then
        return ""
    end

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
    -- Prefer cutting at a word boundary when near the end without backtracking regexes.
    local lastSpace = nil
    for i = #sliced, 1, -1 do
        local b = string.byte(sliced, i)
        if b == 32 or b == 9 or b == 10 or b == 13 then
            lastSpace = i
            break
        end
    end
    if lastSpace ~= nil and lastSpace > math.floor(#sliced * 0.7) then
        sliced = sliced:sub(1, lastSpace - 1)
    end
    sliced = M.trim(sliced)
    if sliced:sub(-1) == "*" and sliced:sub(-2) ~= "**" then
        sliced = M.trim(sliced:sub(1, -2))
    end

    local _, boldCount = sliced:gsub("%*%*", "")
    if (boldCount % 2) == 1 then
        sliced = sliced .. "**"
    end
    return sliced .. "…"
end

function M.verseKeyString(surah, ayah, endAyah)
    local s = math.floor(tonumber(surah) or 1)
    local a = math.floor(tonumber(ayah) or 1)
    local e = tonumber(endAyah)
    if e ~= nil then
        e = math.floor(e)
        if e > a then
            return string.format("%d:%d-%d", s, a, e)
        end
    end
    return string.format("%d:%d", s, a)
end

-- Accept only trimmed non-empty Quran.com HTTPS URLs with no whitespace or ASCII control bytes.
function M.isSafeQuranUrl(url)
    if type(url) ~= "string" or url == "" then
        return false
    end
    if url ~= "https://quran.com" and url:sub(1, 18) ~= "https://quran.com/" then
        return false
    end
    for i = 1, #url do
        local b = string.byte(url, i)
        if b <= 32 or b == 127 then
            return false
        end
    end
    return true
end

function M.parseVerseKey(key)
    local str = tostring(key or "")
    local s, a = str:match("^(%d+):(%d+)")
    if s ~= nil and (#s + 1 + #a) == #str then
        return tonumber(s), tonumber(a)
    end
    return nil, nil
end

function M.formatVerseRef(v)
    if v == nil then
        return ""
    end
    return M.verseKeyString(v.surahNumber, v.number, v.endNumber)
end

function M.formatVerseCitation(v)
    if v == nil then
        return ""
    end
    local surahName = tostring(v.surah or "")
    if not surahName:match("^Surah%s+") and not surahName:match("^SURAH%s+") then
        surahName = "Surah " .. surahName
    end
    return string.format("%s %s", surahName, M.formatVerseRef(v))
end

function M.buildVerseObject(surah, ayah, text, endAyah)
    local surahNum = math.floor(tonumber(surah) or 1)
    local ayahNum = math.floor(tonumber(ayah) or 1)
    local endNum = tonumber(endAyah)
    if endNum ~= nil then
        endNum = math.floor(endNum)
    end
    local surahName = (Catalog and Catalog.SURAH_NAMES[surahNum]) or ("Surah " .. tostring(surahNum))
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
    local sNum = math.floor(tonumber(surah) or 1)
    local startN = math.floor(tonumber(startAyah) or 1)
    local endN = math.floor(tonumber(endAyah) or startN)
    if endN <= startN and type(versesList) == "table" and #versesList == 1 then
        return M.buildVerseObject(sNum, startN, versesList[1].text or "")
    end

    local byNum = {}
    for _, v in ipairs(versesList or {}) do
        if v ~= nil and v.number ~= nil then
            local vNum = tonumber(v.number)
            if vNum ~= nil then
                byNum[math.floor(vNum)] = M.cleanTranslation(v.text or "")
            end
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

return M
