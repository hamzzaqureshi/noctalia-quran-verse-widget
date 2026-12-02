--!nonstrict

-- History stack, verse cache serialization, offline local search, and shared Noctalia runtime I/O helpers.

local M = {}

local Catalog = nil
local Text = nil

function M.init(catalogModule, textModule)
    Catalog = catalogModule
    Text = textModule
end

-- Shared Runtime Helpers
function M.nowMs(noctaliaApi)
    if noctaliaApi ~= nil and noctaliaApi.nowMs ~= nil then
        local ok, val = pcall(noctaliaApi.nowMs)
        if ok and type(val) == "number" then
            return val
        end
    end
    return os.time() * 1000
end

function M.ensureDataPath(noctaliaApi, cachedPath, filename)
    if cachedPath ~= nil and cachedPath ~= "" then
        return cachedPath
    end
    if noctaliaApi == nil or noctaliaApi.pluginDataDir == nil then
        return nil
    end
    if type(filename) ~= "string" or filename == "" then
        return nil
    end
    local ok, dir = pcall(noctaliaApi.pluginDataDir)
    if not ok or type(dir) ~= "string" or dir == "" then
        return nil
    end
    if dir:sub(-1) == "/" then
        return dir .. filename
    end
    return dir .. "/" .. filename
end

function M.readJsonFile(noctaliaApi, path)
    if noctaliaApi == nil or type(path) ~= "string" or path == "" then
        return nil
    end
    if noctaliaApi.readFile == nil or noctaliaApi.json == nil or noctaliaApi.json.decode == nil then
        return nil
    end
    local okRead, raw = pcall(noctaliaApi.readFile, path)
    if not okRead or type(raw) ~= "string" or raw == "" then
        return nil
    end
    local okDec, decoded = pcall(noctaliaApi.json.decode, raw)
    if not okDec or type(decoded) ~= "table" then
        return nil
    end
    return decoded
end

function M.writeJsonFile(noctaliaApi, path, tbl)
    if noctaliaApi == nil or type(path) ~= "string" or path == "" then
        return false
    end
    if type(tbl) ~= "table" then
        return false
    end
    if noctaliaApi.writeFile == nil or noctaliaApi.json == nil or noctaliaApi.json.encode == nil then
        return false
    end
    if noctaliaApi.pluginDataDir ~= nil and noctaliaApi.mkdirAll ~= nil then
        local okDir, dir = pcall(noctaliaApi.pluginDataDir)
        if okDir and type(dir) == "string" and dir ~= "" then
            pcall(noctaliaApi.mkdirAll, dir)
        end
    end
    local okEnc, encoded = pcall(noctaliaApi.json.encode, tbl)
    if not okEnc or type(encoded) ~= "string" then
        return false
    end
    local okWrite, writeRes = pcall(noctaliaApi.writeFile, path, encoded)
    if not okWrite or writeRes == false then
        return false
    end
    return true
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
    if hist == nil or verseObj == nil then
        return false
    end
    if verseObj.surahNumber == nil or verseObj.number == nil then
        return false
    end

    if hist.index > 0 then
        local cur = hist.items[hist.index]
        if
            cur ~= nil
            and cur.surahNumber == verseObj.surahNumber
            and cur.number == verseObj.number
            and cur.endNumber == verseObj.endNumber
        then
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
    if not M.historyCanBack(hist) then
        return nil
    end
    hist.index = hist.index - 1
    return hist.items[hist.index]
end

function M.historyForward(hist)
    if not M.historyCanForward(hist) then
        return nil
    end
    hist.index = hist.index + 1
    return hist.items[hist.index]
end

local function sanitizePersistedVerse(v, skipClean)
    if type(v) ~= "table" then
        return nil
    end
    local sNum = tonumber(v.surahNumber)
    local aNum = tonumber(v.number)
    if sNum == nil or aNum == nil then
        return nil
    end
    sNum = math.floor(sNum)
    aNum = math.floor(aNum)
    if sNum < 1 or sNum > 114 then
        return nil
    end
    local maxAyah = (Catalog and Catalog.SURAH_VERSE_COUNTS[sNum]) or 1
    if aNum < 1 or aNum > maxAyah then
        return nil
    end
    local eNum = tonumber(v.endNumber)
    if eNum ~= nil then
        eNum = math.floor(eNum)
    end
    local txt = tostring(v.text or "")
    if eNum ~= nil and (eNum <= aNum or eNum > maxAyah) then
        eNum = nil
    elseif eNum ~= nil then
        txt = txt:gsub(" %((%d+)%) ", "\n(%1) ")
    end
    if skipClean then
        local surahName = (Catalog and Catalog.SURAH_NAMES[sNum]) or ("Surah " .. tostring(sNum))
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
        if eNum ~= nil then
            obj.endNumber = eNum
        end
        return obj
    end
    return Text.buildVerseObject(sNum, aNum, txt, eNum)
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
    if idx < 1 then
        idx = 1
    end
    if idx > #cleaned then
        idx = #cleaned
    end
    hist.index = math.floor(idx)
    return true
end

function M.exportRecent(list)
    local out = {}
    if type(list) ~= "table" then
        return out
    end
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
    if type(rawList) ~= "table" then
        return out
    end
    local seen = {}
    local cap = maxItems or 4
    for _, raw in ipairs(rawList) do
        local v = sanitizePersistedVerse(raw, true)
        if v ~= nil then
            local key = Text.verseKeyString(v.surahNumber, v.number, v.endNumber)
            if not seen[key] then
                seen[key] = true
                table.insert(out, v)
                if #out >= cap then
                    break
                end
            end
        end
    end
    return out
end

function M.exportVerseCache(cacheMap, orderList, maxItems)
    local out = {}
    if type(cacheMap) ~= "table" then
        return out
    end
    local cap = maxItems or 250
    local seen = {}
    if type(orderList) == "table" then
        for _, key in ipairs(orderList) do
            local v = sanitizePersistedVerse(cacheMap[key], true)
            if v ~= nil and not seen[key] then
                seen[key] = true
                table.insert(out, v)
                if #out >= cap then
                    return out
                end
            end
        end
    end
    for key, raw in pairs(cacheMap) do
        if not seen[key] then
            local v = sanitizePersistedVerse(raw, true)
            if v ~= nil then
                seen[key] = true
                table.insert(out, v)
                if #out >= cap then
                    break
                end
            end
        end
    end
    return out
end

function M.importVerseCache(rawList, maxItems)
    local cacheMap = {}
    local orderList = {}
    if type(rawList) ~= "table" then
        return cacheMap, orderList
    end
    local cap = maxItems or 250
    for _, raw in ipairs(rawList) do
        local v = sanitizePersistedVerse(raw, true)
        if v ~= nil then
            local key = Text.verseKeyString(v.surahNumber, v.number, v.endNumber)
            if cacheMap[key] == nil then
                cacheMap[key] = v
                table.insert(orderList, key)
                if #orderList >= cap then
                    break
                end
            end
        end
    end
    return cacheMap, orderList
end

function M.searchLocalVerses(verses, rawQuery)
    local q = string.lower(Text.trim(rawQuery))
    if q == "" or type(verses) ~= "table" then
        return {}
    end
    local matches = {}
    local seen = {}
    for _, v in ipairs(verses) do
        if v ~= nil and v.surahNumber ~= nil and v.number ~= nil then
            local key = Text.verseKeyString(v.surahNumber, v.number, v.endNumber)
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

return M
