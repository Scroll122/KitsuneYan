-- src/world.lua
-- «Коморэби: Сад Тысячи Лепестков»
-- Мир 256x256 тайлов (32x32 px) с чёткой географией:
--   Центр  (115..140, 115..140) — поместье игрока: дом, ящик отгрузки, колодец, поле 20x20.
--   Восток (145..195, 110..150) — деревня Коморэби: 4 лавки, доска объявлений, 100 домов NPC, 15 участков.
--   Юг     (90..180, 155..210)  — река Сакуры, красные мосты, пляж и море, лотосы, тени рыб.
--   Север  (90..180, 30..95)   — бамбуковая роща, храм Тории, скалы и вход в шахту.
--   Запад  (40..105, 100..155) — луга, курятник, пруд кои, загон вагю, онсэн.
-- Здесь же: коллизии, интеракты, мини-карта, Frustum Culling, интерьер дома,
-- процедурная шахта, живность (кицунэ, тануки, бабочки, кои, курицы, корова, тени рыб).

local okT, T = pcall(require, "textures")
if not okT then T = require("src.textures") end

local World = {}

local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local sin, cos, pi = math.sin, math.cos, math.pi
local lg = love.graphics

World.W, World.H = 256, 256
World.TILE = 32
World.BUCKET = 16

-- Идентификаторы тайлов (порядок = имя текстуры в textures.tiles)
local TNAME = {
    "grass", "grass2", "forest", "dirt", "path_sand", "path_stone", "stone_floor", "gravel",
    "sand", "sand_wet", "tilled", "tilled_wet", "field", "lot", "stone_wall",
    "water_river", "water_sea", "water_pond", "water_onsen", "bridge_h", "bridge_v",
    "tatami", "wood_floor", "wall_wood", "wall_top", "door_mat",
    "mine_floor", "mine_wall", "ladder", "ladder_up"
}
local ID = {}
for i, n in ipairs(TNAME) do ID[n] = i end
World.ID = ID
World.TNAME = TNAME

local SOLID_TILE = {
    [ID.stone_wall] = true, [ID.water_river] = true, [ID.water_sea] = true,
    [ID.water_pond] = true, [ID.water_onsen] = true,
    [ID.wall_wood] = true, [ID.wall_top] = true, [ID.mine_wall] = true
}

local function lcg(seed)
    local s = seed % 2147483647
    if s <= 0 then s = s + 2147483646 end
    return function()
        s = (s * 16807) % 2147483647
        return (s - 1) / 2147483646
    end
end

local function key(x, y) return x + y * 256 end
World.key = key

-- ============================================================
-- БАЗОВАЯ КАРТА: ТАЙЛЫ, КОЛЛИЗИИ, ОБЪЕКТЫ, ИНТЕРАКТЫ
-- ============================================================

local function newMap(w, h, fill)
    local m = {
        w = w, h = h,
        tiles = {}, solidObj = {}, interact = {},
        objs = {}, buckets = {}, animals = {},
        removed = {}, nextId = 1
    }
    for i = 0, w * h - 1 do m.tiles[i] = fill end
    return m
end
World.newMap = newMap

function World.tileAt(m, x, y)
    if x < 0 or y < 0 or x >= m.w or y >= m.h then return ID.stone_wall end
    return m.tiles[x + y * m.w]
end

function World.setTile(m, x, y, id)
    if x < 0 or y < 0 or x >= m.w or y >= m.h then return end
    m.tiles[x + y * m.w] = id
    if m == World.map and World.minimapData then
        local c = T.minimap[TNAME[id]] or { 0, 0, 0, 1 }
        World.minimapData:setPixel(x, y, c[1], c[2], c[3], 1)
        World.minimapDirty = true
    end
end

function World.tileSolid(id) return SOLID_TILE[id] == true end

function World.isSolid(m, x, y)
    if x < 0 or y < 0 or x >= m.w or y >= m.h then return true end
    local k = x + y * m.w
    if SOLID_TILE[m.tiles[k]] then return true end
    if m.solidObj[k] then return true end
    return false
end

