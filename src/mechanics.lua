-- src/mechanics.lua
-- «Коморэби: Сад Тысячи Лепестков»
-- 1) Чистый Lua-движок SQLite: сохранения пишутся в НАСТОЯЩИЙ файл формата
--    SQLite 3 (страницы 4096, b-tree, varint, записи) — открывается sqlite3.
-- 2) Экономика: цены, лавки, ящик отгрузки, улучшения, чертежи, рецепты.
-- 3) 100 игровых механик с трекером прогресса.
-- 4) 50 достижений с постоянными бонусами.
-- 5) Сюжетная цепочка из 15 этапов, ежедневные заказы, время/сезоны/погода,
--    энергия, ферма, рыбалка (20 рыб), шахта, животные, онсэн, храм.
-- 6) Сохранение/загрузка (F5 и автосон) через SQLite в папке identity.

local okW, W = pcall(require, "world")
if not okW then W = require("src.world") end

local M = {}
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local random = math.random

M.SAVE_FILE = "komorebi.sqlite"
M.VERSION = 1

-- ============================================================
-- ЧАСТЬ 1. SQLite НА ЧИСТОМ LUA (запись и чтение формата SQLite 3)
-- ============================================================

local SQLite = {}
M.SQLite = SQLite
local PAGE = 4096

local function u16(n) return string.char(floor(n / 256) % 256, n % 256) end
local function u32(n)
    return string.char(floor(n / 16777216) % 256, floor(n / 65536) % 256, floor(n / 256) % 256, n % 256)
end

