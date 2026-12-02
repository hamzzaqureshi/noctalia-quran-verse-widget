--!nonstrict

-- Quran.com v4 & QuranEnc response parsers and dependency-injected HTTP fetchers.

local M = {}

local Catalog = nil
local Text = nil
local Query = nil

function M.init(catalogModule, textModule, queryModule)
    Catalog = catalogModule
    Text = textModule
    Query = queryModule
end

local function isHttpSuccess(res)
    return res ~= nil and res.ok == true and (res.status or 0) >= 200 and (res.status or 0) < 300
end

local function safeJsonDecode(jsonDecodeFn, body)
    if jsonDecodeFn == nil or body == nil then
        return nil
    end
    local ok, decoded = pcall(jsonDecodeFn, body)
    if not ok then
        return nil
    end
    return decoded
end

-- API Response Parsers (pure, testable without network)
function M.parseQuranComVerseResponse(decoded, surah, ayah)
    if
        decoded == nil
        or decoded.verse == nil
        or decoded.verse.translations == nil
        or #decoded.verse.translations == 0
    then
        return nil
    end
    local transText = decoded.verse.translations[1].text or ""
    for _, t in ipairs(decoded.verse.translations) do
        if t.resource_id == 203 and t.text then
            transText = t.text
            break
        end
    end
    if Text.trim(transText) == "" then
        return nil
    end
    return Text.buildVerseObject(surah, ayah, transText)
end

function M.parseQuranEncVerseResponse(decoded, surah, ayah)
    if decoded == nil or decoded.result == nil or decoded.result.translation == nil then
        return nil
    end
    if Text.trim(decoded.result.translation) == "" then
        return nil
    end
    return Text.buildVerseObject(surah, ayah, decoded.result.translation)
end

function M.parseSearchResponse(decoded)
    if decoded == nil or decoded.search == nil then
        return nil
    end
    local s = decoded.search
    local items = {}
    if s.results ~= nil then
        for _, r in ipairs(s.results) do
            local surahNum, ayahNum = Text.parseVerseKey(r.verse_key)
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
                local v = Text.buildVerseObject(surahNum, ayahNum, rawText)
                v.verseKey = r.verse_key
                v.hasTranslation = hasTranslation
                v.highlightedText = Text.highlightSearchSnippet(rawText)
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
        local sNum, aNum = Text.parseVerseKey(v.verse_key)
        sNum = sNum or surah
        aNum = aNum or tonumber(v.verse_number) or 1
        local rawText = ""
        if v.translations ~= nil and #v.translations > 0 then
            rawText = v.translations[1].text or ""
        end
        table.insert(items, Text.buildVerseObject(sNum, aNum, rawText))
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

local function fetchAndParse(httpGetFn, jsonDecodeFn, url, parseFn, callback)
    local started = httpGetFn(url, function(res)
        if not isHttpSuccess(res) then
            callback(nil, res and res.status or nil)
            return
        end
        local parsed = parseFn(safeJsonDecode(jsonDecodeFn, res.body))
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

-- Unified network fetchers (dependency-injected for easy testing & Noctalia use)
function M.makeHttpGet(httpFn)
    return function(url, callback)
        return httpFn({
            url = url,
            method = "GET",
            headers = { "Accept: application/json", "User-Agent: " .. Catalog.USER_AGENT },
        }, callback)
    end
end

function M.fetchVerseData(httpGetFn, jsonDecodeFn, surah, ayah, callback)
    local function tryQuranEncFallback()
        local encUrl = string.format("%s/%d/%d", Catalog.QURANENC_API, surah, ayah)
        fetchAndParse(httpGetFn, jsonDecodeFn, encUrl, function(decoded)
            return M.parseQuranEncVerseResponse(decoded, surah, ayah)
        end, callback)
    end

    local primaryUrl = string.format("%s/%d:%d?translations=203", Catalog.QURAN_COM_API, surah, ayah)
    local started = httpGetFn(primaryUrl, function(res)
        if isHttpSuccess(res) then
            local parsed = M.parseQuranComVerseResponse(safeJsonDecode(jsonDecodeFn, res.body), surah, ayah)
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
    local encoder = encodeFn or Text.urlEncode
    local maxLen = (Query and Query.MAX_QUERY_LEN) or 200
    local boundedQuery = Text.clampUtf8(tostring(query or ""), maxLen)
    local q = encoder(boundedQuery)
    local pg = tonumber(page) or 1
    local sz = tonumber(size) or 15
    local url = string.format("%s?q=%s&size=%d&page=%d&translations=203", Catalog.QURAN_SEARCH_API, q, sz, pg)

    fetchAndParse(httpGetFn, jsonDecodeFn, url, M.parseSearchResponse, callback)
end

function M.fetchSurahAyahsApi(httpGetFn, jsonDecodeFn, surah, page, perPage, callback)
    local pg = tonumber(page) or 1
    local pp = tonumber(perPage) or 20
    local url = string.format("%s/%d?translations=203&per_page=%d&page=%d", Catalog.QURAN_CHAPTER_API, surah, pp, pg)

    fetchAndParse(httpGetFn, jsonDecodeFn, url, function(decoded)
        return M.parseChapterResponse(decoded, surah)
    end, callback)
end

function M.fetchVerseRangeData(httpGetFn, jsonDecodeFn, surah, startAyah, endAyah, callback, shouldCancelFn)
    local function isCancelled()
        return shouldCancelFn ~= nil and shouldCancelFn() == true
    end

    local sNum = tonumber(surah) or 1
    local sAyah = tonumber(startAyah) or 1
    local eAyah = tonumber(endAyah) or sAyah
    if eAyah <= sAyah then
        M.fetchVerseData(httpGetFn, jsonDecodeFn, sNum, sAyah, function(v, err)
            if isCancelled() then
                callback(nil, "cancelled")
                return
            end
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
            if isCancelled() then
                callback(nil, "cancelled")
                return
            end
            if curAyah > eAyah then
                local combined = Text.buildVerseRangeObject(sNum, sAyah, eAyah, collected)
                callback({ combined = combined, items = collected }, nil)
                return
            end
            M.fetchVerseData(httpGetFn, jsonDecodeFn, sNum, curAyah, function(v, err)
                if isCancelled() then
                    callback(nil, "cancelled")
                    return
                end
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

    local url = string.format(
        "%s/%d?translations=203&from=%d&to=%d&per_page=50",
        Catalog.QURAN_CHAPTER_API,
        sNum,
        sAyah,
        eAyah
    )
    local started = httpGetFn(url, function(res)
        if isCancelled() then
            callback(nil, "cancelled")
            return
        end
        if isHttpSuccess(res) then
            local parsed = M.parseChapterResponse(safeJsonDecode(jsonDecodeFn, res.body), sNum)
            if parsed ~= nil and parsed.results ~= nil and #parsed.results > 0 then
                local items = {}
                for _, item in ipairs(parsed.results) do
                    if item.number >= sAyah and item.number <= eAyah then
                        table.insert(items, item)
                    end
                end
                if #items == (eAyah - sAyah + 1) then
                    local combined = Text.buildVerseRangeObject(sNum, sAyah, eAyah, items)
                    callback({ combined = combined, items = items }, nil)
                    return
                end
            end
        end
        fallbackSequential()
    end)
    if not started then
        if isCancelled() then
            callback(nil, "cancelled")
        else
            fallbackSequential()
        end
    end
end

return M