-- Описание объектов: размеры в тайлах, твёрдые клетки, интеракт перед объектом.
local OBJ = {
    player_house = { w = 5, h = 4, door = { 2, 4 }, kind = "player_home" },
    house_1 = { w = 3, h = 3, door = { 1, 3 }, kind = "npc_home" },
    house_2 = { w = 3, h = 3, door = { 1, 3 }, kind = "npc_home" },
    house_3 = { w = 3, h = 3, door = { 1, 3 }, kind = "npc_home" },
    house_4 = { w = 3, h = 3, door = { 1, 3 }, kind = "npc_home" },
    house_5 = { w = 3, h = 3, door = { 1, 3 }, kind = "npc_home" },
    house_6 = { w = 3, h = 3, door = { 1, 3 }, kind = "npc_home" },
    shop_haru = { w = 4, h = 3, door = { 2, 3 }, kind = "shop", shop = "haru" },
    shop_tetsu = { w = 4, h = 3, door = { 2, 3 }, kind = "shop", shop = "tetsu" },
    shop_itiban = { w = 4, h = 3, door = { 2, 3 }, kind = "shop", shop = "itiban" },
    shop_kenji = { w = 4, h = 3, door = { 2, 3 }, kind = "shop", shop = "kenji" },
    torii = { w = 3, h = 3, solid = { { 0, 2 }, { 2, 2 } }, kind = "torii", front = { 1, 3 } },
    well = { w = 1, h = 2, kind = "well", front = { 0, 2 } },
    bin = { w = 1, h = 1, kind = "bin", front = { 0, 1 } },
    board = { w = 2, h = 2, kind = "board", front = { 0, 2 } },
    anvil = { w = 1, h = 1 },
    lantern_green = { w = 1, h = 1, nosolid = true },
    lantern_red = { w = 1, h = 1, nosolid = true },
    mine_gate = { w = 3, h = 2, solid = { { 0, 0 }, { 2, 0 }, { 0, 1 }, { 2, 1 } }, kind = "mine", front = { 1, 2 } },
    sign = { w = 1, h = 2, solid = { { 0, 1 } }, kind = "sign", front = { 0, 2 } },
    lot_sign = { w = 1, h = 2, solid = { { 0, 1 } }, kind = "lot", front = { 0, 2 } },
    shrine = { w = 1, h = 2, kind = "shrine", front = { 0, 2 } },
    stone_lantern = { w = 1, h = 2, solid = { { 0, 1 } } },
    jizo = { w = 1, h = 1 },
    coop = { w = 3, h = 2, kind = "coop", front = { 1, 2 } },
    house_frame = { w = 3, h = 3, nosolid = true },
    scarecrow = { w = 1, h = 2, solid = { { 0, 1 } } },
    onsen_rocks = { w = 1, h = 1, nosolid = true },
    tree_sakura = { w = 2, h = 3, solid = { { 0, 2 }, { 1, 2 } }, kind = "tree", front = { 0, 3 } },
    tree_pine = { w = 2, h = 3, solid = { { 0, 2 }, { 1, 2 } }, kind = "tree", front = { 0, 3 } },
    tree_maple = { w = 2, h = 3, solid = { { 0, 2 }, { 1, 2 } }, kind = "tree", front = { 0, 3 } },
    bamboo = { w = 1, h = 2, solid = { { 0, 1 } }, kind = "bamboo", front = { 0, 2 } },
    stump = { w = 1, h = 1 },
    bush = { w = 1, h = 1, nosolid = true },
    flower_1 = { w = 1, h = 1, nosolid = true },
    flower_2 = { w = 1, h = 1, nosolid = true },
    flower_3 = { w = 1, h = 1, nosolid = true },
    grass_tuft = { w = 1, h = 1, nosolid = true },
    rock_small = { w = 1, h = 1, kind = "rock", front = { 0, 1 } },
    shiitake = { w = 1, h = 1, nosolid = true, kind = "shiitake", front = { 0, 1 } },
    herb = { w = 1, h = 1, nosolid = true, kind = "herb", front = { 0, 1 } },
    lotus_pad = { w = 1, h = 1, nosolid = true },
    lotus_flower = { w = 1, h = 1, nosolid = true, kind = "lotus", front = { 0, 1 } },
    fence_h = { w = 1, h = 1 },
    fence_v = { w = 1, h = 1 },
    ore_stone = { w = 1, h = 1, kind = "ore", ore = "stone" },
    ore_coal = { w = 1, h = 1, kind = "ore", ore = "coal" },
    ore_copper = { w = 1, h = 1, kind = "ore", ore = "copper" },
    ore_iron = { w = 1, h = 1, kind = "ore", ore = "iron" },
    ore_gold = { w = 1, h = 1, kind = "ore", ore = "gold" },
    ore_jade = { w = 1, h = 1, kind = "ore", ore = "jade" },
    ore_crystal = { w = 1, h = 1, kind = "ore", ore = "crystal" },
    futon = { w = 1, h = 2, kind = "futon", front = { 0, 2 } },
    chest = { w = 1, h = 1, kind = "chest", front = { 0, 1 } },
    stove = { w = 2, h = 1, kind = "stove", front = { 0, 1 } },
    table = { w = 2, h = 1, kind = "table", front = { 0, 1 } },
    shoji = { w = 1, h = 2, nosolid = true },
    lamp_andon = { w = 1, h = 1, nosolid = true },
    plant_pot = { w = 1, h = 1, nosolid = true },
    scroll_hanging = { w = 1, h = 2, nosolid = true },
    torch = { w = 1, h = 1, nosolid = true }
}
World.OBJ = OBJ

