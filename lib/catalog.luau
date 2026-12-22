--!nonstrict

-- Static Quran catalog data, API constants, and deterministic verse-of-the-day / random selectors.

local M = {}

M.QURAN_COM_API = "https://api.quran.com/api/v4/verses/by_key"
M.QURAN_CHAPTER_API = "https://api.quran.com/api/v4/verses/by_chapter"
M.QURAN_SEARCH_API = "https://api.quran.com/api/v4/search"
M.QURANENC_API = "https://quranenc.com/api/v1/translation/aya/english_hilali_khan"
M.USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) Noctalia-Quran-Verse-Widget/1.0"
M.TOTAL_QURAN_VERSES = 6236
M.DAILY_VERSE_STRIDE = 2417
M.MAX_VERSE_RANGE = 20

-- 114 Surah transliterations
M.SURAH_NAMES = {
    "Al-Fatihah",
    "Al-Baqarah",
    "Ali 'Imran",
    "An-Nisa",
    "Al-Ma'idah",
    "Al-An'am",
    "Al-A'raf",
    "Al-Anfal",
    "At-Tawbah",
    "Yunus",
    "Hud",
    "Yusuf",
    "Ar-Ra'd",
    "Ibrahim",
    "Al-Hijr",
    "An-Nahl",
    "Al-Isra",
    "Al-Kahf",
    "Maryam",
    "Taha",
    "Al-Anbiya",
    "Al-Hajj",
    "Al-Mu'minun",
    "An-Nur",
    "Al-Furqan",
    "Ash-Shu'ara",
    "An-Naml",
    "Al-Qasas",
    "Al-'Ankabut",
    "Ar-Rum",
    "Luqman",
    "As-Sajdah",
    "Al-Ahzab",
    "Saba",
    "Fatir",
    "Ya-Sin",
    "As-Saffat",
    "Sad",
    "Az-Zumar",
    "Ghafir",
    "Fussilat",
    "Ash-Shura",
    "Az-Zukhruf",
    "Ad-Dukhan",
    "Al-Jathiyah",
    "Al-Ahqaf",
    "Muhammad",
    "Al-Fath",
    "Al-Hujurat",
    "Qaf",
    "Adh-Dhariyat",
    "At-Tur",
    "An-Najm",
    "Al-Qamar",
    "Ar-Rahman",
    "Al-Waqi'ah",
    "Al-Hadid",
    "Al-Mujadila",
    "Al-Hashr",
    "Al-Mumtahanah",
    "As-Saff",
    "Al-Jumu'ah",
    "Al-Munafiqun",
    "At-Taghabun",
    "At-Talaq",
    "At-Tahrim",
    "Al-Mulk",
    "Al-Qalam",
    "Al-Haqqah",
    "Al-Ma'arij",
    "Nuh",
    "Al-Jinn",
    "Al-Muzzammil",
    "Al-Muddaththir",
    "Al-Qiyamah",
    "Al-Insan",
    "Al-Mursalat",
    "An-Naba",
    "An-Nazi'at",
    "'Abasa",
    "At-Takwir",
    "Al-Infitar",
    "Al-Mutaffifin",
    "Al-Inshiqaq",
    "Al-Buruj",
    "At-Tariq",
    "Al-A'la",
    "Al-Ghashiyah",
    "Al-Fajr",
    "Al-Balad",
    "Ash-Shams",
    "Al-Layl",
    "Ad-Duha",
    "Ash-Sharh",
    "At-Tin",
    "Al-'Alaq",
    "Al-Qadr",
    "Al-Bayyinah",
    "Az-Zalzalah",
    "Al-'Adiyat",
    "Al-Qari'ah",
    "At-Takathur",
    "Al-'Asr",
    "Al-Humazah",
    "Al-Fil",
    "Quraysh",
    "Al-Ma'un",
    "Al-Kawthar",
    "Al-Kafirun",
    "An-Nasr",
    "Al-Masad",
    "Al-Ikhlas",
    "Al-Falaq",
    "An-Nas",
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
    ["fatiha"] = 1,
    ["opener"] = 1,
    ["opening"] = 1,
    ["baqara"] = 2,
    ["cow"] = 2,
    ["imran"] = 3,
    ["aal imran"] = 3,
    ["al imran"] = 3,
    ["nisaa"] = 4,
    ["women"] = 4,
    ["maida"] = 5,
    ["table"] = 5,
    ["cattle"] = 6,
    ["heights"] = 7,
    ["spoils"] = 8,
    ["tawba"] = 9,
    ["tauba"] = 9,
    ["repentance"] = 9,
    ["jonah"] = 10,
    ["joseph"] = 12,
    ["thunder"] = 13,
    ["abraham"] = 14,
    ["bee"] = 16,
    ["bani israil"] = 17,
    ["night journey"] = 17,
    ["cave"] = 18,
    ["mary"] = 19,
    ["ta ha"] = 20,
    ["prophets"] = 21,
    ["pilgrimage"] = 22,
    ["muminoon"] = 23,
    ["believers"] = 23,
    ["noor"] = 24,
    ["light"] = 24,
    ["ant"] = 27,
    ["spider"] = 29,
    ["room"] = 30,
    ["romans"] = 30,
    ["sajda"] = 32,
    ["sheba"] = 34,
    ["yasin"] = 36,
    ["yaseen"] = 36,
    ["ya seen"] = 36,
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
    ["jumua"] = 62,
    ["jummah"] = 62,
    ["friday"] = 62,
    ["sovereignty"] = 67,
    ["kingdom"] = 67,
    ["pen"] = 68,
    ["haqqa"] = 69,
    ["noah"] = 71,
    ["muzzamil"] = 73,
    ["muzammil"] = 73,
    ["mudassir"] = 74,
    ["muddathir"] = 74,
    ["qiyama"] = 75,
    ["resurrection"] = 75,
    ["dahr"] = 76,
    ["dawn"] = 89,
    ["city"] = 90,
    ["sun"] = 91,
    ["lail"] = 92,
    ["night"] = 92,
    ["zuha"] = 93,
    ["inshirah"] = 94,
    ["alam nashrah"] = 94,
    ["fig"] = 95,
    ["iqra"] = 96,
    ["power"] = 97,
    ["bayyina"] = 98,
    ["zalzala"] = 99,
    ["zilzal"] = 99,
    ["qaria"] = 101,
    ["time"] = 103,
    ["humaza"] = 104,
    ["feel"] = 105,
    ["elephant"] = 105,
    ["quraish"] = 106,
    ["kausar"] = 108,
    ["kafiroon"] = 109,
    ["lahab"] = 111,
    ["tawhid"] = 112,
    ["sincerity"] = 112,
    ["naas"] = 114,
    ["mankind"] = 114,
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

-- Map a "YYYY-DDD" date key deterministically to a varied (surah, ayah) pair across all 6,236 verses.
-- Because 2417 is coprime to 6236 (4 * 1559) and > 286, all 6,236 verses cycle without repeats or same-Surah streaks.
function M.verseForDate(key)
    local s = tostring(key or "")
    local yearStr, ydayStr = s:match("^(%d+)%-(%d+)")
    local year = 2026
    local yday = 1
    if yearStr ~= nil and (#yearStr + 1 + #ydayStr) == #s then
        year = tonumber(yearStr) or 2026
        yday = tonumber(ydayStr) or 1
    end
    local leaps = math.floor((year - 1) / 4) - math.floor((year - 1) / 100) + math.floor((year - 1) / 400)
    local dayNum = (year - 1) * 365 + leaps + yday
    local linear = (dayNum - 1) % M.TOTAL_QURAN_VERSES
    local remaining = ((linear * M.DAILY_VERSE_STRIDE) % M.TOTAL_QURAN_VERSES) + 1

    for surah = 1, 114 do
        local count = M.SURAH_VERSE_COUNTS[surah]
        if remaining <= count then
            return surah, remaining
        end
        remaining = remaining - count
    end
    return 1, 1
end

-- Pick a random (surah, ayah) pair, avoiding an immediate repeat when possible.
function M.pickRandomVerse(curSurah, curAyah)
    local surah = math.random(1, 114)
    local maxAyah = M.SURAH_VERSE_COUNTS[surah] or 1
    local ayah = math.random(1, maxAyah)
    if curSurah ~= nil and curAyah ~= nil and surah == curSurah and ayah == curAyah and maxAyah > 1 then
        ayah = (ayah % maxAyah) + 1
    end
    return surah, ayah
end

return M