local function vint(n)
    n = floor(n)
    if n < 0 then n = 0 end
    local groups = {}
    repeat
        groups[#groups + 1] = n % 128
        n = floor(n / 128)
    until n == 0
    local out = {}
    for i = #groups, 1, -1 do
        local b = groups[i]
        if i > 1 then b = b + 128 end
        out[#out + 1] = string.char(b)
    end
    return table.concat(out)
end

local function rdvint(s, p)
    local v = 0
    for i = 1, 8 do
        local b = s:byte(p)
        p = p + 1
        v = v * 128 + (b % 128)
        if b < 128 then return v, p end
    end
    local b = s:byte(p)
    return v * 256 + b, p + 1
end

local function intBytes(v, n)
    v = floor(v)
    if v < 0 then v = v + 2 ^ (8 * n) end
    local out = {}
    for i = n, 1, -1 do
        out[i] = string.char(v % 256)
        v = floor(v / 256)
    end
    return table.concat(out)
end

local function serialFor(v)
    if v == nil then return 0, "" end
    if type(v) == "string" then return 13 + 2 * #v, v end
    if type(v) == "boolean" then v = v and 1 or 0 end
    v = floor(v)
    if v == 0 then return 8, "" end
    if v == 1 then return 9, "" end
    if v >= -128 and v <= 127 then return 1, intBytes(v, 1) end
    if v >= -32768 and v <= 32767 then return 2, intBytes(v, 2) end
    if v >= -8388608 and v <= 8388607 then return 3, intBytes(v, 3) end
    if v >= -2147483648 and v <= 2147483647 then return 4, intBytes(v, 4) end
    return 6, intBytes(v, 6)
end

local function makeRecord(vals)
    local serials, bodies = {}, {}
    for i = 1, #vals do
        local s, b = serialFor(vals[i])
        serials[i] = vint(s)
        bodies[i] = b
    end
    local hdr = table.concat(serials)
    local hlen = vint(#hdr + #vint(#hdr + 1))
    -- длина заголовка включает саму себя; уточняем до стабилизации
    local total = #hdr + 1
    while #vint(total) + #hdr ~= total do
        total = #hdr + #vint(total)
    end
    return vint(total) .. hdr .. table.concat(bodies)
end

local function readIntBE(s)
    local n = #s
    local v = 0
    for i = 1, n do v = v * 256 + s:byte(i) end
    if n > 0 and s:byte(1) >= 128 then v = v - 2 ^ (8 * n) end
    return v
end

local function decodeRecord(rec)
    local hlen, p = rdvint(rec, 1)
    local serials = {}
    while p <= hlen do
        local s
        s, p = rdvint(rec, p)
        serials[#serials + 1] = s
    end
    local vals = {}
    local dp = hlen + 1
    for i = 1, #serials do
        local s = serials[i]
        if s == 0 then vals[i] = nil
        elseif s == 8 then vals[i] = 0
        elseif s == 9 then vals[i] = 1
        elseif s >= 1 and s <= 6 then
            local n = ({ 1, 2, 3, 4, 6, 8 })[s]
            vals[i] = readIntBE(rec:sub(dp, dp + n - 1))
            dp = dp + n
        elseif s == 7 then
            vals[i] = 0
            dp = dp + 8
        elseif s >= 13 and s % 2 == 1 then
            local n = (s - 13) / 2
            vals[i] = rec:sub(dp, dp + n - 1)
            dp = dp + n
        elseif s >= 12 then
            local n = (s - 12) / 2
            vals[i] = rec:sub(dp, dp + n - 1)
            dp = dp + n
        end
    end
    return vals
end

local function leafPage(cells, base)
    base = base or 0
    local n = #cells
    local offset = PAGE
    local ptrs = {}
    for i = 1, n do
        offset = offset - #cells[i]
        ptrs[i] = offset
    end
    local cs = (offset == PAGE) and 0 or offset
    local out = { string.rep("\0", base), string.char(13, 0, 0), u16(n), u16(cs), string.char(0) }
    for i = 1, n do out[#out + 1] = u16(ptrs[i]) end
    local used = base + 8 + 2 * n
    out[#out + 1] = string.rep("\0", offset - used)
    for i = 1, n do out[#out + 1] = cells[i] end
    return table.concat(out)
end

local function interiorPage(cells, rightChild, n)
    local offset = PAGE
    local ptrs = {}
    for i = 1, n do
        offset = offset - #cells[i]
        ptrs[i] = offset
    end
    local cs = (offset == PAGE) and 0 or offset
    local out = { string.char(5, 0, 0), u16(n), u16(cs), string.char(0), u32(rightChild) }
    for i = 1, n do out[#out + 1] = u16(ptrs[i]) end
    local used = 12 + 2 * n
    out[#out + 1] = string.rep("\0", offset - used)
    for i = 1, n do out[#out + 1] = cells[i] end
    return table.concat(out)
end

-- rows: массив {rowid, values}; возвращает дерево узлов
local function buildTree(rows)
    local leaves = {}
    local cur, curSize, lastKey = {}, 8, 0
    local function flush()
        if #cur > 0 then
            leaves[#leaves + 1] = { leaf = true, cells = cur, maxKey = lastKey }
            cur, curSize = {}, 8
        end
    end
    for _, r in ipairs(rows) do
        local rec = makeRecord(r[2])
        local cell = vint(#rec) .. vint(r[1]) .. rec
        if curSize + #cell + 2 > PAGE and #cur > 0 then flush() end
        cur[#cur + 1] = cell
        curSize = curSize + #cell + 2
        lastKey = r[1]
    end
    flush()
    if #leaves == 0 then
        leaves[1] = { leaf = true, cells = {}, maxKey = 0 }
    end
    local level = leaves
    while #level > 1 do
        local parents = {}
        local cells, size, group = {}, 12, {}
        local function flushParent()
            if #group > 0 then
                local right = group[#group]
                parents[#parents + 1] = {
                    leaf = false, cells = cells, right = right,
                    n = #cells, maxKey = right.maxKey
                }
                cells, size, group = {}, 12, {}
            end
        end
        for _, child in ipairs(level) do
            local cellSize = 4 + #vint(child.maxKey) + 2
            if size + cellSize > PAGE and #group > 0 then
                -- последний ребёнок группы станет rightmost у родителя
                group[#group + 1] = child
                flushParent()
            else
                if #group > 0 then
                    cells[#cells + 1] = u32(0) .. vint(child.maxKey) -- placeholder, page позже
                    cells[#cells].child = child
                end
                group[#group + 1] = child
                size = size + cellSize
            end
        end
        if #group > 1 then
            -- переносим последнего в rightmost без ячейки
            flushParent()
        elseif #group == 1 then
            -- одиночный узел: поднимаем на уровень выше без обёртки
            parents[#parents + 1] = group[1]
        end
        level = parents
    end
    return level[1]
end

local function assignPages(node, counter)
    if node.leaf then
        node.page = counter.n
        counter.n = counter.n + 1
        return
    end
    for _, c in ipairs(node.cells) do assignPages(c.child, counter) end
    assignPages(node.right, counter)
    node.page = counter.n
    counter.n = counter.n + 1
end

local function materialize(node, pages)
    if node.leaf then
        pages[node.page] = leafPage(node.cells, 0)
        return
    end
    local cells = {}
    for i, c in ipairs(node.cells) do
        materialize(c.child, pages)
        cells[i] = u32(c.child.page) .. vint(c.child.maxKey)
    end
    materialize(node.right, pages)
    pages[node.page] = interiorPage(cells, node.right.page, #cells)
end

-- tables: { {name="kv", sql="CREATE TABLE kv(k TEXT, v TEXT)", rows={{"a","b"},...}} }
function SQLite.write(path, tables)
    local pages = {}
    local counter = { n = 2 }
    local roots = {}
    for _, t in ipairs(tables) do
        local rows = {}
        for i, vals in ipairs(t.rows) do rows[i] = { i, vals } end
        local root = buildTree(rows)
        assignPages(root, counter)
        materialize(root, pages)
        roots[t.name] = root.page
    end
    local schemaCells = {}
    for i, t in ipairs(tables) do
        local rec = makeRecord({ "table", t.name, t.name, roots[t.name], t.sql })
        schemaCells[i] = vint(#rec) .. vint(i) .. rec
    end
    local totalPages = counter.n - 1
    local header = table.concat({
        "SQLite format 3\0", u16(PAGE), string.char(1, 1, 0, 64, 32, 32),
        u32(1), u32(totalPages), u32(0), u32(0), u32(1), u32(4),
        u32(0), u32(0), u32(1), u32(0), u32(0), u32(0),
        string.rep("\0", 20), u32(1), u32(3045000)
    })
    pages[1] = header .. leafPage(schemaCells, 100):sub(101)
    local buf = {}
    for i = 1, totalPages do buf[i] = pages[i] or string.rep("\0", PAGE) end
    return love.filesystem.write(path, table.concat(buf))
end

function SQLite.read(path)
    local data = love.filesystem.read(path)
    if not data or #data < 100 then return nil end
    if data:sub(1, 15) ~= "SQLite format 3" then return nil end
    local ps = data:byte(17) * 256 + data:byte(18)
    if ps == 1 then ps = 65536 end
    local usable = ps - data:byte(21)
    local maxLocal = usable - 35
    local minLocal = floor((usable - 12) * 32 / 255) - 23
    local function page(n) return data:sub((n - 1) * ps + 1, n * ps) end
    local function payloadOf(pg, cp, plen)
        if plen <= maxLocal then
            return pg:sub(cp, cp + plen - 1)
        end
        local localN = minLocal + (plen - minLocal) % (usable - 4)
        if localN > maxLocal then localN = minLocal end
        local parts = { pg:sub(cp, cp + localN - 1) }
        local got = localN
        local nextPg = tonumber(u32(0)) -- читаем ниже
        local np = pg:byte(cp + localN) * 16777216 + pg:byte(cp + localN + 1) * 65536
            + pg:byte(cp + localN + 2) * 256 + pg:byte(cp + localN + 3)
        while np ~= 0 and got < plen do
            local op = page(np)
            local take = min(plen - got, usable - 4)
            parts[#parts + 1] = op:sub(5, 4 + take)
            got = got + take
            np = op:byte(1) * 16777216 + op:byte(2) * 65536 + op:byte(3) * 256 + op:byte(4)
        end
        return table.concat(parts)
    end
    local function walk(pn, out)
        local pg = page(pn)
        local base = (pn == 1) and 100 or 0
        local typ = pg:byte(base + 1)
        local n = pg:byte(base + 3) * 256 + pg:byte(base + 4)
        if typ == 13 then
            for i = 1, n do
                local ptr = base + 8 + (i - 1) * 2
                local cp = pg:byte(ptr + 1) * 256 + pg:byte(ptr + 2)
                local plen, p2 = rdvint(pg, cp + 1)
                local rowid, p3 = rdvint(pg, p2)
                local rec = payloadOf(pg, p3, plen)
                out[#out + 1] = { rowid = rowid, vals = decodeRecord(rec) }
            end
        elseif typ == 5 then
            local right = pg:byte(base + 9) * 16777216 + pg:byte(base + 10) * 65536
                + pg:byte(base + 11) * 256 + pg:byte(base + 12)
            for i = 1, n do
                local ptr = base + 12 + (i - 1) * 2
                local cp = pg:byte(ptr + 1) * 256 + pg:byte(ptr + 2)
                local child = pg:byte(cp + 1) * 16777216 + pg:byte(cp + 2) * 65536
                    + pg:byte(cp + 3) * 256 + pg:byte(cp + 4)
                walk(child, out)
            end
            walk(right, out)
        end
    end
    local schema = {}
    walk(1, schema)
    local result = {}
    for _, row in ipairs(schema) do
        if row.vals[1] == "table" then
            local name, root = row.vals[2], row.vals[4]
            local rows = {}
            walk(root, rows)
            local list = {}
            for _, r in ipairs(rows) do list[#list + 1] = r.vals end
            result[name] = list
        end
    end
    return result
end

-- ============================================================
-- ЧАСТЬ 2. JSON ДЛЯ СОСТОЯНИЯ (компактно, UTF-8 без внешних библиотек)
-- ============================================================

local function jsonEncode(v)
    local t = type(v)
    if t == "nil" then return "null" end
    if t == "boolean" then return v and "true" or "false" end
    if t == "number" then return string.format("%.14g", v) end
    if t == "string" then
        local s = v:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t')
        return '"' .. s .. '"'
    end
    local n = #v
    if n > 0 or next(v) == nil then
        local parts = {}
        for i = 1, n do parts[i] = jsonEncode(v[i]) end
        return "[" .. table.concat(parts, ",") .. "]"
    end
    local parts = {}
    for k, val in pairs(v) do
        parts[#parts + 1] = jsonEncode(tostring(k)) .. ":" .. jsonEncode(val)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function jsonDecode(s)
    local pos = 1
    local function skip()
        while pos <= #s and s:sub(pos, pos):match("%s") do pos = pos + 1 end
    end
    local parse
    local function parseString()
        pos = pos + 1
        local out = {}
        while true do
            local c = s:sub(pos, pos)
            if c == '"' then pos = pos + 1 break end
            if c == "\\" then
                local e = s:sub(pos + 1, pos + 1)
                if e == "n" then out[#out + 1] = "\n"
                elseif e == "r" then out[#out + 1] = "\r"
                elseif e == "t" then out[#out + 1] = "\t"
                else out[#out + 1] = e end
                pos = pos + 2
            else
                out[#out + 1] = c
                pos = pos + 1
            end
        end
        return table.concat(out)
    end
    parse = function()
        skip()
        local c = s:sub(pos, pos)
        if c == '"' then return parseString() end
        if c == "{" then
            pos = pos + 1
            local o = {}
            skip()
            if s:sub(pos, pos) == "}" then pos = pos + 1 return o end
            while true do
                skip()
                local k = parseString()
                skip()
                pos = pos + 1
                o[k] = parse()
                skip()
                local d = s:sub(pos, pos)
                pos = pos + 1
                if d == "}" then break end
            end
            return o
        end
        if c == "[" then
            pos = pos + 1
            local a = {}
            skip()
            if s:sub(pos, pos) == "]" then pos = pos + 1 return a end
            while true do
                a[#a + 1] = parse()
                skip()
                local d = s:sub(pos, pos)
                pos = pos + 1
                if d == "]" then break end
            end
            return a
        end
        if s:sub(pos, pos + 3) == "true" then pos = pos + 4 return true end
        if s:sub(pos, pos + 4) == "false" then pos = pos + 5 return false end
        if s:sub(pos, pos + 3) == "null" then pos = pos + 4 return nil end
        local num = s:match("^%-?%d+%.?%d*[eE]?[-+]?%d*", pos)
        pos = pos + #num
        return tonumber(num)
    end
    return parse()
end

M.jsonEncode = jsonEncode
M.jsonDecode = jsonDecode

-- ============================================================
-- ЧАСТЬ 3. ПРЕДМЕТЫ, ЦЕНЫ, ЛАВКИ, РЕЦЕПТЫ, УЛУЧШЕНИЯ
-- ============================================================

M.CROPS = {
    rice =          { name = "Рис",            days = 8,  regrow = 0, seed = 15,  sell = 48,  season = { 1, 2, 3 } },
    daikon =        { name = "Дайкон",         days = 5,  regrow = 0, seed = 10,  sell = 32,  season = { 1, 3, 4 } },
    tea =           { name = "Зелёный чай",    days = 10, regrow = 3, seed = 25,  sell = 40,  season = { 1, 2, 3 } },
    soy =           { name = "Соя",            days = 7,  regrow = 2, seed = 18,  sell = 36,  season = { 2 } },
    sweetpotato =   { name = "Батат",          days = 6,  regrow = 2, seed = 16,  sell = 34,  season = { 3 } },
    pumpkin =       { name = "Тыква",          days = 11, regrow = 0, seed = 30,  sell = 95,  season = { 3 } },
    eggplant =      { name = "Баклажан",       days = 7,  regrow = 2, seed = 20,  sell = 38,  season = { 2 } },
    cucumber =      { name = "Огурец",         days = 6,  regrow = 2, seed = 17,  sell = 33,  season = { 2 } },
    strawberry =    { name = "Клубника",       days = 8,  regrow = 3, seed = 35,  sell = 55,  season = { 1 } },
    melon =         { name = "Дыня",           days = 12, regrow = 0, seed = 45,  sell = 130, season = { 2 } },
    wasabi =        { name = "Васаби",         days = 9,  regrow = 0, seed = 40,  sell = 88,  season = { 1, 4 } },
    lotus =         { name = "Лотос",          days = 9,  regrow = 3, seed = 50,  sell = 92,  season = { 2 } },
    sakura =        { name = "Сакура",         days = 14, regrow = 4, seed = 120, sell = 160, season = { 1 } },
    bamboo =        { name = "Бамбук",         days = 8,  regrow = 3, seed = 22,  sell = 30,  season = { 1, 2, 3, 4 } },
    chrysanthemum = { name = "Хризантема",     days = 9,  regrow = 3, seed = 38,  sell = 70,  season = { 3 } },
    plum =          { name = "Слива умэ",      days = 13, regrow = 4, seed = 100, sell = 140, season = { 1, 4 } }
}
M.CROP_ORDER = {
    "rice", "daikon", "tea", "soy", "sweetpotato", "pumpkin", "eggplant", "cucumber",
    "strawberry", "melon", "wasabi", "lotus", "sakura", "bamboo", "chrysanthemum", "plum"
}

M.FISH = {
    koi =      { name = "Карп кои",      zone = "pond",  price = 120, rare = 3 },
    ayu =      { name = "Аю",            zone = "river", price = 45,  rare = 1 },
    salmon =   { name = "Лосось",        zone = "river", price = 80,  rare = 2 },
    trout =    { name = "Форель",        zone = "river", price = 65,  rare = 2 },
    carp =     { name = "Сазан",         zone = "river", price = 40,  rare = 1 },
    crucian =  { name = "Карась",        zone = "river", price = 28,  rare = 1 },
    catfish =  { name = "Сом",           zone = "river", price = 90,  rare = 2, night = true },
    eel =      { name = "Угорь унаги",   zone = "river", price = 110, rare = 3, night = true },
    pike =     { name = "Щука",          zone = "river", price = 75,  rare = 2 },
    perch =    { name = "Окунь",         zone = "river", price = 35,  rare = 1 },
    mackerel = { name = "Скумбрия",      zone = "sea",   price = 42,  rare = 1 },
    sardine =  { name = "Сардина",       zone = "sea",   price = 22,  rare = 1 },
    tuna =     { name = "Тунец",         zone = "sea",   price = 160, rare = 3 },
    seabream = { name = "Тай",           zone = "sea",   price = 95,  rare = 2 },
    flounder = { name = "Камбала",       zone = "sea",   price = 58,  rare = 2 },
    fugu =     { name = "Фугу",          zone = "sea",   price = 220, rare = 4, night = true },
    squid =    { name = "Кальмар ика",   zone = "sea",   price = 60,  rare = 2, night = true },
    octopus =  { name = "Осьминог тако", zone = "sea",   price = 85,  rare = 2 },
    shrimp =   { name = "Креветка эби",  zone = "sea",   price = 38,  rare = 1 },
    crab =     { name = "Краб кани",     zone = "sea",   price = 105, rare = 3 }
}

M.ITEMS = {}
local function item(id, name, cat, sell, buy, energy, desc)
    M.ITEMS[id] = { id = id, name = name, cat = cat, sell = sell, buy = buy, energy = energy or 0, desc = desc or "" }
end
for _, cid in ipairs(M.CROP_ORDER) do
    local c = M.CROPS[cid]
    item("seed_" .. cid, "Семена: " .. c.name, "seed", floor(c.seed / 2), c.seed, 0, "Посадка на вспаханной грядке.")
    item(cid, c.name, "crop", c.sell, 0, 8, "Урожай с фермы.")
end
for fid, f in pairs(M.FISH) do
    item("fish_" .. fid, f.name, "fish", f.price, 0, 12, "Свежая рыба. Продаётся в «Итибан».")
end
item("stone", "Камень", "ore", 6, 0, 0, "Строительный материал.")
item("coal", "Уголь", "ore", 14, 0, 0, "Топливо для кузницы.")
item("copper", "Медь", "ore", 24, 0, 0, "Металл для улучшений.")
item("iron", "Железо", "ore", 45, 0, 0, "Прочный металл.")
item("gold", "Золото", "ore", 120, 0, 0, "Драгоценная руда.")
item("jade", "Нефрит", "ore", 160, 0, 0, "Камень мудрости.")
item("crystal", "Кристалл", "ore", 260, 0, 0, "Сияет подземным светом.")
item("wood", "Древесина", "mat", 10, 24, 0, "Для стройки и чертежей.")
item("bamboo", "Бамбук", "mat", 12, 26, 0, "Гибкий и прочный.")
item("shiitake", "Гриб шиитаке", "food", 34, 0, 14, "Редкий гриб рощи.")
item("herb", "Дикая трава", "food", 12, 0, 6, "Для рецептов и чая.")
item("lotus", "Цветок лотоса", "gift", 60, 0, 0, "Редкий подарок.")
item("egg", "Яйцо", "food", 26, 0, 10, "Свежее яйцо из курятника.")
item("milk", "Молоко вагю", "food", 48, 0, 16, "Молоко коровы вагю.")
item("fertilizer", "Удобрение", "mat", 8, 20, 0, "Ускоряет рост на 50%.")
item("fan", "Веер сэнсу", "gift", 55, 120, 0, "Изящный подарок.")
item("matcha", "Чай матча", "gift", 70, 150, 18, "Любимый напиток многих.")
item("flower_rare", "Редкий цветок", "gift", 140, 0, 0, "Цветёт раз в сезон.")
item("onigiri", "Онигири", "dish", 40, 70, 30, "Рисовый треугольник.")
item("miso", "Мисо-суп", "dish", 45, 80, 34, "Согревает душу.")
item("sushi", "Суши", "dish", 95, 170, 45, "Искусство «Итибан».")
item("sashimi", "Сашими", "dish", 85, 150, 40, "Тонкие ломтики рыбы.")
item("ramen", "Рамен", "dish", 90, 160, 55, "Наваристый бульон.")
item("tempura", "Темпура", "dish", 75, 130, 42, "Хрустящая корочка.")
item("mochi", "Моти", "dish", 55, 95, 28, "Тягучая сладость.")
item("dango", "Данго", "dish", 50, 90, 26, "Три шарика на шпажке.")
item("bento", "Бэнто", "dish", 110, 190, 60, "Обед в коробке.")
item("tea_cup", "Чашка чая", "dish", 35, 60, 20, "Аромат коморэби.")

M.RECIPES = {
    onigiri = { ing = { rice = 2 }, price = 300 },
    miso = { ing = { soy = 1, herb = 1 }, price = 350 },
    sushi = { ing = { rice = 1, fish_tuna = 1 }, price = 900 },
    sashimi = { ing = { fish_salmon = 1, fish_seabream = 1 }, price = 700 },
    ramen = { ing = { egg = 1, rice = 1, herb = 1 }, price = 800 },
    tempura = { ing = { fish_shrimp = 1, eggplant = 1 }, price = 650 },
    mochi = { ing = { rice = 2, sweetpotato = 1 }, price = 450 },
    dango = { ing = { rice = 1, strawberry = 1, tea = 1 }, price = 420 },
    bento = { ing = { rice = 1, fish_ayu = 1, egg = 1 }, price = 1000 },
    tea_cup = { ing = { tea = 2 }, price = 250 }
}

M.UPGRADES = {
    hoe_gold = { name = "Золотая мотыга 3x3", price = 8000, tool = "hoe", desc = "Вспашка области 3x3." },
    can_jade = { name = "Нефритовая лейка", price = 6000, tool = "can", desc = "40 капель и полив 3x1." },
    sickle_gold = { name = "Золотой серп", price = 5000, tool = "sickle", desc = "Сбор 3x3 за раз." },
    axe_gold = { name = "Золотой топор", price = 7000, tool = "axe", desc = "Дерево за 2 удара." },
    pick_gold = { name = "Золотая кирка", price = 9000, tool = "pick", desc = "Руда за 1 удар." },
    rod_gold = { name = "Золотая удочка", price = 6500, tool = "rod", desc = "+25% к редкой рыбе." }
}

M.BLUEPRINTS = {
    house_expand = { name = "Расширение дома", price = 12000, desc = "Уровень дома +1, +15 энергии." },
    lot = { name = "Участок под дом", price = 3000, desc = "Выкуп одного из 15 участков." },
    house_build = { name = "Постройка дома", price = 5000, need = { wood = 30, stone = 20 }, desc = "Дом на своём участке." },
    coop = { name = "Курятник", price = 4000, need = { wood = 20 }, desc = "Западный луг, слот 1." },
    pond = { name = "Пруд кои", price = 3500, need = { stone = 15 }, desc = "Западный луг, слот 2." },
    pasture = { name = "Загон вагю", price = 5000, need = { wood = 25 }, desc = "Западный луг, слот 3." },
    scarecrow = { name = "Пугало", price = 500, need = { wood = 5 }, desc = "Отпугивает ворон." }
}

M.SEASONS = { "Весна", "Лето", "Осень", "Зима" }
M.CONTROLS = "WASD/Стрелки — ходьба • Shift — бег • ЛКМ/Пробел — инструмент • E/Enter — действие • 1-9/Колесо — слот • Tab/I — свиток • M — карта • J — квесты • F5 — сохранить • Esc — меню"

-- ============================================================
-- ЧАСТЬ 4. СОСТОЯНИЕ ИГРОКА
-- ============================================================

function M.newState()
    return {
        money = 500, rep = 0,
        energy = 100, maxBase = 100,
        tools = { hoe = 1, can = 1, sickle = 1, axe = 1, pick = 1, rod = 1 },
        water = 20, waterBase = 20,
        inv = { seed_rice = 5, seed_daikon = 5, seed_tea = 5 },
        chest = {},
        hotbar = { "hoe", "can", "sickle", "axe", "pick", "rod", "seed_rice", "seed_daikon", "seed_tea" },
        sel = 1,
        day = 1, season = 1, year = 1, clock = 6 * 60,
        weather = "sun", luckToday = 0,
        houseLevel = 1,
        bin = {},
        crops = {},
        recipes = { onigiri = true, miso = true },
        lotsOwned = {}, lotsBuilt = {}, lotsSold = {},
        animals = { chickens = 3, cows = 1, fedToday = false, petToday = false },
        daily = {}, dailyDone = 0,
        storyStage = 1,
        stats = {},
        mechs = {},
        achs = {},
        bonuses = {},
        mineLevel = 1
    }
end

M.state = M.newState()
M.hooks = {}

function M.bump(stat, n)
    M.state.stats[stat] = (M.state.stats[stat] or 0) + (n or 1)
end

function M.stat(stat)
    return M.state.stats[stat] or 0
end

function M.markSet(stat, key)
    local s = M.state.stats[stat]
    if type(s) ~= "table" then s = {} M.state.stats[stat] = s end
    s[key] = true
    local n = 0
    for _ in pairs(s) do n = n + 1 end
    M.state.stats[stat .. "_n"] = n
    return n
end

function M.invCount(id) return M.state.inv[id] or 0 end

function M.invAdd(id, n)
    M.state.inv[id] = (M.state.inv[id] or 0) + n
    if M.state.inv[id] <= 0 then M.state.inv[id] = nil end
end

function M.invRemove(id, n)
    if (M.state.inv[id] or 0) < n then return false end
    M.invAdd(id, -n)
    return true
end

-- ============================================================
-- ЧАСТЬ 5. БОНУСЫ ДОСТИЖЕНИЙ
-- ============================================================

function M.recalcBonuses()
    local b = { sell = 0, energy = 0, cost = 0, grow = 0, fish = 0, mine = 0, gift = 0, speed = 0, water = 0, discount = 0 }
    for _, a in ipairs(M.ACHIEVEMENTS) do
        if M.state.achs[a.id] then
            for k, v in pairs(a.bonus) do b[k] = (b[k] or 0) + v end
        end
    end
    M.state.bonuses = b
    return b
end

function M.maxEnergy()
    return M.state.maxBase + (M.state.houseLevel - 1) * 15 + (M.state.bonuses.energy or 0)
end

function M.waterCap()
    return (M.state.tools.can >= 2 and 40 or M.state.waterBase) + (M.state.bonuses.water or 0)
end

function M.spendEnergy(n)
    local cost = max(1, floor(n * (1 - (M.state.bonuses.cost or 0))))
    if M.state.energy < cost then return false end
    M.state.energy = M.state.energy - cost
    M.bump("energySpent", cost)
    return true
end

function M.sellPrice(id)
    local it = M.ITEMS[id]
    if not it then return 0 end
    local fluct = 1 + 0.12 * sin(M.state.day * 1.7 + #id)
    return max(1, floor(it.sell * fluct * (1 + (M.state.bonuses.sell or 0))))
end

function M.buyPrice(id)
    local it = M.ITEMS[id]
    if not it or not it.buy or it.buy <= 0 then return 0 end
    return max(1, floor(it.buy * (1 - (M.state.bonuses.discount or 0))))
end

-- ============================================================
-- ЧАСТЬ 6. 100 МЕХАНИК (порядок зафиксирован, id 1..100)
-- ============================================================

M.MECHANICS = {}
local function mech(id, name, cat, desc, check)
    M.MECHANICS[#M.MECHANICS + 1] = { id = id, name = name, cat = cat, desc = desc, check = check }
end
local function prog(cur, target) return min(1, cur / target) end

-- Фермерство (1–15)
mech("till", "Вспашка земли", "farm", "Мотыгой вскопать грядку на поле.", function(s) return prog(M.stat("tilled"), 1) end)
mech("water", "Полив", "farm", "Полить грядку из лейки.", function(s) return prog(M.stat("watered"), 1) end)
mech("plant", "Посадка семян", "farm", "Посадить первые семена.", function(s) return prog(M.stat("planted"), 1) end)
mech("harvest", "Сбор урожая", "farm", "Собрать созревшую культуру.", function(s) return prog(M.stat("harvested"), 1) end)
mech("plant100", "Сотня семян", "farm", "Посадить 100 семян.", function(s) return prog(M.stat("planted"), 100) end)
mech("harvest500", "Большой урожай", "farm", "Собрать 500 культур.", function(s) return prog(M.stat("harvested"), 500) end)
mech("allcrops", "Все 16 культур", "farm", "Посадить все 16 видов культур.", function(s) return prog(M.stat("cropsPlanted_n"), 16) end)
mech("allharv", "Коллекционер урожая", "farm", "Собрать все 16 видов культур.", function(s) return prog(M.stat("cropsHarvested_n"), 16) end)
mech("fert", "Удобрение", "farm", "Удобрить 10 грядок.", function(s) return prog(M.stat("fertilizerUsed"), 10) end)
mech("goldhoe", "Золотая мотыга 3x3", "farm", "Купить улучшение в кузнице «Тэцу».", function(s) return s.tools.hoe >= 2 and 1 or 0 end)
mech("jadecan", "Нефритовая лейка", "farm", "Купить нефритовую лейку.", function(s) return s.tools.can >= 2 and 1 or 0 end)
mech("fullfield", "Поле 20x20", "farm", "Вспахать 400 грядок.", function(s) return prog(M.stat("tilled"), 400) end)
mech("regrow", "Повторный сбор", "farm", "Собрать повторный урожай 20 раз.", function(s) return prog(M.stat("regrown"), 20) end)
mech("ship", "Ящик отгрузки", "farm", "Продать урожай через ночной ящик.", function(s) return prog(M.stat("binShipped"), 1) end)
mech("shipval", "Отгрузка на 10000 ¥", "farm", "Продать через ящик на 10000 ¥.", function(s) return prog(M.stat("binValue"), 10000) end)
-- Богатство (16–25)
mech("earn1k", "Первая тысяча", "wealth", "Заработать 1000 ¥.", function(s) return prog(M.stat("earned"), 1000) end)
mech("earn10k", "Десять тысяч", "wealth", "Заработать 10000 ¥.", function(s) return prog(M.stat("earned"), 10000) end)
mech("earn100k", "Сто тысяч", "wealth", "Заработать 100000 ¥.", function(s) return prog(M.stat("earned"), 100000) end)
mech("spend5k", "Покупатель", "wealth", "Потратить 5000 ¥ в лавках.", function(s) return prog(M.stat("spent"), 5000) end)
mech("peak50k", "Капитал 50000 ¥", "wealth", "Накопить 50000 ¥ единовременно.", function(s) return prog(M.stat("moneyPeak"), 50000) end)
mech("buyfirst", "Первая покупка", "wealth", "Купить что-нибудь в лавке.", function(s) return prog(M.stat("bought"), 1) end)
mech("sellfish", "Рыбный торговец", "wealth", "Продать 20 рыб.", function(s) return prog(M.stat("fishSold"), 20) end)
mech("sellore", "Рудный торговец", "wealth", "Продать 30 руды.", function(s) return prog(M.stat("oreSold"), 30) end)
mech("selldish", "Шеф-продавец", "wealth", "Продать 10 блюд.", function(s) return prog(M.stat("dishSold"), 10) end)
mech("rep50", "Репутация 50", "wealth", "Набрать 50 очков репутации деревни.", function(s) return prog(s.rep, 50) end)
-- Отношения (26–35)
mech("talk", "Знакомство", "rel", "Поговорить с жителем.", function(s) return prog(M.stat("talks"), 1) end)
mech("gift", "Первый подарок", "rel", "Подарить подарок жителю.", function(s) return prog(M.stat("gifts"), 1) end)
mech("fr5", "Пять друзей", "rel", "5 жителей с 5+ сердечками.", function(s) return prog(M.stat("friends5"), 5) end)
mech("fr20", "Двадцать друзей", "rel", "20 жителей с 5+ сердечками.", function(s) return prog(M.stat("friends5"), 20) end)
mech("fr50", "Полдеревни", "rel", "50 жителей с 5+ сердечками.", function(s) return prog(M.stat("friends5"), 50) end)
mech("fr100", "Вся деревня", "rel", "100 жителей с 5+ сердечками.", function(s) return prog(M.stat("friends5"), 100) end)
mech("heart10", "Близкий друг", "rel", "10 сердечек с любым жителем.", function(s) return prog(M.stat("maxHearts"), 10) end)
mech("marry", "Свадьба", "rel", "Сыграть свадьбу с жителем.", function(s) return prog(M.stat("married"), 1) end)
mech("gift50", "Щедрость", "rel", "Подарить 50 подарков.", function(s) return prog(M.stat("gifts"), 50) end)
mech("pers10", "Личные поручения", "rel", "Выполнить 10 личных квестов NPC.", function(s) return prog(M.stat("questsPersonal"), 10) end)
-- Рыбалка (36–45)
mech("fish1", "Первая рыба", "fish", "Поймать первую рыбу.", function(s) return prog(M.stat("fishCaught"), 1) end)
mech("fish50", "Рыбак", "fish", "Поймать 50 рыб.", function(s) return prog(M.stat("fishCaught"), 50) end)
mech("fish10t", "10 видов рыб", "fish", "Поймать 10 разных видов.", function(s) return prog(M.stat("fishTypes_n"), 10) end)
mech("fish20t", "20 видов рыб", "fish", "Поймать все 20 видов.", function(s) return prog(M.stat("fishTypes_n"), 20) end)
mech("rare5", "Редкий улов", "fish", "Поймать 5 редких рыб (редкость 3+).", function(s) return prog(M.stat("rareFish"), 5) end)
mech("nightfish", "Ночная рыбалка", "fish", "Поймать рыбу ночью.", function(s) return prog(M.stat("nightFish"), 1) end)
mech("seafish", "Морской рыбак", "fish", "Поймать 20 морских рыб.", function(s) return prog(M.stat("seaFish"), 20) end)
mech("riverfish", "Речной рыбак", "fish", "Поймать 20 речных рыб.", function(s) return prog(M.stat("riverFish"), 20) end)
mech("koi", "Карп кои", "fish", "Поймать карпа кои в пруду.", function(s) return prog(M.stat("koiCaught"), 1) end)
mech("lotus10", "Сбор лотосов", "fish", "Собрать 10 цветков лотоса.", function(s) return prog(M.stat("lotusPicked"), 10) end)
-- Шахта (46–55)
mech("mine1", "Первый камень", "mine", "Добыть руду киркой.", function(s) return prog(M.stat("oreMined"), 1) end)
mech("depth5", "Глубина 5", "mine", "Спуститься на 5 уровень шахты.", function(s) return prog(M.stat("mineDepth"), 5) end)
mech("depth10", "Глубина 10", "mine", "Спуститься на 10 уровень.", function(s) return prog(M.stat("mineDepth"), 10) end)
mech("depth20", "Глубина 20", "mine", "Спуститься на 20 уровень.", function(s) return prog(M.stat("mineDepth"), 20) end)
mech("iron25", "Железо 25", "mine", "Добыть 25 железа.", function(s) return prog(M.stat("ironMined"), 25) end)
mech("gold10", "Золото 10", "mine", "Добыть 10 золота.", function(s) return prog(M.stat("goldMined"), 10) end)
mech("jade5", "Нефрит 5", "mine", "Добыть 5 нефрита.", function(s) return prog(M.stat("jadeMined"), 5) end)
mech("cry3", "Кристаллы 3", "mine", "Добыть 3 кристалла.", function(s) return prog(M.stat("crystalMined"), 3) end)
mech("rock100", "Каменотёс", "mine", "Разбить 100 камней.", function(s) return prog(M.stat("rocksBroken"), 100) end)
mech("coal20", "Уголь 20", "mine", "Добыть 20 угля.", function(s) return prog(M.stat("coalMined"), 20) end)
-- Природа (56–65)
mech("chop1", "Первое дерево", "nat", "Срубить дерево топором.", function(s) return prog(M.stat("treesChopped"), 1) end)
mech("tree50", "Лесоруб", "nat", "Срубить 50 деревьев.", function(s) return prog(M.stat("treesChopped"), 50) end)
mech("bam30", "Бамбук 30", "nat", "Срубить 30 бамбука.", function(s) return prog(M.stat("bambooCut"), 30) end)
mech("shii10", "Шиитаке 10", "nat", "Собрать 10 грибов шиитаке.", function(s) return prog(M.stat("shiitakePicked"), 10) end)
mech("herb20", "Травы 20", "nat", "Собрать 20 диких трав.", function(s) return prog(M.stat("herbsPicked"), 20) end)
mech("kitsune", "Друг кицунэ", "nat", "Погладить лисичку кицунэ.", function(s) return prog(M.stat("kitsunePet"), 1) end)
mech("tanuki", "Друг тануки", "nat", "Погладить тануки.", function(s) return prog(M.stat("tanukiPet"), 1) end)
mech("rareflower", "Редкий цветок", "nat", "Найти редкий цветок в роще.", function(s) return prog(M.stat("rareFlower"), 1) end)
mech("seasons", "Четыре сезона", "nat", "Прожить все 4 сезона.", function(s) return prog(M.stat("seasonsSeen_n"), 4) end)
mech("rain5", "Дождливые дни", "nat", "Пережить 5 дождливых дней.", function(s) return prog(M.stat("rainDays"), 5) end)
-- Строительство (66–75)
mech("lot1", "Первый участок", "build", "Выкупить участок у «Кэндзи».", function(s) return prog(M.stat("lotsOwned"), 1) end)
mech("lot5", "Пять участков", "build", "Выкупить 5 участков.", function(s) return prog(M.stat("lotsOwned"), 5) end)
mech("lot15", "Все 15 участков", "build", "Выкупить все 15 участков.", function(s) return prog(M.stat("lotsOwned"), 15) end)
mech("house1", "Первый дом", "build", "Построить дом на участке.", function(s) return prog(M.stat("housesBuilt"), 1) end)
mech("house5", "Пять домов", "build", "Построить 5 домов.", function(s) return prog(M.stat("housesBuilt"), 5) end)
mech("house10", "Десять домов", "build", "Построить 10 домов.", function(s) return prog(M.stat("housesBuilt"), 10) end)
mech("expand", "Расширение дома", "build", "Расширить свой дом.", function(s) return prog(s.houseLevel - 1, 1) end)
mech("coop", "Курятник", "build", "Построить курятник на лугу.", function(s) return prog(M.stat("coopBuilt"), 1) end)
mech("koipond", "Пруд кои", "build", "Построить пруд кои.", function(s) return prog(M.stat("pondBuilt"), 1) end)
mech("pasture", "Загон вагю", "build", "Построить загон вагю.", function(s) return prog(M.stat("pastureBuilt"), 1) end)
-- Кулинария (76–85)
mech("cook1", "Первое блюдо", "cook", "Приготовить блюдо на кухне.", function(s) return prog(M.stat("dishesCooked"), 1) end)
mech("cook5t", "5 видов блюд", "cook", "Приготовить 5 разных блюд.", function(s) return prog(M.stat("dishTypes_n"), 5) end)
mech("cook10t", "10 видов блюд", "cook", "Приготовить все 10 блюд.", function(s) return prog(M.stat("dishTypes_n"), 10) end)
mech("rec10", "Все рецепты", "cook", "Купить все 10 рецептов в «Итибан».", function(s) local n = 0 for _ in pairs(s.recipes) do n = n + 1 end return prog(n, 10) end)
mech("cook50", "Повар", "cook", "Приготовить 50 блюд.", function(s) return prog(M.stat("dishesCooked"), 50) end)
mech("bento", "Бэнто", "cook", "Приготовить бэнто.", function(s) return prog(M.stat("bentoMade"), 1) end)
mech("teacup", "Чайная церемония", "cook", "Приготовить чашку чая.", function(s) return prog(M.stat("teaCupMade"), 1) end)
mech("sushi", "Суши-мастер", "cook", "Приготовить 10 суши.", function(s) return prog(M.stat("sushiMade"), 10) end)
mech("ramen", "Рамен-мастер", "cook", "Приготовить 5 рамена.", function(s) return prog(M.stat("ramenMade"), 5) end)
mech("mochi", "Моти-мастер", "cook", "Приготовить 5 моти.", function(s) return prog(M.stat("mochiMade"), 5) end)
-- Животные (86–90)
mech("feed1", "Кормление", "anim", "Покормить животных.", function(s) return prog(M.stat("animalsFed"), 1) end)
mech("egg10", "Яйца 10", "anim", "Собрать 10 яиц.", function(s) return prog(M.stat("eggsCollected"), 10) end)
mech("milk10", "Молоко 10", "anim", "Собрать 10 молока.", function(s) return prog(M.stat("milkCollected"), 10) end)
mech("petcow", "Ласковая корова", "anim", "Погладить корову вагю.", function(s) return prog(M.stat("cowPet"), 1) end)
mech("chick3", "Птичий двор", "anim", "Иметь 3+ куриц.", function(s) return prog(s.animals.chickens, 3) end)
-- Жизнь (91–100)
mech("sleep7", "Неделя в деревне", "life", "Прожить 7 дней.", function(s) return prog(M.stat("slept"), 7) end)
mech("sleep30", "Месяц в деревне", "life", "Прожить 30 дней.", function(s) return prog(M.stat("slept"), 30) end)
mech("onsen5", "Онсэн", "life", "Искупаться в онсэне 5 раз.", function(s) return prog(M.stat("onsenBaths"), 5) end)
mech("shrine5", "Молитвы", "life", "Помолиться в храме 5 раз.", function(s) return prog(M.stat("shrinePrays"), 5) end)
mech("walk10k", "Путник", "life", "Пройти 10000 шагов.", function(s) return prog(M.stat("steps"), 10000) end)
mech("energy500", "Трудяга", "life", "Потратить 500 энергии.", function(s) return prog(M.stat("energySpent"), 500) end)
mech("daily10", "Заказы доски", "life", "Выполнить 10 ежедневных заказов.", function(s) return prog(M.stat("questsDaily"), 10) end)
mech("story15", "История фермы", "life", "Пройти 15 сюжетных этапов.", function(s) return prog(s.storyStage - 1, 15) end)
mech("mech50", "50 механик", "life", "Открыть 50 механик.", function(s) return prog(M.stat("mechUnlocked"), 50) end)
mech("mech100", "Мастер 100 механик", "life", "Открыть все 100 механик.", function(s) return prog(M.stat("mechUnlocked"), 100) end)

-- ============================================================
-- ЧАСТЬ 7. 50 ДОСТИЖЕНИЙ С БОНУСАМИ
-- ============================================================

M.ACHIEVEMENTS = {}
local function ach(id, name, hint, bonus, check)
    M.ACHIEVEMENTS[#M.ACHIEVEMENTS + 1] = { id = id, name = name, hint = hint, bonus = bonus, check = check }
end
ach("sprout", "Первый росток", "Посадить первое семя.", { energy = 5 }, function(s) return M.stat("planted") >= 1 end)
ach("greenfinger", "Зелёный палец", "Собрать 50 культур.", { grow = 0.05 }, function(s) return M.stat("harvested") >= 50 end)
ach("reaper", "Жнец урожая", "Собрать 500 культур.", { grow = 0.10 }, function(s) return M.stat("harvested") >= 500 end)
ach("fieldmaster", "Хозяин поля", "Вспахать 400 грядок.", { cost = 0.05 }, function(s) return M.stat("tilled") >= 400 end)
ach("seedmaster", "Мастер семян", "Посадить все 16 культур.", { sell = 0.03 }, function(s) return M.stat("cropsPlanted_n") >= 16 end)
ach("firstship", "Первый заказ", "Отгрузить товар в ночной ящик.", { sell = 0.02 }, function(s) return M.stat("binShipped") >= 1 end)
ach("merchant", "Купец Эдо", "Заработать 10000 ¥.", { sell = 0.05 }, function(s) return M.stat("earned") >= 10000 end)
ach("millionaire", "Миллионер Эдо", "Накопить 100000 ¥.", { sell = 0.10 }, function(s) return M.stat("moneyPeak") >= 100000 end)
ach("spender", "Щедрый клиент", "Потратить 20000 ¥ в лавках.", { discount = 0.03 }, function(s) return M.stat("spent") >= 20000 end)
ach("repstar", "Гордость деревни", "Набрать 50 репутации.", { discount = 0.05 }, function(s) return s.rep >= 50 end)
ach("hello", "Первое знакомство", "Поговорить с жителем.", { gift = 1 }, function(s) return M.stat("talks") >= 1 end)
ach("giver", "Даритель", "Подарить 25 подарков.", { gift = 1 }, function(s) return M.stat("gifts") >= 25 end)
ach("friend5", "Друг деревни", "5 жителей с 5+ сердечками.", { energy = 10 }, function(s) return M.stat("friends5") >= 5 end)
ach("friend20", "Душа компании", "20 жителей с 5+ сердечками.", { gift = 2 }, function(s) return M.stat("friends5") >= 20 end)
ach("soulvillage", "Душа деревни", "Подружиться со всеми 100 NPC.", { sell = 0.05, energy = 20 }, function(s) return M.stat("friends5") >= 100 end)
ach("wedding", "Сердце отдано", "Сыграть свадьбу.", { energy = 20 }, function(s) return M.stat("married") >= 1 end)
ach("firstfish", "Первая рыба", "Поймать первую рыбу.", { energy = 5 }, function(s) return M.stat("fishCaught") >= 1 end)
ach("angler", "Рыбак Сакуры", "Поймать 100 рыб.", { fish = 0.10 }, function(s) return M.stat("fishCaught") >= 100 end)
ach("ichthyolog", "Ихтиолог", "Поймать все 20 видов рыб.", { fish = 0.15 }, function(s) return M.stat("fishTypes_n") >= 20 end)
ach("legendrod", "Легенда удочки", "Поймать 5 редких рыб.", { fish = 0.10 }, function(s) return M.stat("rareFish") >= 5 end)
ach("lotuslover", "Ловец лотосов", "Собрать 10 лотосов.", { energy = 5 }, function(s) return M.stat("lotusPicked") >= 10 end)
ach("firstore", "Первый камень", "Добыть первую руду.", { energy = 5 }, function(s) return M.stat("oreMined") >= 1 end)
ach("miner10", "Шахтёр", "Достичь 10 уровня шахты.", { mine = 0.10 }, function(s) return M.stat("mineDepth") >= 10 end)
ach("miner20", "Глубинный странник", "Достичь 20 уровня шахты.", { mine = 0.15 }, function(s) return M.stat("mineDepth") >= 20 end)
ach("ironwill", "Железная воля", "Добыть 25 железа.", { cost = 0.05 }, function(s) return M.stat("ironMined") >= 25 end)
ach("goldrush", "Золотая лихорадка", "Добыть 10 золота.", { sell = 0.03 }, function(s) return M.stat("goldMined") >= 10 end)
ach("jadepath", "Нефритовый путь", "Добыть 5 нефрита.", { water = 10 }, function(s) return M.stat("jadeMined") >= 5 end)
ach("crystalight", "Кристальный свет", "Добыть 3 кристалла.", { mine = 0.05 }, function(s) return M.stat("crystalMined") >= 3 end)
ach("lumber", "Лесоруб", "Срубить 50 деревьев.", { cost = 0.05 }, function(s) return M.stat("treesChopped") >= 50 end)
ach("bamboomaster", "Бамбуковый мастер", "Срубить 30 бамбука.", { speed = 0.05 }, function(s) return M.stat("bambooCut") >= 30 end)
ach("mushroom", "Грибник", "Собрать 10 шиитаке.", { energy = 5 }, function(s) return M.stat("shiitakePicked") >= 10 end)
ach("herbalist", "Травник", "Собрать 20 трав.", { energy = 5 }, function(s) return M.stat("herbsPicked") >= 20 end)
ach("kitsunefriend", "Друг кицунэ", "Погладить кицунэ.", { fish = 0.05 }, function(s) return M.stat("kitsunePet") >= 1 end)
ach("tanukifriend", "Друг тануки", "Погладить тануки.", { mine = 0.05 }, function(s) return M.stat("tanukiPet") >= 1 end)
ach("firstlot", "Первый участок", "Выкупить участок.", { discount = 0.02 }, function(s) return M.stat("lotsOwned") >= 1 end)
ach("developer", "Застройщик", "Выкупить все 15 участков.", { discount = 0.05 }, function(s) return M.stat("lotsOwned") >= 15 end)
ach("architect", "Архитектор", "Построить 10 домов.", { sell = 0.05 }, function(s) return M.stat("housesBuilt") >= 10 end)
ach("houseseller", "Продавец домов", "Продать 5 домов NPC.", { sell = 0.03 }, function(s) return M.stat("housesSold") >= 5 end)
ach("dreamhouse", "Дом мечты", "Расширить дом до 3 уровня.", { energy = 15 }, function(s) return s.houseLevel >= 3 end)
ach("poultry", "Птицевод", "Собрать 10 яиц.", { energy = 5 }, function(s) return M.stat("eggsCollected") >= 10 end)
ach("rancher", "Скотовод", "Собрать 10 молока.", { energy = 5 }, function(s) return M.stat("milkCollected") >= 10 end)
ach("cookfirst", "Повар", "Приготовить первое блюдо.", { energy = 5 }, function(s) return M.stat("dishesCooked") >= 1 end)
ach("chef", "Шеф Коморэби", "Приготовить все 10 блюд.", { sell = 0.03 }, function(s) return M.stat("dishTypes_n") >= 10 end)
ach("recipemaster", "Мастер рецептов", "Купить все 10 рецептов.", { discount = 0.03 }, function(s) local n = 0 for _ in pairs(s.recipes) do n = n + 1 end return n >= 10 end)
ach("sushimaster", "Суши-мастер", "Приготовить 10 суши.", { fish = 0.05 }, function(s) return M.stat("sushiMade") >= 10 end)
ach("earlybird", "Ранняя пташка", "Прожить 30 дней.", { energy = 10 }, function(s) return M.stat("slept") >= 30 end)
ach("onsenmaster", "Онсэн-мастер", "Искупаться 10 раз.", { energy = 10 }, function(s) return M.stat("onsenBaths") >= 10 end)
ach("pious", "Благочестивый", "Помолиться 10 раз.", { grow = 0.05 }, function(s) return M.stat("shrinePrays") >= 10 end)
ach("tradition", "Хранитель традиций", "Пройти 15 сюжетных этапов.", { sell = 0.05 }, function(s) return s.storyStage > 15 end)
ach("master100", "Мастер 100 механик", "Открыть все 100 механик.", { energy = 25, sell = 0.05 }, function(s) return M.stat("mechUnlocked") >= 100 end)

function M.checkMechanics()
    local newly = {}
    for _, m in ipairs(M.MECHANICS) do
        if not M.state.mechs[m.id] and m.check(M.state) >= 1 then
            M.state.mechs[m.id] = true
            M.bump("mechUnlocked")
            newly[#newly + 1] = m
        end
    end
    return newly
end

function M.checkAchievements()
    local newly = {}
    for _, a in ipairs(M.ACHIEVEMENTS) do
        if not M.state.achs[a.id] and a.check(M.state) then
            M.state.achs[a.id] = true
            newly[#newly + 1] = a
        end
    end
    if #newly > 0 then M.recalcBonuses() end
    return newly
end

-- ============================================================
-- ЧАСТЬ 8. СЮЖЕТНАЯ ЦЕПОЧКА (15 ЭТАПОВ) И ЕЖЕДНЕВНЫЕ ЗАКАЗЫ
-- ============================================================

M.STORY = {
    { name = "Вскопать и посадить 15 семян", reward = 300, check = function(s) return M.stat("planted") >= 15 end },
    { name = "Продать первый урожай на 1000 ¥", reward = 500, check = function(s) return M.stat("earned") >= 1000 end },
    { name = "Подружиться с 5 жителями", reward = 600, check = function(s) return M.stat("friends5") >= 5 end },
    { name = "Расширить дом", reward = 1000, check = function(s) return s.houseLevel >= 2 end },
    { name = "Построить и продать первый дом", reward = 2000, check = function(s) return M.stat("housesSold") >= 1 end },
    { name = "Открыть 50 механик", reward = 2500, check = function(s) return M.stat("mechUnlocked") >= 50 end },
    { name = "Поймать 10 видов рыб", reward = 1500, check = function(s) return M.stat("fishTypes_n") >= 10 end },
    { name = "Спуститься на 10 уровень шахты", reward = 1800, check = function(s) return M.stat("mineDepth") >= 10 end },
    { name = "Приготовить 5 разных блюд", reward = 1200, check = function(s) return M.stat("dishTypes_n") >= 5 end },
    { name = "Заработать 25000 ¥", reward = 3000, check = function(s) return M.stat("earned") >= 25000 end },
    { name = "Подарить 30 подарков", reward = 2000, check = function(s) return M.stat("gifts") >= 30 end },
    { name = "Онсэн 10 раз и храм 5 раз", reward = 1500, check = function(s) return M.stat("onsenBaths") >= 10 and M.stat("shrinePrays") >= 5 end },
    { name = "Выкупить все 15 участков", reward = 5000, check = function(s) return M.stat("lotsOwned") >= 15 end },
    { name = "Сыграть свадьбу", reward = 8000, check = function(s) return M.stat("married") >= 1 end },
    { name = "Открыть все 100 механик", reward = 20000, check = function(s) return M.stat("mechUnlocked") >= 100 end }
}

function M.checkStory()
    local s = M.state
    local st = M.STORY[s.storyStage]
    if st and st.check(s) then
        s.storyStage = s.storyStage + 1
        s.money = s.money + st.reward
        s.rep = s.rep + 5
        M.bump("earned", st.reward)
        return st
    end
    return nil
end

function M.rollDaily()
    local s = M.state
    local pool = {}
    for _, cid in ipairs(M.CROP_ORDER) do pool[#pool + 1] = cid end
    for fid in pairs(M.FISH) do pool[#pool + 1] = "fish_" .. fid end
    for _, oid in ipairs({ "stone", "coal", "copper", "iron", "gold", "wood", "shiitake", "egg" }) do pool[#pool + 1] = oid end
    for did in pairs(M.RECIPES) do pool[#pool + 1] = did end
    s.daily = {}
    local seed = s.day * 31 + s.season * 7 + s.year
    local rand = lcgLocal(seed)
    for i = 1, 3 do
        local id = pool[1 + floor(rand() * #pool)]
        local count = 2 + floor(rand() * 4)
        local reward = M.sellPrice(id) * count * 2
        s.daily[i] = { item = id, count = count, reward = reward, rep = 3 + floor(rand() * 4), taken = false, done = false }
    end
end

function lcgLocal(seed)
    local st = seed % 2147483647
    if st <= 0 then st = st + 2147483646 end
    return function()
        st = (st * 16807) % 2147483647
        return (st - 1) / 2147483646
    end
end

function M.acceptDaily(i)
    local q = M.state.daily[i]
    if q and not q.taken then q.taken = true return true end
    return false
end

function M.completeDaily(i)
    local q = M.state.daily[i]
    if not q or not q.taken or q.done then return false end
    if M.invCount(q.item) < q.count then return false end
    M.invRemove(q.item, q.count)
    q.done = true
    M.state.money = M.state.money + q.reward
    M.state.rep = M.state.rep + q.rep
    M.bump("earned", q.reward)
    M.bump("questsDaily")
    return true
end

-- ============================================================
-- ЧАСТЬ 9. ФЕРМА, ИНСТРУМЕНТЫ, РЫБАЛКА, ШАХТА, ЖИВОТНЫЕ
-- ============================================================

local ID = W.ID

function M.cropKey(x, y) return x .. ":" .. y end

function M.till(x, y)
    local m = W.map
    if W.tileAt(m, x, y) ~= ID.field then return false, "Грядки только на поле поместья" end
    if not M.spendEnergy(4) then return false, "Нет энергии" end
    W.setTile(m, x, y, ID.tilled)
    M.bump("tilled")
    return true
end

function M.waterTile(x, y)
    local m = W.map
    local t = W.tileAt(m, x, y)
    if t ~= ID.tilled and t ~= ID.tilled_wet then return false, "Нечего поливать" end
    if M.state.water <= 0 then return false, "Лейка пуста — колодец у дома" end
    if not M.spendEnergy(2) then return false, "Нет энергии" end
    M.state.water = M.state.water - 1
    W.setTile(m, x, y, ID.tilled_wet)
    local c = M.state.crops[M.cropKey(x, y)]
    if c then c.watered = true end
    M.bump("watered")
    return true
end

function M.refillCan()
    M.state.water = M.waterCap()
    return true
end

function M.plant(x, y, seedId)
    local m = W.map
    local t = W.tileAt(m, x, y)
    if t ~= ID.tilled and t ~= ID.tilled_wet then return false, "Сначала вскопайте мотыгой (1)" end
    local cid = seedId:gsub("^seed_", "")
    local def = M.CROPS[cid]
    if not def then return false, "Это не семена" end
    if M.state.crops[M.cropKey(x, y)] then return false, "Грядка занята" end
    local inSeason = false
    for _, sn in ipairs(def.season) do if sn == M.state.season then inSeason = true end end
    if not inSeason then return false, def.name .. " не растёт в сезон «" .. M.SEASONS[M.state.season] .. "»" end
    if not M.invRemove(seedId, 1) then return false, "Нет семян" end
    if not M.spendEnergy(1) then M.invAdd(seedId, 1) return false, "Нет энергии" end
    M.state.crops[M.cropKey(x, y)] = { id = cid, growth = 0, stage = 1, watered = (t == ID.tilled_wet), fert = false }
    M.bump("planted")
    M.markSet("cropsPlanted", cid)
    return true
end

function M.fertilize(x, y)
    local c = M.state.crops[M.cropKey(x, y)]
    if not c or c.fert then return false end
    if not M.invRemove("fertilizer", 1) then return false, "Нет удобрения" end
    c.fert = true
    M.bump("fertilizerUsed")
    return true
end

function M.harvest(x, y)
    local k = M.cropKey(x, y)
    local c = M.state.crops[k]
    if not c or c.stage < 5 then return false, "Ещё не созрело" end
    if not M.spendEnergy(1) then return false, "Нет энергии" end
    local def = M.CROPS[c.id]
    local amount = 1
    if random() < 0.15 + (M.state.bonuses.grow or 0) then amount = 2 end
    M.invAdd(c.id, amount)
    M.bump("harvested", amount)
    M.markSet("cropsHarvested", c.id)
    if def.regrow > 0 then
        c.stage = 3
        c.growth = def.days * 0.5
        c.watered = false
        M.bump("regrown")
    else
        M.state.crops[k] = nil
    end
    return true, amount
end

function M.growCrops(rain)
    local growMult = 1 + (M.state.bonuses.grow or 0)
    for k, c in pairs(M.state.crops) do
        local def = M.CROPS[c.id]
        local wet = c.watered or rain
        local rate = (wet and 1 or 0.35) * growMult * (c.fert and 1.5 or 1)
        c.growth = c.growth + rate
        c.stage = min(5, 1 + floor(c.growth / (def.days / 4)))
        c.watered = rain
        local x, y = k:match("(%d+):(%d+)")
        x, y = tonumber(x), tonumber(y)
        if W.map then
            W.setTile(W.map, x, y, wet and ID.tilled_wet or ID.tilled)
        end
    end
end

function M.ship(id, count)
    count = min(count, M.invCount(id))
    if count <= 0 then return false end
    local it = M.ITEMS[id]
    if not it or it.sell <= 0 then return false end
    M.invRemove(id, count)
    M.state.bin[#M.state.bin + 1] = { id = id, count = count }
    return true, count
end

function M.chop(obj)
    local hits = (M.state.tools.axe >= 2) and 2 or 1
    obj.hp = (obj.hp or (obj.type == "bamboo" and 2 or 3)) - hits
    if not M.spendEnergy(6) then return false, "Нет энергии" end
    if obj.hp > 0 then return true, "hit" end
    local isBamboo = obj.type == "bamboo"
    W.removeObject(W.map, obj)
    if isBamboo then
        M.invAdd("bamboo", 2)
        M.bump("bambooCut")
    else
        M.invAdd("wood", 4)
        M.bump("treesChopped")
        if random() < 0.06 then
            M.invAdd("flower_rare", 1)
            M.bump("rareFlower")
        end
    end
    return true, "fell"
end

function M.mineNode(obj)
    local hits = (M.state.tools.pick >= 2) and 2 or 1
    obj.hp = (obj.hp or 2) - hits
    if not M.spendEnergy(5) then return false, "Нет энергии" end
    if obj.hp > 0 then return true, "hit" end
    local ore = W.OBJ[obj.type].ore
    local map = W.mine or W.map
    W.removeObject(map, obj)
    local luck = 1 + (M.state.bonuses.mine or 0) + M.state.luckToday
    local amount = 1
    if random() < 0.2 * luck then amount = 2 end
    M.invAdd(ore, amount)
    M.bump("oreMined", amount)
    M.bump("rocksBroken")
    if ore == "iron" then M.bump("ironMined", amount) end
    if ore == "gold" then M.bump("goldMined", amount) end
    if ore == "jade" then M.bump("jadeMined", amount) end
    if ore == "crystal" then M.bump("crystalMined", amount) end
    if ore == "coal" then M.bump("coalMined", amount) end
    return true, ore, amount
end

function M.fishZoneAt(x, y)
    local t = W.tileAt(W.map, x, y)
    if t == ID.water_river then return "river" end
    if t == ID.water_sea then return "sea" end
    if t == ID.water_pond then return "pond" end
    return nil
end

function M.rollFish(zone)
    local hour = floor(M.state.clock / 60)
    local night = hour >= 20 or hour < 5
    local luck = 1 + (M.state.bonuses.fish or 0) + (M.state.tools.rod >= 2 and 0.25 or 0) + M.state.luckToday
    local pool, weights = {}, {}
    local total = 0
    for fid, f in pairs(M.FISH) do
        if f.zone == zone then
            local w = (5 - f.rare) * 10
            if f.rare >= 3 then w = w * luck end
            if f.night then w = night and w * 2 or w * 0.2 end
            pool[#pool + 1] = fid
            weights[#weights + 1] = w
            total = total + w
        end
    end
    if #pool == 0 then return nil end
    local r = random() * total
    for i = 1, #pool do
        r = r - weights[i]
        if r <= 0 then
            local fid = pool[i]
            M.invAdd("fish_" .. fid, 1)
            M.bump("fishCaught")
            M.markSet("fishTypes", fid)
            if M.FISH[fid].rare >= 3 then M.bump("rareFish") end
            if night then M.bump("nightFish") end
            if zone == "sea" then M.bump("seaFish") end
            if zone == "river" then M.bump("riverFish") end
            if fid == "koi" then M.bump("koiCaught") end
            return fid
        end
    end
    return pool[#pool]
end

function M.collectPickup(obj)
    local kind = W.OBJ[obj.type].kind
    if kind == "lotus" then
        W.removeObject(W.map, obj)
        M.invAdd("lotus", 1)
        M.bump("lotusPicked")
        return true, "lotus"
    elseif kind == "shiitake" then
        W.removeObject(W.map, obj)
        M.invAdd("shiitake", 1)
        M.bump("shiitakePicked")
        return true, "shiitake"
    elseif kind == "herb" then
        W.removeObject(W.map, obj)
        M.invAdd("herb", 1)
        M.bump("herbsPicked")
        return true, "herb"
    elseif kind == "rock" then
        return M.mineNode(obj)
    end
    return false
end

function M.bath()
    M.state.energy = M.maxEnergy()
    M.bump("onsenBaths")
    return true
end

function M.pray()
    if not M.spendEnergy(2) then return false end
    M.state.luckToday = 0.15
    M.state.rep = M.state.rep + 1
    M.bump("shrinePrays")
    return true
end

function M.feedAnimals()
    if M.state.animals.fedToday then return false, "Животные уже сыты" end
    if not M.invRemove("herb", 1) and not M.invRemove("bamboo", 1) then
        return false, "Нужна трава или бамбук"
    end
    M.state.animals.fedToday = true
    M.bump("animalsFed")
    return true
end

function M.petAnimal(kind)
    M.state.animals.petToday = true
    if kind == "cow" then M.bump("cowPet") end
    if kind == "kitsune" then M.bump("kitsunePet") end
    if kind == "tanuki" then M.bump("tanukiPet") end
    return true
end

function M.cook(dishId)
    if not M.state.recipes[dishId] then return false, "Рецепт не куплен в «Итибан»" end
    local r = M.RECIPES[dishId]
    for ing, n in pairs(r.ing) do
        if M.invCount(ing) < n then return false, "Не хватает: " .. (M.ITEMS[ing] and M.ITEMS[ing].name or ing) end
    end
    if not M.spendEnergy(3) then return false, "Нет энергии" end
    for ing, n in pairs(r.ing) do M.invRemove(ing, n) end
    M.invAdd(dishId, 1)
    M.bump("dishesCooked")
    M.markSet("dishTypes", dishId)
    if dishId == "bento" then M.bump("bentoMade") end
    if dishId == "tea_cup" then M.bump("teaCupMade") end
    if dishId == "sushi" then M.bump("sushiMade") end
    if dishId == "ramen" then M.bump("ramenMade") end
    if dishId == "mochi" then M.bump("mochiMade") end
    return true
end

function M.eat(id)
    local it = M.ITEMS[id]
    if not it or it.energy <= 0 then return false end
    if not M.invRemove(id, 1) then return false end
    M.state.energy = min(M.maxEnergy(), M.state.energy + it.energy)
    return true, it.energy
end

-- ============================================================
-- ЧАСТЬ 10. ТОРГОВЛЯ, УЛУЧШЕНИЯ, СТРОЙКА
-- ============================================================

function M.buy(id, count)
    count = count or 1
    local price = M.buyPrice(id) * count
    if price <= 0 then return false, "Не продаётся" end
    if M.state.money < price then return false, "Не хватает ¥" end
    M.state.money = M.state.money - price
    M.invAdd(id, count)
    M.bump("spent", price)
    M.bump("bought")
    return true, price
end

function M.sell(id, count)
    count = min(count or 1, M.invCount(id))
    if count <= 0 then return false end
    local gain = M.sellPrice(id) * count
    M.invRemove(id, count)
    M.state.money = M.state.money + gain
    M.bump("earned", gain)
    local cat = M.ITEMS[id] and M.ITEMS[id].cat
    if cat == "fish" then M.bump("fishSold", count) end
    if cat == "ore" then M.bump("oreSold", count) end
    if cat == "dish" then M.bump("dishSold", count) end
    M.state.stats.moneyPeak = max(M.state.stats.moneyPeak or 0, M.state.money)
    return true, gain
end

function M.buyUpgrade(uid)
    local u = M.UPGRADES[uid]
    if not u then return false end
    if M.state.tools[u.tool] >= 2 then return false, "Уже улучшено" end
    if M.state.money < u.price then return false, "Не хватает ¥" end
    M.state.money = M.state.money - u.price
    M.state.tools[u.tool] = 2
    M.bump("spent", u.price)
    M.bump("upgradesBought")
    if u.tool == "can" then M.state.water = M.waterCap() end
    return true
end

function M.buyRecipe(rid)
    local r = M.RECIPES[rid]
    if not r then return false end
    if M.state.recipes[rid] then return false, "Рецепт уже известен" end
    if M.state.money < r.price then return false, "Не хватает ¥" end
    M.state.money = M.state.money - r.price
    M.state.recipes[rid] = true
    M.bump("spent", r.price)
    return true
end

function M.expandHouse()
    local price = M.BLUEPRINTS.house_expand.price * M.state.houseLevel
    if M.state.houseLevel >= 3 then return false, "Дом уже максимальный" end
    if M.state.money < price then return false, "Не хватает ¥" end
    M.state.money = M.state.money - price
    M.state.houseLevel = M.state.houseLevel + 1
    M.bump("spent", price)
    return true
end

function M.buyLot(i)
    local lot = W.lots[i]
    if not lot then return false end
    if lot.owned then return false, "Участок уже ваш" end
    local price = M.BLUEPRINTS.lot.price
    if M.state.money < price then return false, "Не хватает ¥" end
    M.state.money = M.state.money - price
    lot.owned = true
    M.state.lotsOwned[i] = true
    M.bump("lotsOwned")
    M.bump("spent", price)
    if lot.sign then lot.sign.data.text = "Участок №" .. i .. " — ваш. Постройте дом у «Кэндзи»." end
    return true
end

function M.buildHouse(i)
    local lot = W.lots[i]
    if not lot or not lot.owned or lot.built then return false end
    local bp = M.BLUEPRINTS.house_build
    if M.state.money < bp.price then return false, "Не хватает ¥" end
    for ing, n in pairs(bp.need) do
        if M.invCount(ing) < n then return false, "Нужно: " .. M.ITEMS[ing].name .. " ×" .. n end
    end
    M.state.money = M.state.money - bp.price
    for ing, n in pairs(bp.need) do M.invRemove(ing, n) end
    local variant = 1 + (i % 6)
    lot.variant = variant
    W.buildLot(i, variant)
    M.state.lotsBuilt[i] = true
    M.bump("housesBuilt")
    M.bump("spent", bp.price)
    return true
end

function M.sellHouse(i)
    local lot = W.lots[i]
    if not lot or not lot.built or lot.sold then return false end
    local gain = floor(15000 * (1 + (M.state.bonuses.sell or 0)) + M.state.rep * 50)
    lot.sold = true
    M.state.lotsSold[i] = true
    M.state.money = M.state.money + gain
    M.bump("housesSold")
    M.bump("earned", gain)
    M.state.rep = M.state.rep + 8
    M.state.stats.moneyPeak = max(M.state.stats.moneyPeak or 0, M.state.money)
    return true, gain
end

function M.buildWest(slotIndex)
    local slot = W.westSlots[slotIndex]
    if not slot or slot.built then return false, "Уже построено" end
    local bp = M.BLUEPRINTS[slot.kind]
    if M.state.money < bp.price then return false, "Не хватает ¥" end
    for ing, n in pairs(bp.need) do
        if M.invCount(ing) < n then return false, "Нужно: " .. M.ITEMS[ing].name .. " ×" .. n end
    end
    M.state.money = M.state.money - bp.price
    for ing, n in pairs(bp.need) do M.invRemove(ing, n) end
    W.buildWest(slotIndex)
    if slot.kind == "coop" then M.bump("coopBuilt") M.state.animals.chickens = M.state.animals.chickens + 2 end
    if slot.kind == "pond" then M.bump("pondBuilt") end
    if slot.kind == "pasture" then M.bump("pastureBuilt") M.state.animals.cows = M.state.animals.cows + 1 end
    M.bump("spent", bp.price)
    return true
end

-- ============================================================
-- ЧАСТЬ 11. ВРЕМЯ, ПОГОДА, СОН И ИТОГИ ДНЯ
-- ============================================================

function M.rollWeather()
    local s = M.state
    local r = random()
    if s.season == 4 then
        s.weather = (r < 0.35) and "snow" or "sun"
    elseif r < 0.22 then
        s.weather = "rain"
        M.bump("rainDays")
    elseif r < 0.28 then
        s.weather = "storm"
        M.bump("rainDays")
    else
        s.weather = "sun"
    end
    M.markSet("seasonsSeen", tostring(s.season))
end

function M.tick(dt)
    local s = M.state
    s.clock = s.clock + dt
    if s.clock >= 26 * 60 then
        return "collapse"
    end
    return nil
end

function M.timeString()
    local s = M.state
    local h = floor(s.clock / 60) % 24
    local m = floor(s.clock % 60)
    return string.format("%02d:%02d", h, m)
end

function M.sleep()
    local s = M.state
    local summary = { sold = {}, earned = 0, grown = 0, day = s.day, season = s.season }
    -- Ночная отгрузка
    for _, b in ipairs(s.bin) do
        local gain = M.sellPrice(b.id) * b.count
        summary.sold[#summary.sold + 1] = { id = b.id, count = b.count, gain = gain }
        summary.earned = summary.earned + gain
        M.bump("binShipped", b.count)
        M.bump("binValue", gain)
        M.bump("earned", gain)
    end
    s.money = s.money + summary.earned
    s.bin = {}
    s.stats.moneyPeak = max(s.stats.moneyPeak or 0, s.money)
    -- Рост культур
    local rain = (s.weather == "rain" or s.weather == "storm")
    for _, c in pairs(s.crops) do
        local before = c.stage
        M.growCrops(rain)
        break
    end
    if next(s.crops) then M.growCrops(rain) end
    for _, c in pairs(s.crops) do
        if c.stage == 5 then summary.grown = summary.grown + 1 end
    end
    -- Животные
    if s.animals.fedToday then
        local eggs = s.animals.chickens
        local milk = s.animals.cows
        M.invAdd("egg", eggs)
        M.invAdd("milk", milk)
        M.bump("eggsCollected", eggs)
        M.bump("milkCollected", milk)
        summary.eggs, summary.milk = eggs, milk
    end
    s.animals.fedToday = false
    s.animals.petToday = false
    -- Новый день
    s.day = s.day + 1
    if s.day > 28 then
        s.day = 1
        s.season = s.season + 1
        if s.season > 4 then s.season = 1 s.year = s.year + 1 end
    end
    s.clock = 6 * 60
    s.energy = M.maxEnergy()
    s.luckToday = 0
    M.bump("slept")
    M.rollWeather()
    M.rollDaily()
    summary.day, summary.season, summary.weather = s.day, s.season, s.weather
    -- Автосохранение
    M.save()
    return summary
end

-- ============================================================
-- ЧАСТЬ 12. СОХРАНЕНИЕ / ЗАГРУЗКА ЧЕРЕЗ SQLite
-- ============================================================

local function chunkString(s, size)
    local parts = {}
    for i = 1, #s, size do parts[#parts + 1] = s:sub(i, i + size - 1) end
    return parts
end

function M.save()
    local payload = {
        state = M.state,
        world = W.serialize(),
        npc = M.hooks.npcSave and M.hooks.npcSave() or {}
    }
    local json = jsonEncode(payload)
    local parts = chunkString(json, 1000)
    local chunkRows = {}
    for i, p in ipairs(parts) do chunkRows[i] = { i, p } end
    local tables = {
        { name = "meta", sql = "CREATE TABLE meta(k TEXT, v TEXT)", rows = {
            { "version", tostring(M.VERSION) },
            { "parts", tostring(#parts) },
            { "saved", os.date("%Y-%m-%d %H:%M:%S") },
            { "day", tostring(M.state.day) },
            { "money", tostring(M.state.money) }
        } },
        { name = "chunks", sql = "CREATE TABLE chunks(i INTEGER, v TEXT)", rows = chunkRows }
    }
    local ok = SQLite.write(M.SAVE_FILE, tables)
    return ok
end

function M.hasSave()
    return love.filesystem.getInfo(M.SAVE_FILE) ~= nil
end

function M.load()
    local db = SQLite.read(M.SAVE_FILE)
    if not db or not db.meta or not db.chunks then return false end
    local parts = {}
    for _, row in ipairs(db.chunks) do parts[tonumber(row[1])] = row[2] end
    local json = table.concat(parts)
    local ok, payload = pcall(jsonDecode, json)
    if not ok or not payload or not payload.state then return false end
    M.state = payload.state
    -- страховка полей после обновлений
    local def = M.newState()
    for k, v in pairs(def) do
        if M.state[k] == nil then M.state[k] = v end
    end
    W.deserialize(payload.world or { seed = 20260 })
    if M.hooks.npcLoad then M.hooks.npcLoad(payload.npc or {}) end
    M.recalcBonuses()
    M.state.water = min(M.state.water, M.waterCap())
    M.state.energy = min(M.state.energy, M.maxEnergy())
    return true
end

function M.deleteSave()
    love.filesystem.remove(M.SAVE_FILE)
end

M.DEFAULT_SETTINGS = { sfx = 0.8, music = 0.6, scale = 2, fullscreen = false, vsync = true, showHints = true }

function M.saveSettings(t)
    local db = SQLite.read(M.SAVE_FILE)
    local metaRows, chunkRows = {}, {}
    if db then
        for _, r in ipairs(db.meta or {}) do
            if r[1] ~= "settings" then metaRows[#metaRows + 1] = { r[1], r[2] } end
        end
        for _, r in ipairs(db.chunks or {}) do chunkRows[#chunkRows + 1] = { tonumber(r[1]), r[2] } end
    end
    metaRows[#metaRows + 1] = { "settings", jsonEncode(t) }
    SQLite.write(M.SAVE_FILE, {
        { name = "meta", sql = "CREATE TABLE meta(k TEXT, v TEXT)", rows = metaRows },
        { name = "chunks", sql = "CREATE TABLE chunks(i INTEGER, v TEXT)", rows = chunkRows }
    })
end

function M.loadSettings()
    local db = SQLite.read(M.SAVE_FILE)
    if db and db.meta then
        for _, r in ipairs(db.meta) do
            if r[1] == "settings" then
                local ok, t = pcall(jsonDecode, r[2])
                if ok and type(t) == "table" then
                    local out = {}
                    for k, v in pairs(M.DEFAULT_SETTINGS) do out[k] = t[k] if out[k] == nil then out[k] = v end end
                    return out
                end
            end
        end
    end
    local out = {}
    for k, v in pairs(M.DEFAULT_SETTINGS) do out[k] = v end
    return out
end

function M.init()
    M.recalcBonuses()
    M.rollDaily()
    M.markSet("seasonsSeen", tostring(M.state.season))
    M.state.stats.moneyPeak = M.state.money
end

return M
