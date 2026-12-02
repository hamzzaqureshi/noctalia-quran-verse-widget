--!nonstrict

-- Facade for shared Quran data, text utilities, query parsing, persistence helpers, and API client.
-- Only this entry file requires ./lib/* so relative paths resolve identically in Noctalia Luau and Lua 5.5.

local Catalog = require("./lib/catalog.luau")
local Text = require("./lib/text.luau")
local Query = require("./lib/query.luau")
local Storage = require("./lib/storage.luau")
local Api = require("./lib/api.luau")

Text.init(Catalog)
Query.init(Catalog, Text)
Storage.init(Catalog, Text)
Api.init(Catalog, Text, Query)

local M = {}

-- Catalog constants & data
M.QURAN_COM_API = Catalog.QURAN_COM_API
M.QURAN_CHAPTER_API = Catalog.QURAN_CHAPTER_API
M.QURAN_SEARCH_API = Catalog.QURAN_SEARCH_API
M.QURANENC_API = Catalog.QURANENC_API
M.USER_AGENT = Catalog.USER_AGENT
M.TOTAL_QURAN_VERSES = Catalog.TOTAL_QURAN_VERSES
M.MAX_VERSE_RANGE = Catalog.MAX_VERSE_RANGE
M.SURAH_NAMES = Catalog.SURAH_NAMES
M.SURAH_VERSE_COUNTS = Catalog.SURAH_VERSE_COUNTS
M.SURAH_ALIASES = Catalog.SURAH_ALIASES
M.VERSE_ALIASES = Catalog.VERSE_ALIASES
M.QUICK_PICKS = Catalog.QUICK_PICKS
M.verseForDate = Catalog.verseForDate
M.pickRandomVerse = Catalog.pickRandomVerse

-- Text, URL validation & verse formatting helpers
M.trim = Text.trim
M.clampUtf8 = Text.clampUtf8
M.urlEncode = Text.urlEncode
M.cleanTranslation = Text.cleanTranslation
M.highlightSearchSnippet = Text.highlightSearchSnippet
M.cleanVerseLines = Text.cleanVerseLines
M.truncateMarkdownPreview = Text.truncateMarkdownPreview
M.verseKeyString = Text.verseKeyString
M.isSafeQuranUrl = Text.isSafeQuranUrl
M.parseVerseKey = Text.parseVerseKey
M.formatVerseRef = Text.formatVerseRef
M.formatVerseCitation = Text.formatVerseCitation
M.buildVerseObject = Text.buildVerseObject
M.buildVerseRangeObject = Text.buildVerseRangeObject

-- Query normalization, fuzzy matching & reference parsing
M.MAX_QUERY_LEN = Query.MAX_QUERY_LEN
M.clampQuery = Query.clampQuery
M.normalizeSearchText = Query.normalizeSearchText
M.matchSurahs = Query.matchSurahs
M.parseVerseQuery = Query.parseVerseQuery

-- History, persistence, local search & Noctalia runtime I/O helpers
M.nowMs = Storage.nowMs
M.ensureDataPath = Storage.ensureDataPath
M.readJsonFile = Storage.readJsonFile
M.writeJsonFile = Storage.writeJsonFile
M.createHistory = Storage.createHistory
M.historyPush = Storage.historyPush
M.historyCanBack = Storage.historyCanBack
M.historyCanForward = Storage.historyCanForward
M.historyBack = Storage.historyBack
M.historyForward = Storage.historyForward
M.exportHistory = Storage.exportHistory
M.importHistory = Storage.importHistory
M.exportRecent = Storage.exportRecent
M.importRecent = Storage.importRecent
M.exportVerseCache = Storage.exportVerseCache
M.importVerseCache = Storage.importVerseCache
M.searchLocalVerses = Storage.searchLocalVerses

-- API parsers & network fetchers
M.parseQuranComVerseResponse = Api.parseQuranComVerseResponse
M.parseQuranEncVerseResponse = Api.parseQuranEncVerseResponse
M.parseSearchResponse = Api.parseSearchResponse
M.parseChapterResponse = Api.parseChapterResponse
M.makeHttpGet = Api.makeHttpGet
M.fetchVerseData = Api.fetchVerseData
M.searchVersesApi = Api.searchVersesApi
M.fetchSurahAyahsApi = Api.fetchSurahAyahsApi
M.fetchVerseRangeData = Api.fetchVerseRangeData

return M