local function bucketAdd(m, o)
    local B = World.BUCKET
    local x0, y0 = floor(o.x / B), floor(o.y / B)
    local x1, y1 = floor((o.x + o.w - 1) / B), floor((o.y + o.h - 1) / B)
    for by = y0, y1 do
        for bx = x0, x1 do
            local bk = bx + by * 64
            local list = m.buckets[bk]
            if not list then list = {}; m.buckets[bk] = list end
            list[#list + 1] = o
        end
    end
end

local function bucketRemove(m, o)
    local B = World.BUCKET
    local x0, y0 = floor(o.x / B), floor(o.y / B)
    local x1, y1 = floor((o.x + o.w - 1) / B), floor((o.y + o.h - 1) / B)
    for by = y0, y1 do
        for bx = x0, x1 do
            local list = m.buckets[bx + by * 64]
            if list then
                for i = #list, 1, -1 do
                    if list[i] == o then table.remove(list, i) end
                end
            end
        end
    end
end

function World.addObject(m, otype, x, y, data)
    local def = OBJ[otype]
    local o = {
        id = m.nextId, type = otype, x = x, y = y,
        w = def.w, h = def.h, data = data or {}, alive = true
    }
    m.nextId = m.nextId + 1
    m.objs[#m.objs + 1] = o
    if not def.nosolid then
        if def.solid then
            for _, s in ipairs(def.solid) do
                m.solidObj[(x + s[1]) + (y + s[2]) * m.w] = o
            end
        else
            for yy = y, y + def.h - 1 do
                for xx = x, x + def.w - 1 do
                    m.solidObj[xx + yy * m.w] = o
                end
            end
        end
    end
    if def.kind then
        local fx, fy
        if def.front then fx, fy = x + def.front[1], y + def.front[2]
        elseif def.door then fx, fy = x + def.door[1], y + def.door[2] end
        if fx then
            m.interact[fx + fy * m.w] = {
                kind = def.kind, obj = o, shop = def.shop, ore = def.ore,
                text = o.data.text, lot = o.data.lot, npcHome = o.data.npc
            }
        end
        if def.door and otype == "player_house" then
            m.interact[(x + 2) + (y + 4) * m.w] = { kind = "player_home", obj = o }
        end
    end
    bucketAdd(m, o)
    return o
end

function World.removeObject(m, o)
    if not o.alive then return end
    o.alive = false
    m.removed[o.id] = true
    local def = OBJ[o.type]
    if not def.nosolid then
        if def.solid then
            for _, s in ipairs(def.solid) do
                local k = (o.x + s[1]) + (o.y + s[2]) * m.w
                if m.solidObj[k] == o then m.solidObj[k] = nil end
            end
        else
            for yy = o.y, o.y + o.h - 1 do
                for xx = o.x, o.x + o.w - 1 do
                    local k = xx + yy * m.w
                    if m.solidObj[k] == o then m.solidObj[k] = nil end
                end
            end
        end
    end
    if def.kind then
        local fx, fy
        if def.front then fx, fy = o.x + def.front[1], o.y + def.front[2]
        elseif def.door then fx, fy = o.x + def.door[1], o.y + def.door[2] end
        if fx then
            local k = fx + fy * m.w
            if m.interact[k] and m.interact[k].obj == o then m.interact[k] = nil end
        end
    end
    bucketRemove(m, o)
    for i = #m.objs, 1, -1 do
        if m.objs[i] == o then table.remove(m.objs, i) break end
    end
end

function World.interactAt(m, x, y)
    return m.interact[x + y * m.w]
end

-- ============================================================
-- ГЕНЕРАЦИЯ ОСНОВНОГО МИРА
-- ============================================================

World.npcHouses = {}
World.lots = {}
World.westSlots = {
    { kind = "coop", x = 66, y = 118 },
    { kind = "pond", x = 70, y = 136 },
    { kind = "pasture", x = 84, y = 122 }
}
World.markers = {}
World.signTexts = {}

local function fillRect(m, x0, y0, x1, y1, id)
    for y = y0, y1 do
        for x = x0, x1 do m.tiles[x + y * m.w] = id end
    end
end

local function rectOverlaps(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1)
    return ax0 <= bx1 and ax1 >= bx0 and ay0 <= by1 and ay1 >= by0
end

function World.generate(seed)
    World.seed = seed or 20260
    local rand = lcg(World.seed)
    local m = newMap(256, 256, ID.grass)
    World.map = m
    World.npcHouses = {}
    World.lots = {}
    World.markers = {}

    -- Лёгкий шум травы и лесные пятна
    for y = 0, 255 do
        for x = 0, 255 do
            local r = rand()
            if r < 0.16 then m.tiles[key(x, y)] = ID.grass2 end
            if y < 100 and x > 85 and x < 185 and r > 0.72 then
                m.tiles[key(x, y)] = ID.forest
            end
        end
    end

    -- Северные скалы и вход в шахту
    fillRect(m, 90, 28, 180, 33, ID.stone_wall)
    fillRect(m, 90, 34, 180, 37, ID.gravel)
    fillRect(m, 132, 34, 136, 37, ID.gravel)
    World.addObject(m, "mine_gate", 133, 34)
    World.addObject(m, "torch", 131, 36)
    World.addObject(m, "torch", 137, 36)

    -- Тропа север-юг: шахта -> роща -> поместье -> деревня
    fillRect(m, 134, 38, 134, 119, ID.path_sand)
    fillRect(m, 120, 119, 120, 120, ID.path_sand)
    fillRect(m, 120, 120, 144, 120, ID.path_sand)
    fillRect(m, 144, 120, 144, 128, ID.path_sand)

    -- Поместье игрока
    fillRect(m, 115, 115, 140, 140, ID.grass)
    fillRect(m, 118, 121, 137, 140, ID.field) -- поле 20x20
    World.addObject(m, "player_house", 118, 115)
    World.addObject(m, "bin", 123, 119)
    World.addObject(m, "well", 125, 118)
    World.addObject(m, "scarecrow", 138, 124)
    World.addObject(m, "lantern_red", 117, 119)
    World.spawn = { x = 120, y = 120 }

    -- Деревня: улица, площадь, лавки
    fillRect(m, 145, 128, 195, 129, ID.path_stone)
    fillRect(m, 141, 128, 148, 128, ID.path_sand)
    fillRect(m, 158, 130, 168, 133, ID.stone_floor)
    World.addObject(m, "shop_haru", 149, 124)
    World.addObject(m, "shop_tetsu", 157, 124)
    World.addObject(m, "shop_itiban", 165, 124)
    World.addObject(m, "shop_kenji", 173, 124)
    World.addObject(m, "lantern_green", 148, 126)
    World.addObject(m, "anvil", 160, 127)
    World.addObject(m, "lantern_red", 172, 127)
    World.addObject(m, "board", 162, 131)
    World.addObject(m, "stone_lantern", 157, 131)
    World.addObject(m, "stone_lantern", 169, 131)

    -- 100 домов NPC на сетке 4x4, исключая занятые зоны
    local reserved = {
        { 149, 124, 152, 127 }, { 157, 124, 160, 127 },
        { 165, 124, 168, 127 }, { 173, 124, 176, 127 },
        { 145, 128, 195, 129 }, { 158, 130, 168, 133 },
        { 148, 126, 148, 126 }, { 160, 127, 160, 127 }, { 172, 127, 172, 127 }
    }
    local houseCount = 0
    for _, ry in ipairs({ 111, 115, 119, 123, 127, 131, 135, 139, 143, 147 }) do
        for hx = 146, 190, 4 do
            if houseCount < 100 then
                local blocked = false
                for _, r in ipairs(reserved) do
                    if rectOverlaps(hx, ry, hx + 2, ry + 2, r[1], r[2], r[3], r[4]) then
                        blocked = true break
                    end
                end
                if not blocked then
                    houseCount = houseCount + 1
                    local variant = 1 + (houseCount % 6)
                    local o = World.addObject(m, "house_" .. variant, hx, ry, { npc = houseCount })
                    World.npcHouses[houseCount] = { x = hx, y = ry, door = { hx + 1, ry + 3 }, obj = o }
                    m.tiles[(hx + 1) + (ry + 3) * m.w] = ID.path_sand
                end
            end
        end
    end
    World.npcHouseCount = houseCount

    -- 15 свободных участков под застройку
    local lotPos = {}
    for lx = 146, 190, 4 do lotPos[#lotPos + 1] = { lx, 152 } end
    lotPos[#lotPos + 1] = { 146, 106 }
    lotPos[#lotPos + 1] = { 150, 106 }
    lotPos[#lotPos + 1] = { 154, 106 }
    for i = 1, 15 do
        local p = lotPos[i]
        fillRect(m, p[1], p[2], p[1] + 2, p[2] + 2, ID.lot)
        local sign = World.addObject(m, "lot_sign", p[1] + 1, p[2] + 3, { lot = i, text = "Участок №" .. i .. " — продаётся. Бюро «Кэндзи»." })
        World.lots[i] = { x = p[1], y = p[2], sign = sign, owned = false, built = false, sold = false }
    end

    -- Юг: река Сакуры, мосты, пляж, море
    fillRect(m, 130, 152, 135, 197, ID.sand)
    fillRect(m, 131, 152, 134, 197, ID.water_river)
    fillRect(m, 88, 196, 182, 199, ID.sand)
    fillRect(m, 88, 199, 182, 199, ID.sand_wet)
    fillRect(m, 88, 200, 182, 210, ID.water_sea)
    fillRect(m, 129, 196, 136, 199, ID.water_river)
    fillRect(m, 129, 160, 136, 160, ID.bridge_h)
    fillRect(m, 129, 176, 136, 176, ID.bridge_h)
    fillRect(m, 163, 134, 163, 195, ID.path_sand)
    fillRect(m, 128, 155, 128, 180, ID.path_sand)
    fillRect(m, 105, 155, 128, 155, ID.path_sand)

    -- Лотосы и тени рыб
    for i = 1, 10 do
        local lx = 131 + floor(rand() * 4)
        local ly = 154 + floor(rand() * 40)
        if m.tiles[key(lx, ly)] == ID.water_river then
            World.addObject(m, "lotus_pad", lx, ly)
        end
    end
    for i = 1, 12 do
        local lx = 131 + floor(rand() * 4)
        local ly = 154 + floor(rand() * 40)
        if m.tiles[key(lx, ly)] == ID.water_river and not m.solidObj[key(lx, ly)] then
            World.addObject(m, "lotus_flower", lx, ly)
        end
    end

    -- Запад: онсэн, курятник, пруд кои, загон вагю
    fillRect(m, 40, 100, 105, 155, ID.grass)
    fillRect(m, 51, 107, 60, 114, ID.gravel)
    fillRect(m, 52, 108, 59, 113, ID.water_onsen)
    World.addObject(m, "onsen_rocks", 50, 107)
    World.addObject(m, "onsen_rocks", 60, 108)
    World.addObject(m, "onsen_rocks", 51, 114)
    World.addObject(m, "onsen_rocks", 59, 114)
    World.addObject(m, "stone_lantern", 61, 110)
    fillRect(m, 105, 120, 119, 120, ID.path_sand)
    fillRect(m, 61, 116, 105, 116, ID.path_sand)
    fillRect(m, 61, 116, 61, 120, ID.path_sand)
    World.addObject(m, "coop", 62, 120)
    fillRect(m, 70, 128, 77, 133, ID.water_pond)
    fillRect(m, 69, 127, 78, 134, ID.sand)
    fillRect(m, 70, 128, 77, 133, ID.water_pond)
    for fx = 80, 95 do
        World.addObject(m, "fence_h", fx, 136)
        if fx ~= 87 then World.addObject(m, "fence_h", fx, 147) end
    end
    for fy = 137, 146 do
        World.addObject(m, "fence_v", 80, fy)
        World.addObject(m, "fence_v", 95, fy)
    end

    -- Север: храм Тории, роща
    World.addObject(m, "torii", 120, 60)
    World.addObject(m, "shrine", 126, 61)
    World.addObject(m, "stone_lantern", 118, 63)
    World.addObject(m, "stone_lantern", 124, 63)
    World.addObject(m, "jizo", 128, 64)
    fillRect(m, 121, 63, 121, 70, ID.path_sand)
    fillRect(m, 121, 70, 134, 70, ID.path_sand)

    local function freeSpot(x0, y0, x1, y1, w, h)
        for tries = 1, 40 do
            local x = x0 + floor(rand() * (x1 - x0 - w + 1))
            local y = y0 + floor(rand() * (y1 - y0 - h + 1))
            local ok = true
            for yy = y - 1, y + h do
                for xx = x - 1, x + w do
                    local t = m.tiles[xx + yy * m.w]
                    if t ~= ID.grass and t ~= ID.grass2 and t ~= ID.forest then ok = false end
                    if m.solidObj[xx + yy * m.w] then ok = false end
                end
            end
            if ok then return x, y end
        end
        return nil, nil
    end

    for i = 1, 46 do
        local x, y = freeSpot(92, 40, 178, 94, 1, 2)
        if x then World.addObject(m, "bamboo", x, y) end
    end
    for i = 1, 34 do
        local x, y = freeSpot(92, 40, 178, 94, 2, 3)
        if x then World.addObject(m, "tree_pine", x, y) end
    end
    for i = 1, 12 do
        local x, y = freeSpot(112, 52, 132, 78, 2, 3)
        if x then World.addObject(m, "tree_sakura", x, y) end
    end
    for i = 1, 12 do
        local x, y = freeSpot(92, 40, 178, 94, 2, 3)
        if x then World.addObject(m, "tree_maple", x, y) end
    end
    for i = 1, 22 do
        local x, y = freeSpot(92, 38, 178, 94, 1, 1)
        if x then World.addObject(m, "rock_small", x, y) end
    end
    for i = 1, 14 do
        local x, y = freeSpot(92, 40, 178, 94, 1, 1)
        if x then World.addObject(m, "shiitake", x, y) end
    end
    for i = 1, 20 do
        local x, y = freeSpot(92, 40, 178, 94, 1, 1)
        if x then World.addObject(m, "herb", x, y) end
    end
    for i = 1, 26 do
        local x, y = freeSpot(42, 102, 104, 154, 1, 1)
        if x then World.addObject(m, "flower_" .. (1 + floor(rand() * 3)), x, y) end
    end
    for i = 1, 18 do
        local x, y = freeSpot(42, 102, 104, 154, 1, 1)
        if x then World.addObject(m, "grass_tuft", x, y) end
    end
    for i = 1, 10 do
        local x, y = freeSpot(115, 115, 140, 140, 1, 1)
        if x and m.tiles[key(x, y)] ~= ID.field then World.addObject(m, "bush", x, y) end
    end
    for i = 1, 8 do
        local x, y = freeSpot(142, 108, 198, 152, 2, 3)
        if x then World.addObject(m, "tree_sakura", x, y) end
    end

    -- Указатели
    local signs = {
        { 140, 118, "→ Деревня Коморэби: лавки, доска объявлений" },
        { 146, 126, "Улица: Хару • Тэцу • Итибан • Кэндзи" },
        { 133, 108, "↑ Бамбуковая роща, храм Тории, шахта" },
        { 133, 40, "↑ Вход в горную шахту (E)" },
        { 162, 148, "↓ Река Сакуры, мосты и море" },
        { 110, 118, "← Луга, пастбища и онсэн" },
        { 52, 115, "Онсэн: купание восстанавливает силы (E)" },
        { 119, 64, "Храм Тории: помолитесь о удаче (E)" }
    }
    for _, s in ipairs(signs) do
        World.addObject(m, "sign", s[1], s[2], { text = s[3] })
    end

    -- Живность
    World.animals = {}
    local function animal(kind, x, y, rx, ry, water)
        World.animals[#World.animals + 1] = {
            kind = kind, x = x * 32, y = y * 32, hx = x * 32, hy = y * 32,
            rx = rx * 32, ry = ry * 32, t = rand() * 3, dir = 1,
            vx = 0, vy = 0, phase = rand() * 10, water = water
        }
    end
    animal("kitsune", 108, 55, 8, 6)
    animal("kitsune", 160, 70, 8, 6)
    animal("tanuki", 100, 80, 7, 5)
    animal("tanuki", 150, 88, 7, 5)
    for i = 1, 6 do animal("butterfly", 45 + i * 8, 105 + (i % 3) * 12, 4, 3) end
    for i = 1, 3 do animal("koi", 72 + i, 130, 2, 1, true) end
    for i = 1, 5 do animal("fish_shadow", 131 + (i % 4), 156 + i * 7, 1, 3, true) end
    for i = 1, 4 do animal("fish_shadow", 100 + i * 18, 203 + (i % 3), 4, 2, true) end
    animal("chicken", 63, 123, 3, 2)
    animal("chicken", 65, 124, 3, 2)
    animal("chicken", 64, 122, 3, 2)
    animal("cow", 87, 141, 5, 4)

    -- Отметки мини-карты
    World.markers = {
        { name = "Дом", icon = "home", x = 120, y = 117 },
        { name = "Хару", icon = "haru", x = 151, y = 125 },
        { name = "Тэцу", icon = "tetsu", x = 159, y = 125 },
        { name = "Итибан", icon = "itiban", x = 167, y = 125 },
        { name = "Кэндзи", icon = "kenji", x = 175, y = 125 },
        { name = "Доска", icon = "board", x = 163, y = 132 },
        { name = "Шахта", icon = "mine", x = 134, y = 35 },
        { name = "Онсэн", icon = "onsen", x = 56, y = 111 },
        { name = "Тории", icon = "torii", x = 121, y = 61 },
        { name = "Поле", icon = "field", x = 128, y = 131 },
        { name = "Мост", icon = "bridge", x = 132, y = 160 },
        { name = "Море", icon = "bridge", x = 135, y = 200 }
    }

    World.buildMinimap()
    World.buildInterior()
    World.mine = nil
    return m
end

function World.buildMinimap()
    local m = World.map
    local id = love.image.newImageData(256, 256)
    for y = 0, 255 do
        for x = 0, 255 do
            local c = T.minimap[TNAME[m.tiles[key(x, y)]]] or { 0, 0, 0, 1 }
            id:setPixel(x, y, c[1], c[2], c[3], 1)
        end
    end
    World.minimapData = id
    if World.minimapImg then World.minimapImg:release() end
    World.minimapImg = lg.newImage(id)
    World.minimapImg:setFilter("nearest", "nearest")
    World.minimapDirty = false
end

function World.refreshMinimap()
    if World.minimapDirty and World.minimapData then
        if World.minimapImg then World.minimapImg:release() end
        World.minimapImg = lg.newImage(World.minimapData)
        World.minimapImg:setFilter("nearest", "nearest")
        World.minimapDirty = false
    end
end

function World.zoneAt(x, y)
    if x >= 115 and x <= 140 and y >= 115 and y <= 140 then return "Поместье игрока" end
    if x >= 141 and x <= 199 and y >= 106 and y <= 155 then return "Деревня Коморэби" end
    if y >= 152 and y <= 210 and x >= 88 and x <= 182 then return "Река Сакуры и море" end
    if y >= 28 and y <= 95 and x >= 90 and x <= 180 then return "Бамбуковая роща и шахта" end
    if x >= 40 and x <= 105 and y >= 100 and y <= 155 then return "Луга и онсэн" end
    return "Окрестности Коморэби"
end

-- ============================================================
-- ЗАСТРОЙКА УЧАСТКОВ И ЗАПАДНЫХ ПОСТРОЕК
-- ============================================================

function World.buildLot(i, variant)
    local lot = World.lots[i]
    if not lot or lot.built then return false end
    local m = World.map
    if lot.sign then World.removeObject(m, lot.sign) lot.sign = nil end
    fillRect(m, lot.x, lot.y, lot.x + 2, lot.y + 2, ID.grass)
    local o = World.addObject(m, "house_" .. variant, lot.x, lot.y, { lot = i })
    lot.built = true
    lot.house = o
    m.tiles[(lot.x + 1) + (lot.y + 3) * m.w] = ID.path_sand
    World.minimapDirty = true
    return true
end

function World.buildWest(slotIndex)
    local slot = World.westSlots[slotIndex]
    if not slot or slot.built then return false end
    local m = World.map
    if slot.kind == "coop" then
        World.addObject(m, "coop", slot.x, slot.y)
    elseif slot.kind == "pond" then
        fillRect(m, slot.x, slot.y, slot.x + 5, slot.y + 3, ID.water_pond)
        World.animals[#World.animals + 1] = {
            kind = "koi", x = (slot.x + 2) * 32, y = (slot.y + 1) * 32,
            hx = (slot.x + 2) * 32, hy = (slot.y + 1) * 32,
            rx = 64, ry = 32, t = 0, dir = 1, vx = 0, vy = 0, phase = 0, water = true
        }
    elseif slot.kind == "pasture" then
        for fx = slot.x, slot.x + 7 do
            World.addObject(m, "fence_h", fx, slot.y)
            if fx ~= slot.x + 3 then World.addObject(m, "fence_h", fx, slot.y + 5) end
        end
        for fy = slot.y + 1, slot.y + 4 do
            World.addObject(m, "fence_v", slot.x, fy)
            World.addObject(m, "fence_v", slot.x + 7, fy)
        end
        World.animals[#World.animals + 1] = {
            kind = "cow", x = (slot.x + 3) * 32, y = (slot.y + 2) * 32,
            hx = (slot.x + 3) * 32, hy = (slot.y + 2) * 32,
            rx = 96, ry = 64, t = 0, dir = 1, vx = 0, vy = 0, phase = 0
        }
    end
    slot.built = true
    World.buildMinimap()
    return true
end

-- ============================================================
-- ИНТЕРЬЕР ДОМА ИГРОКА
-- ============================================================

function World.buildInterior()
    local m = newMap(16, 12, ID.tatami)
    World.interior = m
    fillRect(m, 0, 0, 15, 0, ID.wall_top)
    fillRect(m, 0, 1, 15, 1, ID.wall_wood)
    fillRect(m, 0, 11, 15, 11, ID.wall_wood)
    fillRect(m, 0, 2, 0, 10, ID.wall_wood)
    fillRect(m, 15, 2, 15, 10, ID.wall_wood)
    fillRect(m, 1, 2, 14, 2, ID.wood_floor)
    fillRect(m, 1, 10, 14, 10, ID.wood_floor)
    fillRect(m, 10, 3, 14, 9, ID.wood_floor)
    m.tiles[7 + 10 * 16] = ID.door_mat
    m.tiles[7 + 11 * 16] = ID.door_mat
    m.solidObj[7 + 11 * 16] = nil
    m.interact[7 + 10 * 16] = { kind = "exit_house" }
    m.interact[7 + 11 * 16] = { kind = "exit_house" }
    World.addObject(m, "futon", 3, 3)
    World.addObject(m, "chest", 12, 3)
    World.addObject(m, "stove", 11, 5)
    World.addObject(m, "table", 5, 6)
    World.addObject(m, "lamp_andon", 2, 5)
    World.addObject(m, "plant_pot", 14, 8)
    World.addObject(m, "scroll_hanging", 8, 1)
    World.addObject(m, "shoji", 5, 1)
    World.addObject(m, "shoji", 10, 1)
    World.interiorSpawn = { x = 7, y = 9 }
    -- выход на футон тоже через E рядом
    m.interact[3 + 5 * 16] = { kind = "futon", obj = m.objs[1] }
end

-- ============================================================
-- ПРОЦЕДУРНАЯ ШАХТА
-- ============================================================

function World.generateMine(level, seed)
    local rand = lcg(seed + level * 7919)
    local m = newMap(48, 48, ID.mine_wall)
    World.mine = m
    m.level = level
    for y = 1, 46 do
        for x = 1, 46 do
            if rand() < 0.62 then m.tiles[x + y * 48] = ID.mine_floor end
        end
    end
    local sx, sy = 24, 44
    local cx, cy = sx, sy
    local dx, dy = sx, 6
    -- гарантированный путь от входа к дальней лестнице
    while cy > dy do
        m.tiles[cx + cy * 48] = ID.mine_floor
        if rand() < 0.5 then
            cx = min(46, max(1, cx + (rand() < 0.5 and -1 or 1)))
        else
            cy = cy - 1
        end
    end
    dx = cx
    m.tiles[sx + sy * 48] = ID.mine_floor
    m.tiles[dx + dy * 48] = ID.mine_floor
    m.tiles[dx + (dy + 1) * 48] = ID.mine_floor
    -- расчистка вокруг входа
    for yy = sy - 1, sy + 1 do
        for xx = sx - 1, sx + 1 do m.tiles[xx + yy * 48] = ID.mine_floor end
    end
    m.tiles[sx + sy * 48] = ID.ladder_up
    m.interact[sx + sy * 48] = { kind = "mine_up" }
    m.tiles[dx + dy * 48] = ID.ladder
    m.interact[dx + dy * 48] = { kind = "mine_down" }
    m.spawn = { x = sx, y = sy - 1 }
    m.down = { x = dx, y = dy }

    local function placeOre(otype, count)
        local placed = 0
        for tries = 1, 400 do
            if placed >= count then break end
            local x = 1 + floor(rand() * 46)
            local y = 1 + floor(rand() * 46)
            if m.tiles[x + y * 48] == ID.mine_floor and not m.solidObj[x + y * 48]
                and not m.interact[x + y * 48] and (abs(x - sx) + abs(y - sy)) > 3 then
                World.addObject(m, otype, x, y)
                placed = placed + 1
            end
        end
    end
    placeOre("ore_stone", 36)
    placeOre("ore_coal", 12 + level)
    placeOre("ore_copper", 9 + level)
    placeOre("ore_iron", 6 + level)
    placeOre("ore_gold", 2 + floor(level / 2))
    placeOre("ore_jade", 1 + floor(level / 3))
    placeOre("ore_crystal", floor(level / 4) + (rand() < 0.4 and 1 or 0))
    for i = 1, 8 do
        local x = 1 + floor(rand() * 46)
        local y = 1 + floor(rand() * 46)
        if m.tiles[x + y * 48] == ID.mine_floor and not m.solidObj[x + y * 48] then
            World.addObject(m, "torch", x, y)
        end
    end
    return m
end

-- ============================================================
-- ЖИВНОСТЬ: ОБНОВЛЕНИЕ
-- ============================================================

function World.update(dt, time)
    local m = World.map
    if not m then return end
    for _, a in ipairs(World.animals) do
        a.t = a.t - dt
        if a.kind == "butterfly" then
            a.x = a.hx + sin(time * 0.7 + a.phase) * a.rx
            a.y = a.hy + cos(time * 0.9 + a.phase * 2) * a.ry * 0.6
        elseif a.kind == "koi" then
            a.x = a.hx + cos(time * 0.4 + a.phase) * a.rx
            a.y = a.hy + sin(time * 0.4 + a.phase) * a.ry
            a.dir = (cos(time * 0.4 + a.phase + 0.1) - cos(time * 0.4 + a.phase)) >= 0 and 3 or 2
        else
            if a.t <= 0 then
                a.t = 1.5 + math.random() * 3
                if math.random() < 0.4 then
                    a.vx, a.vy = 0, 0
                else
                    local ang = math.random() * 2 * pi
                    local sp = (a.kind == "fish_shadow") and 14 or 22
                    a.vx, a.vy = cos(ang) * sp, sin(ang) * sp
                end
            end
            local nx, ny = a.x + a.vx * dt, a.y + a.vy * dt
            if abs(nx - a.hx) > a.rx then a.vx = -a.vx nx = a.x end
            if abs(ny - a.hy) > a.ry then a.vy = -a.vy ny = a.y end
            if a.water then
                local tx, ty = floor(nx / 32), floor(ny / 32)
                local t = World.tileAt(m, tx, ty)
                if t ~= ID.water_river and t ~= ID.water_sea and t ~= ID.water_pond then
                    a.vx, a.vy = -a.vx, -a.vy
                    nx, ny = a.x, a.y
                end
            end
            a.x, a.y = nx, ny
            if a.vx > 1 then a.dir = 3 elseif a.vx < -1 then a.dir = 2 end
        end
    end
end

-- ============================================================
-- ОТРИСОВКА С FRUSTUM CULLING
-- ============================================================

function World.tileTexture(id, time)
    local name = TNAME[id]
    if id == ID.water_river then return T.waterFrame("river", time) end
    if id == ID.water_sea then return T.waterFrame("sea", time) end
    if id == ID.water_pond then return T.waterFrame("pond", time) end
    if id == ID.water_onsen then return T.waterFrame("onsen", time) end
    return T.tiles[name]
end

-- cam = {x, y, w, h} в пикселях. Рисуются только видимые тайлы.
function World.drawTiles(m, cam, time)
    local ts = 32
    local x0 = max(0, floor(cam.x / ts))
    local y0 = max(0, floor(cam.y / ts))
    local x1 = min(m.w - 1, floor((cam.x + cam.w) / ts))
    local y1 = min(m.h - 1, floor((cam.y + cam.h) / ts))
    for y = y0, y1 do
        local row = y * m.w
        for x = x0, x1 do
            local img = World.tileTexture(m.tiles[row + x], time)
            if img then lg.draw(img, x * ts, y * ts) end
        end
    end
    return x0, y0, x1, y1
end

-- Сбор видимых объектов + живности для painter-sort вместе с персонажами.
function World.collectVisible(m, cam, time, out)
    out = out or {}
    local B = World.BUCKET
    local bx0 = max(0, floor(cam.x / (B * 32)))
    local by0 = max(0, floor(cam.y / (B * 32)))
    local bx1 = floor((cam.x + cam.w) / (B * 32))
    local by1 = floor((cam.y + cam.h) / (B * 32))
    local seen = {}
    for by = by0, by1 do
        for bx = bx0, bx1 do
            local list = m.buckets[bx + by * 64]
            if list then
                for _, o in ipairs(list) do
                    if o.alive and not seen[o.id] then
                        seen[o.id] = true
                        local px, py = o.x * 32, o.y * 32
                        local def = T.objects[o.type]
                        local img
                        if o.type == "torch" then
                            img = T.animFrame("torch", time + o.id)
                        else
                            img = def and def.img
                        end
                        if img then
                            local drawY = py + o.h * 32 - (def and def.h or 32)
                            out[#out + 1] = {
                                img = img, x = px, y = drawY,
                                sy = py + o.h * 32, obj = o
                            }
                        end
                    end
                end
            end
        end
    end
    if m == World.map then
        for _, a in ipairs(World.animals) do
            if a.x > cam.x - 64 and a.x < cam.x + cam.w + 64
                and a.y > cam.y - 64 and a.y < cam.y + cam.h + 64 then
                local img = T.animFrame(a.kind, time + a.phase)
                if img then
                    local flip = (a.dir == 2) and -1 or 1
                    out[#out + 1] = {
                        img = img, x = a.x, y = a.y, sy = a.y + 16,
                        sx = flip, ox = (flip == -1) and img:getWidth() or 0, animal = a
                    }
                end
            end
        end
    end
    return out
end

function World.drawCollected(list)
    table.sort(list, function(a, b) return a.sy < b.sy end)
    for _, e in ipairs(list) do
        if e.quad then
            lg.draw(e.img, e.quad, e.x, e.y)
        else
            lg.draw(e.img, e.x, e.y, 0, e.sx or 1, 1, e.ox or 0, 0)
        end
    end
end

-- ============================================================
-- СЕРИАЛИЗАЦИЯ МИРА ДЛЯ СОХРАНЕНИЯ (SQLite в mechanics.lua)
-- ============================================================

local function rleEncode(m)
    local parts = {}
    local run, cur = 0, m.tiles[0]
    for i = 0, m.w * m.h - 1 do
        local t = m.tiles[i]
        if t == cur then
            run = run + 1
        else
            parts[#parts + 1] = run .. "." .. cur
            cur, run = t, 1
        end
    end
    parts[#parts + 1] = run .. "." .. cur
    return table.concat(parts, ";")
end

local function rleDecode(m, s)
    local i = 0
    for chunk in s:gmatch("[^;]+") do
        local n, t = chunk:match("(%d+)%.(%d+)")
        n, t = tonumber(n), tonumber(t)
        for j = 1, n do
            m.tiles[i] = t
            i = i + 1
        end
    end
end

function World.serialize()
    local removed = {}
    for id in pairs(World.map.removed) do removed[#removed + 1] = id end
    table.sort(removed)
    local lots = {}
    for i, l in ipairs(World.lots) do
        lots[i] = { owned = l.owned, built = l.built, sold = l.sold, variant = l.variant or 1 }
    end
    local west = {}
    for i, s in ipairs(World.westSlots) do west[i] = s.built or false end
    return { seed = World.seed, rle = rleEncode(World.map), removed = removed, lots = lots, west = west }
end

function World.deserialize(data)
    World.generate(data.seed or 20260)
    local m = World.map
    rleDecode(m, data.rle)
    local byId = {}
    for _, o in ipairs(m.objs) do byId[o.id] = o end
    for _, id in ipairs(data.removed or {}) do
        if byId[id] then World.removeObject(m, byId[id]) end
    end
    for i, ld in ipairs(data.lots or {}) do
        local lot = World.lots[i]
        lot.owned = ld.owned
        lot.variant = ld.variant
        if ld.built then
            World.buildLot(i, ld.variant or 1)
            lot.sold = ld.sold
        end
    end
    for i, b in ipairs(data.west or {}) do
        if b then World.buildWest(i) end
    end
    World.buildMinimap()
end

return World
