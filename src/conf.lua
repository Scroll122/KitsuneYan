-- src/textures.lua
-- «Коморэби: Сад Тысячи Лепестков»
-- Вся пиксельная графика игры генерируется здесь через love.image.newImageData.
-- Никаких внешних картинок: тайлы мира 256x256, японские постройки, природа,
-- 16 культур по 5 стадий роста, 100 иконок (инструменты, семена, урожай,
-- 20 рыб, руды, блюда, подарки, достижения), частицы, интерфейс, животные,
-- игрок и ровно 100 NPC с 4-кадровой ходьбой в 4 направлениях.
-- Фильтр nearest ставится каждому изображению: чёткий пиксель-арт без мыла.

local Textures = {}

local lg = love.graphics
local li = love.image
local floor = math.floor
local min = math.min
local max = math.max
local abs = math.abs
local sqrt = math.sqrt
local sin = math.sin
local cos = math.cos
local pi = math.pi

Textures.TILE = 32
Textures.DIR = { DOWN = 1, LEFT = 2, RIGHT = 3, UP = 4 }
Textures.WALK_FRAMES = 4
Textures.NPC_COUNT = 100
Textures.CHAR_SIZE = 32

Textures.tiles = {}
Textures.minimap = {}
Textures.water = {}
Textures.objects = {}
Textures.icons = {}
Textures.crops = {}
Textures.animated = {}
Textures.particles = {}
Textures.ui = {}
Textures.npc = {}
Textures.player = nil
Textures.backdrop = nil
Textures.windowIcon = nil
Textures.loaded = false

-- ============================================================
-- ЦВЕТ И БАЗОВЫЕ ПИКСЕЛЬНЫЕ ОПЕРАЦИИ
-- ============================================================

local function C(hex, a)
    return {
        floor(hex / 65536) % 256 / 255,
        floor(hex / 256) % 256 / 255,
        hex % 256 / 255,
        a or 1
    }
end

local function shade(c, f)
    return { min(1, c[1] * f), min(1, c[2] * f), min(1, c[3] * f), c[4] or 1 }
end

local function mix(a, b, t)
    return {
        a[1] + (b[1] - a[1]) * t,
        a[2] + (b[2] - a[2]) * t,
        a[3] + (b[3] - a[3]) * t,
        (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * t
    }
end

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

-- Детерминированный генератор (Парк-Миллер): текстуры одинаковы при каждом запуске.
local function lcg(seed)
    local s = seed % 2147483647
    if s <= 0 then s = s + 2147483646 end
    return function()
        s = (s * 16807) % 2147483647
        return (s - 1) / 2147483646
    end
end

local P = {
    ink = C(0x2A2422),
    paper = C(0xF4EAD2),
    paperDark = C(0xE0D2B4),
    gold = C(0xD9B44A),
    goldDark = C(0xA8842E),
    goldLight = C(0xF2D98A),
    red = C(0xC0392B),
    redDark = C(0x8E2A20),
    vermilion = C(0xD9482E),
    wood = C(0x8A5A36),
    woodDark = C(0x6B4226),
    woodLight = C(0xA8764A),
    roof = C(0x3E4450),
    roofLight = C(0x565E6E),
    roofDark = C(0x2A2E38),
    plaster = C(0xEFE6D0),
    plasterShade = C(0xD8CBB0),
    grass = C(0x79C24E),
    grassDark = C(0x5FA03C),
    grassLight = C(0x8ED45E),
    forest = C(0x5E9A44),
    dirt = C(0xB08A5A),
    dirtDark = C(0x8F6C42),
    pathSand = C(0xE6CE8E),
    sand = C(0xEED9A0),
    sandWet = C(0xD9BE82),
    soil = C(0x8A5A3A),
    soilDark = C(0x6E4428),
    soilWet = C(0x5A3620),
    stone = C(0x9A9A92),
    stoneDark = C(0x74746C),
    stoneLight = C(0xB8B8B0),
    mortar = C(0x5A5A54),
    sakura = C(0xF2A8C0),
    sakuraDark = C(0xD97FA0),
    sakuraLight = C(0xF8C8D8),
    leaf = C(0x4E8E3A),
    leafDark = C(0x3A6E2A),
    leafLight = C(0x6EAE4E),
    skin = C(0xF2C9A0),
    white = C(0xF7F3E6),
    steel = C(0xB8BCC4),
    steelDark = C(0x7E848E),
    success = C(0x6EAE4E),
    warning = C(0xD9A23A),
    danger = C(0xC0392B),
    info = C(0x5E9AD6)
}
Textures.palette = P

-- Холст ImageData с пиксельными примитивами. Все координаты проверяются.
local function canvas(w, h)
    local id = li.newImageData(w, h)
    local cv = { id = id, w = w, h = h }

    function cv.px(x, y, c)
        x = floor(x); y = floor(y)
        if x < 0 or y < 0 or x >= w or y >= h then return end
        id:setPixel(x, y, c[1], c[2], c[3], c[4] or 1)
    end

    function cv.rect(x, y, rw, rh, c)
        if rw <= 0 or rh <= 0 then return end
        local x0 = max(0, floor(x))
        local y0 = max(0, floor(y))
        local x1 = min(w - 1, floor(x + rw - 1))
        local y1 = min(h - 1, floor(y + rh - 1))
        for yy = y0, y1 do
            for xx = x0, x1 do
                id:setPixel(xx, yy, c[1], c[2], c[3], c[4] or 1)
            end
        end
    end

    function cv.frame(x, y, fw, fh, c)
        cv.rect(x, y, fw, 1, c)
        cv.rect(x, y + fh - 1, fw, 1, c)
        cv.rect(x, y, 1, fh, c)
        cv.rect(x + fw - 1, y, 1, fh, c)
    end

    function cv.line(x0, y0, x1, y1, c)
        x0, y0, x1, y1 = floor(x0), floor(y0), floor(x1), floor(y1)
        local dx = abs(x1 - x0)
        local dy = -abs(y1 - y0)
        local sx = x0 < x1 and 1 or -1
        local sy = y0 < y1 and 1 or -1
        local err = dx + dy
        while true do
            cv.px(x0, y0, c)
            if x0 == x1 and y0 == y1 then break end
            local e2 = 2 * err
            if e2 >= dy then err = err + dy; x0 = x0 + sx end
            if e2 <= dx then err = err + dx; y0 = y0 + sy end
        end
    end

    function cv.disc(cx, cy, r, c)
        for yy = floor(cy - r), floor(cy + r) do
            for xx = floor(cx - r), floor(cx + r) do
                local dx, dy = xx - cx, yy - cy
                if dx * dx + dy * dy <= r * r then cv.px(xx, yy, c) end
            end
        end
    end

    function cv.ellipse(cx, cy, rx, ry, c)
        rx, ry = max(1, rx), max(1, ry)
        for yy = floor(cy - ry), floor(cy + ry) do
            for xx = floor(cx - rx), floor(cx + rx) do
                local dx, dy = (xx - cx) / rx, (yy - cy) / ry
                if dx * dx + dy * dy <= 1 then cv.px(xx, yy, c) end
            end
        end
    end

    function cv.ring(cx, cy, r, c)
        for yy = floor(cy - r - 1), floor(cy + r + 1) do
            for xx = floor(cx - r - 1), floor(cx + r + 1) do
                local d = sqrt((xx - cx) * (xx - cx) + (yy - cy) * (yy - cy))
                if d >= r - 0.6 and d <= r + 0.6 then cv.px(xx, yy, c) end
            end
        end
    end

    function cv.dither(x, y, dw, dh, c, p, rand)
        for yy = floor(y), floor(y + dh - 1) do
            for xx = floor(x), floor(x + dw - 1) do
                if rand() < p then cv.px(xx, yy, c) end
            end
        end
    end

    function cv.blit(src, x, y)
        for sy = 0, src.h - 1 do
            for sx = 0, src.w - 1 do
                local r, g, b, a = src.id:getPixel(sx, sy)
                if a > 0 then cv.px(x + sx, y + sy, { r, g, b, a }) end
            end
        end
    end

    function cv.blitFlipX(src, x, y)
        for sy = 0, src.h - 1 do
            for sx = 0, src.w - 1 do
                local r, g, b, a = src.id:getPixel(sx, sy)
                if a > 0 then cv.px(x + (src.w - 1 - sx), y + sy, { r, g, b, a }) end
            end
        end
    end

    function cv.bake()
        local img = lg.newImage(id)
        img:setFilter("nearest", "nearest")
        return img
    end

    return cv
end

local function regTile(name, cv, mmHex)
    Textures.tiles[name] = cv.bake()
    Textures.minimap[name] = C(mmHex)
end

local function regObj(name, cv)
    Textures.objects[name] = { img = cv.bake(), w = cv.w, h = cv.h }
end

local function regAnim(name, frames, fps)
    local imgs = {}
    for i = 1, #frames do imgs[i] = frames[i].bake() end
    Textures.animated[name] = { frames = imgs, fps = fps, w = frames[1].w, h = frames[1].h }
end

-- ============================================================
-- ОБЩИЕ ЯПОНСКИЕ ЭЛЕМЕНТЫ: КРЫША, СЁДЗИ, КАМЕНЬ
-- ============================================================

local function drawRoof(cv, cx, y, topW, botW, h, base, light, dark)
    for i = 0, h - 1 do
        local t = i / max(1, h - 1)
        local rw = floor(topW + (botW - topW) * t)
        local x0 = floor(cx - rw / 2)
        cv.rect(x0, y + i, rw, 1, base)
        if i % 3 == 2 then cv.rect(x0, y + i, rw, 1, light) end
        local seamOff = (floor(i / 3) % 2) * 2
        local sx = x0 + seamOff
        while sx < x0 + rw do
            cv.px(sx, y + i, dark)
            sx = sx + 4
        end
    end
    local ridgeW = topW + 4
    cv.rect(floor(cx - ridgeW / 2), y - 2, ridgeW, 3, dark)
    cv.rect(floor(cx - ridgeW / 2), y - 2, ridgeW, 1, light)
    local bx0 = floor(cx - botW / 2)
    cv.rect(bx0 - 2, y + h - 3, 3, 2, dark)
    cv.rect(bx0 + botW - 1, y + h - 3, 3, 2, dark)
    cv.rect(bx0, y + h - 1, botW, 1, dark)
end

local function shojiWindow(cv, x, y, w, h)
    cv.rect(x - 1, y - 1, w + 2, h + 2, P.woodDark)
    cv.rect(x, y, w, h, P.white)
    for gx = x + 4, x + w - 1, 4 do cv.rect(gx, y, 1, h, C(0xC9BFA8)) end
    for gy = y + 4, y + h - 1, 4 do cv.rect(x, gy, w, 1, C(0xC9BFA8)) end
end

local function paintRock(cv, oreColor, sparkle)
    cv.ellipse(16, 20, 13, 10, P.stoneDark)
    cv.ellipse(14, 17, 10, 7, P.stone)
    cv.ellipse(11, 14, 5, 3, P.stoneLight)
    cv.line(8, 24, 14, 27, shade(P.stoneDark, 0.8))
    cv.line(20, 12, 24, 18, shade(P.stoneDark, 0.8))
    if oreColor then
        local rand = lcg(99)
        for i = 1, 5 do
            local x = 8 + floor(rand() * 16)
            local y = 12 + floor(rand() * 12)
            cv.rect(x, y, 3, 2, oreColor)
            cv.px(x, y, shade(oreColor, 1.3))
        end
        if sparkle then
            cv.px(12, 13, P.white)
            cv.px(21, 19, P.white)
        end
    end
end

local function diamond(cv, cx, cy, r, c)
    for dy = -r, r do
        local w = r - abs(dy)
        cv.rect(cx - w, cy + dy, 2 * w + 1, 1, c)
    end
end

local function canopy(cv, cx, cy, r, main, dark, light)
    cv.disc(cx, cy, r + 1, dark)
    cv.disc(cx, cy, r, main)
    cv.disc(cx - floor(r / 3), cy - floor(r / 3), max(2, floor(r / 2)), light)
end

-- ============================================================
-- ТАЙЛЫ 32x32
-- ============================================================

local function paintGrass(cv, base, dark, light, seed)
    local rand = lcg(seed)
    cv.rect(0, 0, 32, 32, base)
    cv.dither(0, 0, 32, 32, dark, 0.07, rand)
    cv.dither(0, 0, 32, 32, light, 0.05, rand)
    for i = 1, 10 do
        local x = floor(rand() * 30) + 1
        local y = floor(rand() * 28) + 2
        cv.line(x, y, x, y - 2, dark)
        cv.px(x + 1, y - 1, light)
    end
end

local function paintTilled(cv, base, furrow, wet)
    local rand = lcg(wet and 71 or 17)
    cv.rect(0, 0, 32, 32, base)
    for row = 0, 3 do
        local y = row * 8 + 3
        cv.rect(0, y, 32, 3, furrow)
        cv.rect(0, y - 1, 32, 1, shade(base, 1.18))
    end
    cv.dither(0, 0, 32, 32, shade(base, 0.85), 0.05, rand)
    if wet then
        for i = 1, 7 do
            cv.px(floor(rand() * 32), floor(rand() * 32), alpha(C(0x6FA8C9), 0.35))
        end
    end
end

local function paintWater(cv, kind, f)
    local bases = { river = C(0x3E8ABE), sea = C(0x2E5E9E), pond = C(0x4E9AD0), onsen = C(0x7EC8C0) }
    local base = bases[kind]
    local light = shade(base, 1.28)
    local deep = shade(base, 0.82)
    local rand = lcg(kind:len() * 131 + f * 17)
    cv.rect(0, 0, 32, 32, base)
    cv.dither(0, 0, 32, 32, deep, 0.05, rand)
    local seedOff = kind:len() * 3
    for row = 0, 4 do
        local y = row * 6 + 3
        local shift = (row * 7 + f * 5 + seedOff) % 32
        cv.rect(shift, y, 7, 1, light)
        cv.rect(shift - 32, y, 7, 1, light)
        local s2 = (shift + 16) % 32
        cv.rect(s2, y + 2, 4, 1, alpha(light, 0.6))
        cv.rect(s2 - 32, y + 2, 4, 1, alpha(light, 0.6))
    end
    if kind == "onsen" then
        for i = 1, 4 do
            local x = (i * 8 + f * 3) % 30 + 1
            local y = (i * 11 + f * 5) % 28 + 2
            cv.ring(x, y, 1, alpha(P.white, 0.5))
        end
    else
        for i = 1, 3 do
            cv.px(floor(rand() * 32), floor(rand() * 32), alpha(P.white, 0.6))
        end
    end
end

local function makeTiles()
    local cv = canvas(32, 32)
    paintGrass(cv, P.grass, P.grassDark, P.grassLight, 101)
    regTile("grass", cv, 0x79C24E)

    cv = canvas(32, 32)
    paintGrass(cv, shade(P.grass, 0.96), P.grassDark, P.grassLight, 202)
    regTile("grass2", cv, 0x74BC4A)

    cv = canvas(32, 32)
    paintGrass(cv, P.forest, shade(P.forest, 0.78), shade(P.forest, 1.15), 303)
    regTile("forest", cv, 0x5E9A44)

    cv = canvas(32, 32)
    local rand = lcg(404)
    cv.rect(0, 0, 32, 32, P.dirt)
    cv.dither(0, 0, 32, 32, P.dirtDark, 0.09, rand)
    cv.dither(0, 0, 32, 32, shade(P.dirt, 1.12), 0.05, rand)
    for i = 1, 4 do cv.px(floor(rand() * 32), floor(rand() * 32), P.stoneDark) end
    regTile("dirt", cv, 0xB08A5A)

    cv = canvas(32, 32)
    rand = lcg(505)
    cv.rect(0, 0, 32, 32, P.pathSand)
    cv.dither(0, 0, 32, 32, shade(P.pathSand, 0.88), 0.08, rand)
    cv.dither(0, 0, 32, 32, shade(P.pathSand, 1.08), 0.06, rand)
    regTile("path_sand", cv, 0xE6CE8E)

    cv = canvas(32, 32)
    rand = lcg(606)
    cv.rect(0, 0, 32, 32, C(0xA8A29A))
    for by = 0, 1 do
        for bx = 0, 1 do
            local tint = 0.94 + ((bx + by) % 2) * 0.08
            cv.rect(bx * 16 + 1, by * 16 + 1, 14, 14, shade(C(0xA8A29A), tint))
        end
    end
    cv.rect(0, 0, 32, 1, P.mortar)
    cv.rect(0, 16, 32, 1, P.mortar)
    cv.rect(0, 0, 1, 32, P.mortar)
    cv.rect(16, 0, 1, 32, P.mortar)
    cv.dither(0, 0, 32, 32, shade(C(0xA8A29A), 0.85), 0.04, rand)
    regTile("path_stone", cv, 0xA8A29A)

    cv = canvas(32, 32)
    rand = lcg(707)
    cv.rect(0, 0, 32, 32, C(0xB0ACA2))
    cv.rect(0, 0, 32, 1, shade(C(0xB0ACA2), 0.8))
    cv.rect(0, 16, 32, 1, shade(C(0xB0ACA2), 0.8))
    cv.rect(0, 0, 1, 32, shade(C(0xB0ACA2), 0.8))
    cv.rect(16, 0, 1, 32, shade(C(0xB0ACA2), 0.8))
    cv.dither(0, 0, 32, 32, shade(C(0xB0ACA2), 1.1), 0.06, rand)
    cv.dither(0, 0, 32, 32, shade(C(0xB0ACA2), 0.86), 0.06, rand)
    regTile("stone_floor", cv, 0xB0ACA2)

    cv = canvas(32, 32)
    rand = lcg(808)
    cv.rect(0, 0, 32, 32, C(0xB0ACA2))
    cv.dither(0, 0, 32, 32, C(0x8E8A80), 0.14, rand)
    cv.dither(0, 0, 32, 32, C(0xC8C4BA), 0.12, rand)
    for i = 1, 5 do cv.disc(floor(rand() * 30) + 1, floor(rand() * 30) + 1, 1, C(0x9E9A90)) end
    regTile("gravel", cv, 0xB0ACA2)

    cv = canvas(32, 32)
    rand = lcg(909)
    cv.rect(0, 0, 32, 32, P.sand)
    cv.dither(0, 0, 32, 32, shade(P.sand, 1.06), 0.08, rand)
    cv.dither(0, 0, 32, 32, shade(P.sand, 0.9), 0.05, rand)
    cv.px(floor(rand() * 32), floor(rand() * 32), P.white)
    regTile("sand", cv, 0xEED9A0)

    cv = canvas(32, 32)
    rand = lcg(1010)
    cv.rect(0, 0, 32, 32, P.sandWet)
    cv.dither(0, 0, 32, 32, shade(P.sandWet, 0.88), 0.08, rand)
    cv.dither(0, 0, 32, 32, alpha(P.white, 0.5), 0.03, rand)
    regTile("sand_wet", cv, 0xD9BE82)

    cv = canvas(32, 32)
    paintTilled(cv, P.soil, P.soilDark, false)
    regTile("tilled", cv, 0x8A5A3A)

    cv = canvas(32, 32)
    paintTilled(cv, P.soilWet, shade(P.soilWet, 0.75), true)
    regTile("tilled_wet", cv, 0x5A3620)

    cv = canvas(32, 32)
    rand = lcg(1111)
    cv.rect(0, 0, 32, 32, C(0x7A4E30))
    cv.dither(0, 0, 32, 32, shade(C(0x7A4E30), 0.82), 0.09, rand)
    cv.dither(0, 0, 32, 32, P.goldDark, 0.02, rand)
    for i = 1, 3 do
        local x = floor(rand() * 28) + 2
        local y = floor(rand() * 28) + 2
        cv.line(x, y, x, y - 2, P.leafLight)
    end
    regTile("field", cv, 0x7A4E30)

    cv = canvas(32, 32)
    paintGrass(cv, shade(P.grass, 1.03), P.grassDark, P.grassLight, 1212)
    cv.rect(2, 2, 2, 5, P.wood)
    cv.rect(28, 2, 2, 5, P.wood)
    cv.rect(2, 27, 2, 5, P.wood)
    cv.rect(28, 27, 2, 5, P.wood)
    for x = 6, 26, 4 do cv.px(x, 4, alpha(P.paper, 0.7)) end
    regTile("lot", cv, 0x86C858)

    cv = canvas(32, 32)
    rand = lcg(1313)
    cv.rect(0, 0, 32, 32, P.mortar)
    for row = 0, 3 do
        local off = (row % 2 == 0) and 0 or 8
        for bx = -1, 2 do
            local x = bx * 16 + off
            cv.rect(x + 1, row * 8 + 1, 14, 6, P.stone)
            cv.rect(x + 1, row * 8 + 1, 14, 1, P.stoneLight)
            cv.rect(x + 1, row * 8 + 6, 14, 1, P.stoneDark)
            cv.dither(x + 1, row * 8 + 2, 14, 4, P.stoneDark, 0.06, rand)
        end
    end
    regTile("stone_wall", cv, 0x8A8A82)

    for _, kind in ipairs({ "river", "sea", "pond", "onsen" }) do
        Textures.water[kind] = {}
        for f = 1, 3 do
            cv = canvas(32, 32)
            paintWater(cv, kind, f)
            Textures.water[kind][f] = cv.bake()
        end
        Textures.tiles["water_" .. kind] = Textures.water[kind][1]
        local mm = { river = 0x3E8ABE, sea = 0x2E5E9E, pond = 0x4E9AD0, onsen = 0x7EC8C0 }
        Textures.minimap["water_" .. kind] = C(mm[kind])
    end

    cv = canvas(32, 32)
    cv.rect(0, 0, 32, 32, C(0xC8502E))
    for x = 3, 31, 5 do cv.rect(x, 6, 1, 20, P.redDark) end
    cv.rect(0, 6, 32, 1, shade(C(0xC8502E), 1.2))
    cv.rect(0, 0, 32, 3, P.red)
    cv.rect(0, 3, 32, 1, P.redDark)
    cv.rect(0, 28, 32, 3, P.red)
    cv.rect(0, 27, 32, 1, P.redDark)
    for _, x in ipairs({ 1, 15, 29 }) do
        cv.rect(x, 0, 3, 6, P.redDark)
        cv.rect(x, 26, 3, 6, P.redDark)
        cv.px(x + 1, 0, P.gold)
        cv.px(x + 1, 31, P.gold)
    end
    regTile("bridge_h", cv, 0xC0392B)

    cv = canvas(32, 32)
    cv.rect(0, 0, 32, 32, C(0xC8502E))
    for y = 3, 31, 5 do cv.rect(6, y, 20, 1, P.redDark) end
    cv.rect(6, 0, 1, 32, shade(C(0xC8502E), 1.2))
    cv.rect(0, 0, 3, 32, P.red)
    cv.rect(3, 0, 1, 32, P.redDark)
    cv.rect(28, 0, 3, 32, P.red)
    cv.rect(27, 0, 1, 32, P.redDark)
    for _, y in ipairs({ 1, 15, 29 }) do
        cv.rect(0, y, 6, 3, P.redDark)
        cv.rect(26, y, 6, 3, P.redDark)
        cv.px(0, y + 1, P.gold)
        cv.px(31, y + 1, P.gold)
    end
    regTile("bridge_v", cv, 0xC0392B)

    cv = canvas(32, 32)
    cv.rect(0, 0, 32, 32, C(0xCBC28C))
    for y = 0, 31, 2 do cv.rect(0, y, 32, 1, shade(C(0xCBC28C), 0.94)) end
    cv.rect(0, 0, 32, 2, C(0x50603C))
    cv.rect(0, 0, 2, 32, C(0x50603C))
    cv.px(2, 2, P.gold)
    regTile("tatami", cv, 0xCBC28C)

    cv = canvas(32, 32)
    rand = lcg(1414)
    for p = 0, 3 do
        local tint = (p % 2 == 0) and 1 or 0.92
        cv.rect(0, p * 8, 32, 8, shade(P.wood, tint))
        cv.rect(0, p * 8, 32, 1, P.woodDark)
        cv.rect((p * 11) % 32, p * 8, 1, 8, P.woodDark)
        cv.dither(0, p * 8 + 1, 32, 7, shade(P.wood, 0.85), 0.04, rand)
    end
    regTile("wood_floor", cv, 0x8A5A36)

    cv = canvas(32, 32)
    cv.rect(0, 0, 32, 32, P.woodDark)
    for x = 0, 31, 8 do
        cv.rect(x, 4, 7, 28, shade(P.woodDark, 1.15))
        cv.rect(x + 6, 4, 1, 28, shade(P.woodDark, 0.8))
    end
    cv.rect(0, 0, 32, 4, shade(P.woodDark, 0.7))
    cv.rect(0, 3, 32, 1, P.wood)
    regTile("wall_wood", cv, 0x6B4226)

    cv = canvas(32, 32)
    cv.rect(0, 0, 32, 32, P.roofDark)
    for y = 3, 31, 4 do cv.rect(0, y, 32, 1, P.roofLight) end
    cv.rect(0, 0, 32, 2, P.roof)
    regTile("wall_top", cv, 0x2A2E38)

    cv = canvas(32, 32)
    rand = lcg(1515)
    for p = 0, 3 do
        cv.rect(0, p * 8, 32, 8, shade(P.wood, (p % 2 == 0) and 1 or 0.92))
        cv.rect(0, p * 8, 32, 1, P.woodDark)
    end
    cv.rect(6, 8, 20, 16, P.red)
    cv.frame(6, 8, 20, 16, P.gold)
    cv.rect(9, 11, 14, 10, P.redDark)
    regTile("door_mat", cv, 0xC0392B)

    cv = canvas(32, 32)
    rand = lcg(1616)
    cv.rect(0, 0, 32, 32, C(0x6E645C))
    cv.dither(0, 0, 32, 32, shade(C(0x6E645C), 0.8), 0.1, rand)
    cv.dither(0, 0, 32, 32, shade(C(0x6E645C), 1.15), 0.05, rand)
    cv.line(6, 22, 12, 26, shade(C(0x6E645C), 0.7))
    regTile("mine_floor", cv, 0x6E645C)

    cv = canvas(32, 32)
    rand = lcg(1717)
    cv.rect(0, 0, 32, 32, C(0x4A443E))
    cv.rect(2, 2, 12, 9, C(0x5A544C))
    cv.rect(17, 4, 13, 10, C(0x565048))
    cv.rect(4, 16, 14, 12, C(0x524C44))
    cv.rect(21, 18, 9, 11, C(0x5A544C))
    cv.rect(2, 2, 12, 1, C(0x6E685E))
    cv.rect(17, 4, 13, 1, C(0x6E685E))
    cv.line(10, 8, 14, 14, C(0x322E2A))
    cv.line(24, 20, 27, 27, C(0x322E2A))
    cv.dither(0, 0, 32, 32, C(0x322E2A), 0.06, rand)
    regTile("mine_wall", cv, 0x4A443E)

    cv = canvas(32, 32)
    rand = lcg(1818)
    cv.rect(0, 0, 32, 32, C(0x6E645C))
    cv.dither(0, 0, 32, 32, shade(C(0x6E645C), 0.8), 0.08, rand)
    cv.rect(9, 0, 3, 32, P.wood)
    cv.rect(21, 0, 3, 32, P.wood)
    for y = 3, 29, 6 do cv.rect(9, y, 15, 2, P.woodLight) end
    regTile("ladder", cv, 0x8A5A36)

    cv = canvas(32, 32)
    rand = lcg(1919)
    cv.rect(0, 0, 32, 32, C(0x6E645C))
    cv.dither(0, 0, 32, 32, shade(C(0x6E645C), 0.8), 0.08, rand)
    cv.rect(9, 0, 3, 32, P.wood)
    cv.rect(21, 0, 3, 32, P.wood)
    for y = 3, 29, 6 do cv.rect(9, y, 15, 2, P.woodLight) end
    cv.rect(8, 0, 16, 4, alpha(P.goldLight, 0.85))
    regTile("ladder_up", cv, 0xD9B44A)
end

-- ============================================================
-- ПОСТРОЙКИ И ОБЪЕКТЫ МИРА
-- ============================================================

local function makeBuildings()
    -- Дом игрока 160x128 (5x4 тайла): два яруса, тёмная черепица, сёдзи, норен.
    local cv = canvas(160, 128)
    cv.rect(46, 26, 68, 30, P.plaster)
    cv.rect(46, 26, 68, 2, P.woodDark)
    cv.rect(46, 26, 3, 30, P.wood)
    cv.rect(111, 26, 3, 30, P.wood)
    shojiWindow(cv, 56, 34, 16, 14)
    shojiWindow(cv, 88, 34, 16, 14)
    drawRoof(cv, 80, 4, 64, 122, 24, P.roof, P.roofLight, P.roofDark)
    drawRoof(cv, 80, 56, 118, 156, 22, P.roof, P.roofLight, P.roofDark)
    cv.rect(14, 78, 132, 44, P.wood)
    for x = 14, 145, 6 do cv.rect(x, 78, 1, 44, shade(P.wood, 0.85)) end
    cv.rect(14, 78, 132, 3, alpha(P.ink, 0.35))
    cv.rect(14, 78, 4, 44, P.woodDark)
    cv.rect(142, 78, 4, 44, P.woodDark)
    shojiWindow(cv, 26, 88, 26, 22)
    shojiWindow(cv, 108, 88, 26, 22)
    cv.rect(66, 84, 28, 38, P.woodDark)
    cv.rect(69, 87, 22, 35, C(0x241E1A))
    cv.rect(69, 87, 22, 2, shade(P.wood, 1.1))
    cv.rect(66, 84, 28, 6, P.red)
    cv.rect(73, 84, 1, 6, P.redDark)
    cv.rect(86, 84, 1, 6, P.redDark)
    cv.disc(80, 87, 2, P.white)
    cv.rect(10, 122, 140, 4, P.stoneDark)
    cv.rect(64, 122, 32, 6, P.stone)
    cv.rect(64, 122, 32, 1, P.stoneLight)
    cv.rect(60, 88, 3, 8, P.woodDark)
    cv.disc(61, 98, 3, P.goldLight)
    cv.ring(61, 98, 3, P.woodDark)
    regObj("player_house", cv)

    -- Шесть вариантов домов NPC 96x96 (3x3 тайла).
    local roofCols = { 0x3E4450, 0x4A5568, 0x5A4A3A, 0x3A4A44, 0x5E3A34, 0x2E3A4E }
    local wallCols = { 0xEFE6D0, 0xE8E0D0, 0xE0D4BC, 0xEFE6D0, 0xE8E0D0, 0xE0D4BC }
    for v = 1, 6 do
        cv = canvas(96, 96)
        local rc = C(roofCols[v])
        drawRoof(cv, 48, 4, 48, 92, 30, rc, shade(rc, 1.35), shade(rc, 0.7))
        local wall = C(wallCols[v])
        cv.rect(6, 34, 84, 54, wall)
        cv.rect(6, 34, 84, 2, alpha(P.ink, 0.3))
        cv.rect(6, 34, 4, 54, P.wood)
        cv.rect(86, 34, 4, 54, P.wood)
        cv.rect(6, 58, 84, 3, P.wood)
        cv.rect(40, 62, 20, 26, P.woodDark)
        cv.rect(43, 65, 14, 23, C(0x241E1A))
        cv.rect(43, 65, 14, 2, shade(P.wood, 1.1))
        shojiWindow(cv, 14, 42, 18, 14)
        shojiWindow(cv, 66, 42, 16, 14)
        cv.rect(4, 88, 88, 8, P.stoneDark)
        cv.rect(4, 88, 88, 1, P.stone)
        regObj("house_" .. v, cv)
    end

    -- Четыре лавки торговой улицы 128x96 (4x3 тайла) со своим норен.
    local shops = {
        { name = "shop_haru", noren = C(0x4E8E3A), roof = C(0x3A4A44), motif = "leaf" },
        { name = "shop_tetsu", noren = C(0x274060), roof = C(0x2E3A4E), motif = "hammer" },
        { name = "shop_itiban", noren = C(0xB03A3A), roof = C(0x5E3A34), motif = "fish" },
        { name = "shop_kenji", noren = C(0xA8764A), roof = C(0x5A4A3A), motif = "saw" }
    }
    for s = 1, 4 do
        local def = shops[s]
        cv = canvas(128, 96)
        drawRoof(cv, 64, 4, 64, 124, 26, def.roof, shade(def.roof, 1.35), shade(def.roof, 0.7))
        cv.rect(8, 30, 112, 58, P.plaster)
        cv.rect(8, 30, 112, 2, alpha(P.ink, 0.3))
        cv.rect(8, 30, 4, 58, P.wood)
        cv.rect(116, 30, 4, 58, P.wood)
        cv.rect(8, 58, 112, 3, P.wood)
        cv.rect(16, 52, 56, 36, C(0x241E1A))
        cv.rect(16, 72, 56, 6, P.woodLight)
        cv.rect(16, 72, 56, 1, shade(P.woodLight, 1.2))
        cv.rect(20, 64, 8, 8, P.wood)
        cv.rect(30, 66, 7, 6, shade(P.wood, 1.1))
        cv.rect(58, 63, 9, 9, P.woodDark)
        cv.rect(14, 44, 60, 12, def.noren)
        for x = 26, 70, 12 do cv.rect(x, 44, 1, 12, shade(def.noren, 0.7)) end
        cv.rect(14, 44, 60, 1, shade(def.noren, 1.25))
        if def.motif == "leaf" then
            cv.disc(44, 50, 3, P.white)
            cv.line(44, 47, 44, 53, def.noren)
        elseif def.motif == "hammer" then
            cv.rect(40, 47, 8, 3, P.white)
            cv.rect(43, 50, 2, 4, P.white)
        elseif def.motif == "fish" then
            cv.ellipse(44, 50, 5, 2, P.white)
            cv.line(49, 50, 52, 47, P.white)
            cv.line(49, 50, 52, 53, P.white)
            cv.px(41, 49, def.noren)
        else
            cv.rect(39, 48, 10, 2, P.white)
            for x = 39, 48, 2 do cv.px(x, 51, P.white) end
        end
        cv.rect(82, 38, 34, 18, P.paper)
        cv.frame(82, 38, 34, 18, P.woodDark)
        cv.line(88, 44, 100, 44, P.ink)
        cv.line(90, 49, 108, 49, P.ink)
        cv.rect(86, 60, 24, 28, P.woodDark)
        cv.rect(89, 63, 18, 25, C(0x241E1A))
        cv.rect(6, 88, 116, 8, P.stoneDark)
        cv.rect(6, 88, 116, 1, P.stone)
        regObj(def.name, cv)
    end

    -- Красные тории 96x96 (3x3 тайла), как на референсе.
    cv = canvas(96, 96)
    cv.rect(2, 4, 92, 8, P.roofDark)
    cv.rect(2, 4, 92, 2, P.roof)
    cv.rect(0, 2, 5, 4, P.roofDark)
    cv.rect(91, 2, 5, 4, P.roofDark)
    cv.rect(6, 12, 84, 6, P.vermilion)
    cv.rect(6, 17, 84, 1, P.redDark)
    cv.rect(10, 30, 76, 7, P.vermilion)
    cv.rect(10, 36, 76, 1, P.redDark)
    cv.rect(44, 18, 8, 12, P.vermilion)
    cv.rect(14, 12, 12, 80, P.vermilion)
    cv.rect(22, 12, 4, 80, shade(P.vermilion, 0.8))
    cv.rect(70, 12, 12, 80, P.vermilion)
    cv.rect(78, 12, 4, 80, shade(P.vermilion, 0.8))
    cv.rect(12, 84, 16, 8, P.roofDark)
    cv.rect(68, 84, 16, 8, P.roofDark)
    regObj("torii", cv)

    -- Колодец 32x64.
    cv = canvas(32, 64)
    drawRoof(cv, 16, 4, 10, 30, 10, P.roof, P.roofLight, P.roofDark)
    cv.rect(4, 14, 3, 28, P.wood)
    cv.rect(25, 14, 3, 28, P.wood)
    cv.line(16, 14, 16, 36, P.woodDark)
    cv.rect(13, 34, 6, 6, P.woodDark)
    cv.rect(14, 35, 4, 4, P.wood)
    cv.ellipse(16, 48, 14, 10, P.stoneDark)
    cv.ellipse(16, 46, 12, 8, P.stone)
    cv.ellipse(16, 46, 8, 5, C(0x2E5E9E))
    cv.ellipse(14, 44, 3, 2, C(0x5E9AD6))
    cv.rect(2, 56, 28, 6, P.stoneDark)
    cv.rect(2, 56, 28, 1, P.stone)
    regObj("well", cv)

    -- Ящик отгрузки 32x32.
    cv = canvas(32, 32)
    cv.rect(2, 8, 28, 22, P.wood)
    for y = 12, 28, 5 do cv.rect(2, y, 28, 1, P.woodDark) end
    cv.rect(2, 8, 28, 2, P.woodLight)
    cv.rect(0, 2, 32, 7, shade(P.wood, 1.1))
    cv.rect(0, 2, 32, 1, P.woodLight)
    cv.rect(0, 8, 32, 1, P.woodDark)
    cv.rect(2, 2, 2, 7, P.woodDark)
    cv.rect(28, 2, 2, 7, P.woodDark)
    cv.rect(10, 14, 12, 9, P.paper)
    cv.frame(10, 14, 12, 9, P.woodDark)
    cv.disc(16, 18, 2, P.red)
    cv.rect(2, 26, 3, 4, P.steelDark)
    cv.rect(27, 26, 3, 4, P.steelDark)
    regObj("bin", cv)

    -- Доска объявлений 64x64.
    cv = canvas(64, 64)
    cv.rect(4, 2, 56, 6, P.roofDark)
    cv.rect(4, 2, 56, 1, P.roofLight)
    cv.rect(6, 8, 5, 52, P.woodDark)
    cv.rect(53, 8, 5, 52, P.woodDark)
    cv.rect(2, 8, 60, 36, P.wood)
    cv.frame(2, 8, 60, 36, P.woodDark)
    cv.rect(5, 11, 54, 30, shade(P.wood, 1.1))
    cv.rect(9, 15, 13, 16, P.white)
    cv.rect(26, 13, 13, 18, P.paper)
    cv.rect(43, 16, 12, 14, P.white)
    cv.line(11, 19, 19, 19, P.ink)
    cv.line(11, 23, 18, 23, P.ink)
    cv.line(28, 18, 36, 18, P.ink)
    cv.line(28, 22, 37, 22, P.ink)
    cv.line(28, 26, 34, 26, P.ink)
    cv.line(45, 20, 52, 20, P.ink)
    cv.line(45, 24, 51, 24, P.ink)
    cv.px(15, 15, P.red)
    cv.px(32, 13, P.red)
    cv.px(48, 16, P.red)
    regObj("board", cv)

    -- Наковальня кузницы 32x32.
    cv = canvas(32, 32)
    cv.rect(8, 22, 16, 8, P.woodDark)
    cv.rect(8, 22, 16, 2, P.wood)
    cv.rect(6, 10, 20, 6, C(0x4A4E56))
    cv.rect(6, 10, 20, 1, C(0x7E848E))
    cv.line(6, 12, 1, 11, C(0x4A4E56))
    cv.line(6, 14, 2, 14, C(0x4A4E56))
    cv.rect(12, 16, 8, 4, C(0x3A3E46))
    cv.rect(8, 20, 16, 3, C(0x4A4E56))
    regObj("anvil", cv)

    -- Фонари 16x32: зелёный (лавка «Хару») и красный (трактир «Итибан»).
    local lanternCols = { green = C(0x4E9A3A), red = C(0xC8402E) }
    for name, col in pairs(lanternCols) do
        cv = canvas(16, 32)
        cv.line(8, 0, 8, 3, P.woodDark)
        cv.rect(5, 3, 6, 2, P.roofDark)
        cv.ellipse(8, 14, 6, 9, col)
        cv.ellipse(6, 11, 2, 4, shade(col, 1.35))
        for x = 4, 12, 3 do cv.line(x, 6, x, 22, shade(col, 0.75)) end
        cv.rect(6, 9, 4, 1, P.white)
        cv.rect(7, 12, 2, 5, P.white)
        cv.rect(5, 23, 6, 2, P.roofDark)
        cv.rect(7, 25, 2, 4, P.gold)
        regObj("lantern_" .. name, cv)
    end

    -- Вход в шахту 96x64 (3x2 тайла).
    cv = canvas(96, 64)
    cv.ellipse(48, 42, 46, 24, P.stoneDark)
    cv.ellipse(30, 34, 18, 12, P.stone)
    cv.ellipse(68, 36, 16, 11, shade(P.stone, 0.92))
    cv.ellipse(48, 26, 20, 10, P.stoneLight)
    cv.disc(48, 30, 15, C(0x1A1614))
    cv.rect(33, 30, 30, 30, C(0x1A1614))
    cv.rect(30, 18, 5, 42, P.wood)
    cv.rect(61, 18, 5, 42, P.wood)
    cv.rect(27, 14, 42, 6, P.woodDark)
    cv.rect(27, 14, 42, 1, P.woodLight)
    cv.rect(70, 20, 3, 8, P.woodDark)
    cv.disc(71, 30, 3, P.goldLight)
    cv.ring(71, 30, 3, P.woodDark)
    cv.line(40, 58, 40, 63, P.steelDark)
    cv.line(56, 58, 56, 63, P.steelDark)
    cv.line(14, 40, 22, 46, shade(P.stoneDark, 0.75))
    cv.line(76, 42, 84, 48, shade(P.stoneDark, 0.75))
    regObj("mine_gate", cv)

    -- Указатель 32x64 и табличка «участок продаётся» 32x64.
    cv = canvas(32, 64)
    cv.rect(14, 24, 4, 38, P.wood)
    cv.rect(14, 24, 1, 38, P.woodLight)
    cv.rect(2, 8, 28, 22, P.woodLight)
    cv.frame(2, 8, 28, 22, P.woodDark)
    cv.rect(5, 11, 22, 16, P.paper)
    regObj("sign", cv)

    cv = canvas(32, 64)
    cv.rect(14, 24, 4, 38, P.wood)
    cv.rect(2, 8, 28, 22, P.woodLight)
    cv.frame(2, 8, 28, 22, P.woodDark)
    cv.rect(5, 11, 22, 16, P.paper)
    cv.disc(16, 18, 4, P.red)
    cv.rect(14, 16, 4, 1, P.white)
    cv.rect(15, 17, 2, 4, P.white)
    regObj("lot_sign", cv)

    -- Малый храм хокора 32x48 и каменный фонарь торо 32x48, статуя дзидзо 24x32.
    cv = canvas(32, 48)
    drawRoof(cv, 16, 4, 14, 30, 10, P.roof, P.roofLight, P.roofDark)
    cv.rect(6, 16, 20, 24, P.wood)
    cv.rect(6, 16, 20, 2, P.woodDark)
    cv.rect(10, 21, 12, 4, C(0x241E1A))
    cv.rect(12, 30, 8, 6, P.woodDark)
    cv.px(15, 27, P.gold)
    cv.px(17, 27, P.gold)
    cv.rect(4, 40, 24, 6, P.stoneDark)
    cv.rect(4, 40, 24, 1, P.stone)
    regObj("shrine", cv)

    cv = canvas(32, 48)
    cv.rect(8, 40, 16, 6, P.stoneDark)
    cv.rect(13, 26, 6, 14, P.stone)
    cv.rect(9, 16, 14, 10, P.stone)
    cv.rect(12, 18, 8, 6, alpha(P.goldLight, 0.9))
    cv.rect(6, 12, 20, 4, P.stoneDark)
    cv.rect(10, 8, 12, 4, P.stone)
    cv.disc(16, 6, 3, P.stone)
    cv.rect(9, 16, 14, 1, P.stoneLight)
    regObj("stone_lantern", cv)

    cv = canvas(24, 32)
    cv.disc(12, 10, 7, P.stone)
    cv.disc(10, 8, 3, P.stoneLight)
    cv.rect(6, 14, 12, 14, P.stone)
    cv.rect(6, 14, 12, 1, P.stoneLight)
    cv.rect(8, 14, 8, 5, P.red)
    cv.line(9, 9, 11, 9, P.ink)
    cv.line(13, 9, 15, 9, P.ink)
    cv.px(12, 12, shade(P.stone, 0.8))
    cv.rect(4, 28, 16, 4, P.stoneDark)
    regObj("jizo", cv)

    -- Курятник 96x64 (3x2 тайла).
    cv = canvas(96, 64)
    drawRoof(cv, 36, 4, 30, 64, 18, C(0x5A4A3A), C(0x7A6450), C(0x3E3228))
    cv.rect(8, 22, 56, 36, P.wood)
    for x = 8, 63, 7 do cv.rect(x, 22, 1, 36, shade(P.wood, 0.85)) end
    cv.rect(8, 22, 56, 2, alpha(P.ink, 0.3))
    cv.rect(24, 36, 16, 22, C(0x241E1A))
    cv.rect(24, 36, 16, 2, P.woodDark)
    cv.line(40, 58, 70, 62, P.woodLight)
    cv.line(40, 55, 70, 59, P.wood)
    cv.rect(46, 44, 12, 8, C(0xE8D9A0))
    cv.disc(31, 48, 3, P.white)
    cv.px(33, 46, P.red)
    cv.rect(6, 58, 60, 4, P.woodDark)
    regObj("coop", cv)

    -- Строительный каркас дома 96x96 (стадия стройки у плотника).
    cv = canvas(96, 96)
    cv.rect(8, 20, 5, 70, P.wood)
    cv.rect(83, 20, 5, 70, P.wood)
    cv.rect(8, 20, 80, 4, P.wood)
    cv.rect(8, 50, 80, 4, P.woodLight)
    cv.line(13, 24, 83, 50, alpha(P.wood, 0.7))
    cv.line(83, 24, 13, 50, alpha(P.wood, 0.7))
    for x = 12, 84, 6 do
        local y = 8 + floor(abs(x - 48) / 4)
        cv.rect(x, y, 3, 2, alpha(P.woodDark, 0.75))
    end
    cv.rect(20, 82, 24, 5, P.woodLight)
    cv.rect(22, 77, 20, 5, P.wood)
    cv.rect(52, 84, 18, 4, P.woodLight)
    cv.rect(10, 90, 76, 4, P.stoneDark)
    regObj("house_frame", cv)

    -- Пугало 32x64 и камни онсэна 32x32.
    cv = canvas(32, 64)
    cv.rect(14, 22, 4, 40, P.wood)
    cv.rect(4, 26, 24, 3, P.wood)
    cv.rect(10, 24, 12, 14, C(0x8E4A78))
    cv.rect(12, 28, 3, 3, C(0xC9A23A))
    cv.disc(16, 15, 6, C(0xE8D9A0))
    cv.px(13, 14, P.ink)
    cv.px(19, 14, P.ink)
    cv.line(14, 18, 18, 18, shade(C(0xE8D9A0), 0.7))
    cv.ellipse(16, 9, 9, 3, C(0xD9B86A))
    cv.ellipse(16, 8, 5, 2, C(0xE8CE8A))
    cv.px(4, 29, C(0xE8D9A0))
    cv.px(27, 29, C(0xE8D9A0))
    regObj("scarecrow", cv)

    cv = canvas(32, 32)
    cv.disc(8, 22, 7, P.stoneDark)
    cv.disc(7, 20, 5, P.stone)
    cv.disc(22, 24, 6, P.stoneDark)
    cv.disc(21, 22, 4, P.stoneLight)
    cv.disc(16, 14, 5, P.stone)
    cv.disc(15, 12, 3, P.stoneLight)
    regObj("onsen_rocks", cv)
end

local function makeNature()
    -- Сакура 64x96 (2x3 тайла).
    local cv = canvas(64, 96)
    cv.rect(28, 58, 8, 34, P.woodDark)
    cv.rect(28, 58, 2, 34, shade(P.woodDark, 1.25))
    cv.line(30, 62, 18, 48, P.woodDark)
    cv.line(34, 60, 46, 46, P.woodDark)
    cv.rect(24, 90, 16, 4, shade(P.woodDark, 0.8))
    canopy(cv, 32, 26, 20, P.sakura, P.sakuraDark, P.sakuraLight)
    canopy(cv, 16, 38, 13, P.sakura, P.sakuraDark, P.sakuraLight)
    canopy(cv, 48, 38, 13, P.sakura, P.sakuraDark, P.sakuraLight)
    canopy(cv, 32, 44, 15, P.sakura, P.sakuraDark, P.sakuraLight)
    local rand = lcg(2121)
    for i = 1, 14 do
        cv.px(8 + floor(rand() * 48), 10 + floor(rand() * 44), P.white)
    end
    cv.px(20, 66, alpha(P.sakura, 0.8))
    cv.px(44, 72, alpha(P.sakura, 0.8))
    regObj("tree_sakura", cv)

    -- Сосна 64x96.
    cv = canvas(64, 96)
    cv.rect(28, 62, 8, 30, P.woodDark)
    cv.rect(28, 62, 2, 30, shade(P.woodDark, 1.25))
    cv.rect(24, 90, 16, 4, shade(P.woodDark, 0.8))
    for tier = 2, 0, -1 do
        local cy = 14 + tier * 17
        local halfW = 11 + tier * 6
        for i = 0, 16 do
            w = floor(halfW * i / 16)
            cv.rect(32 - w, cy + i, 2 * w + 1, 1, P.leafDark)
            if i > 2 then
                local wi = floor((halfW - 4) * i / 16)
                cv.rect(32 - wi, cy + i, 2 * wi + 1, 1, P.leaf)
            end
        end
        cv.rect(32 - 2, cy, 4, 2, P.leafLight)
    end
    regObj("tree_pine", cv)

    -- Клён момидзи 64x96.
    cv = canvas(64, 96)
    cv.rect(28, 58, 8, 34, P.woodDark)
    cv.rect(28, 58, 2, 34, shade(P.woodDark, 1.25))
    cv.line(30, 62, 18, 48, P.woodDark)
    cv.line(34, 60, 46, 46, P.woodDark)
    cv.rect(24, 90, 16, 4, shade(P.woodDark, 0.8))
    canopy(cv, 32, 26, 19, C(0xD9702E), C(0xA84A1E), C(0xE89A4E))
    canopy(cv, 17, 38, 12, C(0xD9702E), C(0xA84A1E), C(0xE89A4E))
    canopy(cv, 47, 38, 12, C(0xD9702E), C(0xA84A1E), C(0xE89A4E))
    canopy(cv, 32, 44, 14, C(0xC05A2E), C(0x8E3A1E), C(0xE89A4E))
    rand = lcg(2222)
    for i = 1, 10 do
        cv.px(10 + floor(rand() * 44), 12 + floor(rand() * 40), C(0xF2C96A))
    end
    regObj("tree_maple", cv)

    -- Бамбук 32x64 (1x2 тайла).
    cv = canvas(32, 64)
    local bamboo = C(0x7EB84E)
    local bambooDark = C(0x5E9436)
    for _, x in ipairs({ 5, 14, 23 }) do
        cv.rect(x, 4, 4, 56, bamboo)
        cv.rect(x, 4, 1, 56, shade(bamboo, 1.2))
        for y = 12, 56, 10 do cv.rect(x, y, 4, 1, bambooDark) end
        cv.line(x + 2, 6, x - 3, 2, P.leafLight)
        cv.line(x + 2, 8, x + 7, 4, P.leafLight)
    end
    cv.rect(2, 58, 28, 4, P.grassDark)
    regObj("bamboo", cv)

    -- Пень, куст, дикие цветы, трава, камень, шиитаке, травы.
    cv = canvas(32, 32)
    cv.ellipse(16, 22, 12, 8, P.woodDark)
    cv.ellipse(16, 18, 12, 7, P.wood)
    cv.ellipse(16, 18, 8, 4, shade(P.wood, 1.2))
    cv.ellipse(16, 18, 4, 2, shade(P.wood, 0.85))
    cv.rect(4, 22, 24, 4, P.woodDark)
    regObj("stump", cv)

    cv = canvas(32, 32)
    canopy(cv, 16, 20, 10, P.leaf, P.leafDark, P.leafLight)
    canopy(cv, 8, 24, 6, P.leaf, P.leafDark, P.leafLight)
    canopy(cv, 24, 24, 6, P.leaf, P.leafDark, P.leafLight)
    cv.px(12, 18, P.red)
    cv.px(20, 22, P.red)
    cv.px(16, 24, P.red)
    regObj("bush", cv)

    local flowerCols = { C(0xF7F3E6), C(0xF2A8C0), C(0x6FA8C9) }
    for v = 1, 3 do
        cv = canvas(16, 16)
        cv.line(8, 14, 8, 8, P.leafDark)
        cv.line(8, 11, 5, 9, P.leaf)
        cv.disc(8, 6, 3, flowerCols[v])
        cv.disc(8, 6, 1, P.gold)
        regObj("flower_" .. v, cv)
    end

    cv = canvas(16, 16)
    cv.line(4, 14, 3, 8, P.grassDark)
    cv.line(8, 14, 8, 6, P.grassDark)
    cv.line(12, 14, 13, 8, P.grassDark)
    cv.line(6, 14, 6, 9, P.grassLight)
    cv.line(10, 14, 10, 9, P.grassLight)
    regObj("grass_tuft", cv)

    cv = canvas(32, 32)
    paintRock(cv, nil, false)
    regObj("rock_small", cv)

    cv = canvas(32, 32)
    cv.rect(2, 20, 28, 8, P.woodDark)
    cv.rect(2, 20, 28, 2, P.wood)
    cv.ellipse(4, 24, 2, 4, shade(P.wood, 1.15))
    for _, x in ipairs({ 9, 17, 24 }) do
        cv.rect(x, 14, 3, 6, C(0xE8DCC8))
        cv.ellipse(x + 1, 13, 5, 3, C(0x8A5A3A))
        cv.ellipse(x, 12, 2, 1, C(0xA8764A))
    end
    regObj("shiitake", cv)

    cv = canvas(16, 16)
    cv.line(8, 14, 8, 6, P.leafDark)
    cv.line(8, 10, 4, 7, P.leafLight)
    cv.line(8, 10, 12, 7, P.leafLight)
    cv.line(8, 7, 5, 4, P.leafLight)
    cv.line(8, 7, 11, 4, P.leafLight)
    cv.px(8, 4, P.white)
    regObj("herb", cv)

    cv = canvas(32, 32)
    cv.ellipse(16, 18, 13, 9, C(0x3E8E4E))
    cv.ellipse(16, 17, 11, 7, C(0x4E9A5A))
    cv.line(16, 18, 27, 14, C(0x3E8E4E))
    cv.line(16, 18, 8, 22, shade(C(0x4E9A5A), 1.2))
    regObj("lotus_pad", cv)

    cv = canvas(32, 32)
    cv.ellipse(16, 22, 12, 7, C(0x3E8E4E))
    cv.ellipse(16, 21, 10, 5, C(0x4E9A5A))
    cv.disc(12, 12, 3, P.sakura)
    cv.disc(20, 12, 3, P.sakura)
    cv.disc(16, 9, 3, P.sakuraLight)
    cv.disc(16, 14, 3, P.sakuraLight)
    cv.disc(16, 12, 2, P.gold)
    regObj("lotus_flower", cv)

    -- Заборы.
    cv = canvas(32, 32)
    cv.rect(0, 10, 32, 3, P.wood)
    cv.rect(0, 20, 32, 3, P.wood)
    cv.rect(0, 10, 32, 1, P.woodLight)
    cv.rect(0, 20, 32, 1, P.woodLight)
    cv.rect(2, 4, 4, 24, P.woodDark)
    cv.rect(26, 4, 4, 24, P.woodDark)
    cv.rect(2, 4, 4, 1, P.wood)
    cv.rect(26, 4, 4, 1, P.wood)
    regObj("fence_h", cv)

    cv = canvas(32, 32)
    cv.rect(10, 0, 3, 32, P.wood)
    cv.rect(20, 0, 3, 32, P.wood)
    cv.rect(10, 0, 1, 32, P.woodLight)
    cv.rect(20, 0, 1, 32, P.woodLight)
    cv.rect(4, 2, 24, 4, P.woodDark)
    cv.rect(4, 26, 24, 4, P.woodDark)
    regObj("fence_v", cv)

    -- Руды и кристаллы 32x32 для шахты.
    cv = canvas(32, 32); paintRock(cv, nil, false); regObj("ore_stone", cv)
    cv = canvas(32, 32); paintRock(cv, C(0x2E2A28), false); regObj("ore_coal", cv)
    cv = canvas(32, 32); paintRock(cv, C(0xC87A3A), false); regObj("ore_copper", cv)
    cv = canvas(32, 32); paintRock(cv, C(0x8E9AA8), false); regObj("ore_iron", cv)
    cv = canvas(32, 32); paintRock(cv, C(0xE8C85A), true); regObj("ore_gold", cv)
    cv = canvas(32, 32); paintRock(cv, C(0x4EAE7A), true); regObj("ore_jade", cv)

    cv = canvas(32, 32)
    cv.ellipse(16, 26, 12, 5, shade(P.stoneDark, 0.9))
    diamond(cv, 10, 18, 6, C(0x7ED8E8))
    diamond(cv, 20, 14, 8, C(0x9EE8F2))
    diamond(cv, 26, 20, 5, C(0x5EC8DC))
    cv.line(20, 7, 20, 14, P.white)
    cv.line(10, 13, 10, 18, alpha(P.white, 0.7))
    cv.px(24, 22, P.white)
    regObj("ore_crystal", cv)
end

local function makeInterior()
    local cv = canvas(32, 64)
    cv.rect(3, 6, 26, 54, C(0xE8E0D0))
    cv.frame(3, 6, 26, 54, C(0xC9BFA8))
    cv.rect(6, 9, 20, 11, P.red)
    cv.rect(6, 9, 20, 2, shade(P.red, 1.25))
    cv.rect(5, 24, 22, 32, C(0x3A5A8C))
    cv.rect(5, 24, 22, 2, shade(C(0x3A5A8C), 1.3))
    cv.px(10, 32, P.sakuraLight)
    cv.px(20, 40, P.sakuraLight)
    cv.px(14, 48, P.sakuraLight)
    cv.line(5, 38, 26, 38, shade(C(0x3A5A8C), 0.8))
    regObj("futon", cv)

    cv = canvas(32, 32)
    cv.rect(2, 8, 28, 20, P.wood)
    cv.rect(2, 8, 28, 3, P.woodLight)
    cv.rect(2, 16, 28, 2, P.woodDark)
    cv.rect(6, 8, 3, 20, P.steelDark)
    cv.rect(23, 8, 3, 20, P.steelDark)
    cv.rect(13, 14, 6, 7, P.gold)
    cv.rect(15, 17, 2, 3, P.woodDark)
    regObj("chest", cv)

    cv = canvas(64, 32)
    cv.rect(2, 10, 60, 18, P.wood)
    cv.rect(2, 10, 60, 3, P.woodLight)
    cv.rect(2, 26, 60, 2, P.woodDark)
    cv.disc(18, 14, 7, P.stoneDark)
    cv.disc(18, 13, 5, C(0x4A4E56))
    cv.disc(18, 12, 3, C(0x2E2A28))
    cv.px(17, 13, C(0xE87A2E))
    cv.px(19, 12, C(0xF2C96A))
    cv.disc(44, 14, 7, P.stoneDark)
    cv.ellipse(44, 12, 6, 4, C(0x7E848E))
    cv.ellipse(44, 11, 4, 2, C(0xB8BCC4))
    cv.rect(52, 6, 3, 8, P.woodDark)
    regObj("stove", cv)

    cv = canvas(64, 32)
    cv.rect(4, 8, 56, 12, P.woodLight)
    cv.rect(4, 8, 56, 2, shade(P.woodLight, 1.2))
    cv.rect(4, 18, 56, 2, P.woodDark)
    cv.rect(8, 20, 4, 8, P.woodDark)
    cv.rect(52, 20, 4, 8, P.woodDark)
    cv.ellipse(30, 10, 5, 3, C(0x4E8E3A))
    cv.rect(28, 5, 4, 3, C(0x4E8E3A))
    cv.disc(42, 11, 2, P.white)
    cv.disc(48, 12, 2, P.white)
    regObj("table", cv)

    cv = canvas(32, 64)
    cv.rect(2, 2, 28, 60, P.woodDark)
    cv.rect(5, 5, 22, 54, P.white)
    for x = 9, 26, 6 do cv.rect(x, 5, 1, 54, C(0xC9BFA8)) end
    for y = 11, 58, 8 do cv.rect(5, y, 22, 1, C(0xC9BFA8)) end
    cv.rect(24, 30, 3, 6, P.woodDark)
    regObj("shoji", cv)

    cv = canvas(16, 32)
    cv.rect(3, 4, 10, 22, P.woodDark)
    cv.rect(5, 6, 6, 18, alpha(P.goldLight, 0.95))
    cv.rect(7, 12, 2, 5, C(0xE87A2E))
    cv.rect(2, 26, 12, 3, P.woodDark)
    cv.rect(6, 2, 4, 2, P.woodDark)
    regObj("lamp_andon", cv)

    cv = canvas(16, 24)
    cv.rect(4, 14, 8, 8, C(0xB05A3A))
    cv.rect(3, 14, 10, 2, C(0xC87A4A))
    cv.line(8, 14, 8, 6, P.leafDark)
    cv.line(8, 10, 4, 6, P.leaf)
    cv.line(8, 10, 12, 6, P.leaf)
    cv.disc(8, 5, 2, P.leafLight)
    regObj("plant_pot", cv)

    cv = canvas(24, 40)
    cv.rect(2, 2, 20, 3, P.woodDark)
    cv.rect(4, 5, 16, 30, P.paper)
    cv.rect(2, 35, 20, 3, P.woodDark)
    cv.line(10, 10, 14, 16, P.ink)
    cv.line(14, 16, 9, 22, P.ink)
    cv.line(9, 22, 15, 28, P.ink)
    cv.rect(14, 29, 4, 4, P.red)
    regObj("scroll_hanging", cv)
end

-- ============================================================
-- ЖИВНОСТЬ И АНИМИРОВАННЫЕ ОБЪЕКТЫ
-- ============================================================

local function makeAnimated()
    local frames = {}
    for f = 1, 2 do
        local cv = canvas(32, 24)
        local body = C(0xD9702E)
        local cream = C(0xF2E8D0)
        local dark = C(0x8E4A1E)
        local s = (f == 1) and 1 or -1
        cv.ellipse(5, 12, 5, 3, body)
        cv.disc(2, 11, 2, cream)
        cv.ellipse(16, 14, 10, 6, body)
        cv.ellipse(14, 17, 6, 3, cream)
        cv.disc(25, 10, 5, body)
        cv.line(23, 5, 22, 2, body)
        cv.line(27, 5, 28, 2, body)
        cv.px(22, 2, dark)
        cv.px(28, 2, dark)
        cv.rect(28, 11, 3, 2, cream)
        cv.px(30, 11, P.ink)
        cv.px(26, 9, P.ink)
        cv.rect(9 + s, 17, 2, 5, dark)
        cv.rect(13 - s, 17, 2, 5, dark)
        cv.rect(19 + s, 17, 2, 5, dark)
        cv.rect(23 - s, 17, 2, 5, dark)
        frames[f] = cv
    end
    regAnim("kitsune", frames, 4)

    frames = {}
    for f = 1, 2 do
        local cv = canvas(32, 24)
        local body = C(0x6B4A32)
        local dark = C(0x4A3424)
        local s = (f == 1) and 1 or -1
        cv.disc(4, 16, 3, dark)
        cv.ellipse(16, 15, 11, 7, body)
        cv.ellipse(14, 18, 7, 3, C(0xD9C8A8))
        cv.disc(25, 11, 5, body)
        cv.rect(23, 9, 6, 3, P.ink)
        cv.px(24, 10, P.white)
        cv.px(27, 10, P.white)
        cv.disc(22, 6, 1, dark)
        cv.disc(28, 6, 1, dark)
        cv.ellipse(25, 3, 3, 2, P.leaf)
        cv.px(29, 12, P.ink)
        cv.rect(9 + s, 19, 2, 4, dark)
        cv.rect(13 - s, 19, 2, 4, dark)
        cv.rect(19 + s, 19, 2, 4, dark)
        cv.rect(23 - s, 19, 2, 4, dark)
        frames[f] = cv
    end
    regAnim("tanuki", frames, 4)

    frames = {}
    for f = 1, 2 do
        local cv = canvas(16, 16)
        local hy = (f == 1) and 6 or 9
        cv.ellipse(7, 10, 5, 4, P.white)
        cv.ellipse(6, 11, 3, 2, C(0xE8E0D0))
        cv.disc(11, hy, 3, P.white)
        cv.px(10, hy - 3, P.red)
        cv.px(11, hy - 3, P.red)
        cv.px(14, hy, C(0xE8A23A))
        cv.px(12, hy - 1, P.ink)
        cv.line(6, 13, 6, 15, C(0xE8A23A))
        cv.line(9, 13, 9, 15, C(0xE8A23A))
        frames[f] = cv
    end
    regAnim("chicken", frames, 4)

    frames = {}
    for f = 1, 2 do
        local cv = canvas(48, 32)
        local black = C(0x2E2A26)
        local s = (f == 1) and 1 or -1
        cv.line(4, 12, 2, 20, black)
        cv.ellipse(22, 16, 18, 9, black)
        cv.disc(16, 14, 5, P.white)
        cv.disc(28, 18, 4, P.white)
        cv.rect(36, 8, 10, 10, black)
        cv.rect(38, 14, 8, 4, C(0xD9A8A0))
        cv.px(37, 7, C(0xE8E0D0))
        cv.px(45, 7, C(0xE8E0D0))
        cv.px(40, 10, P.white)
        cv.rect(10 + s, 22, 3, 8, black)
        cv.rect(16 - s, 22, 3, 8, black)
        cv.rect(26 + s, 22, 3, 8, black)
        cv.rect(32 - s, 22, 3, 8, black)
        frames[f] = cv
    end
    regAnim("cow", frames, 3)

    frames = {}
    for f = 1, 2 do
        local cv = canvas(24, 12)
        local s = (f == 1) and 1 or -1
        cv.ellipse(11, 6, 8, 4, C(0xE87A2E))
        cv.disc(8, 5, 3, P.white)
        cv.disc(14, 7, 2, P.white)
        cv.line(19, 6, 23, 4 + s, C(0xE87A2E))
        cv.line(19, 6, 23, 8 + s, C(0xE87A2E))
        cv.px(5, 5, P.ink)
        frames[f] = cv
    end
    regAnim("koi", frames, 3)

    frames = {}
    for f = 1, 2 do
        local cv = canvas(12, 10)
        local rw = (f == 1) and 3 or 2
        cv.ellipse(3, 4, rw, 3, P.sakura)
        cv.ellipse(9, 4, rw, 3, P.sakura)
        cv.ellipse(3, 4, 1, 1, P.sakuraLight)
        cv.ellipse(9, 4, 1, 1, P.sakuraLight)
        cv.rect(6, 2, 1, 6, P.ink)
        frames[f] = cv
    end
    regAnim("butterfly", frames, 8)

    frames = {}
    for f = 1, 2 do
        local cv = canvas(32, 16)
        local s = (f == 1) and 2 or -2
        cv.ellipse(14, 8, 11, 4, alpha(C(0x1A2E4A), 0.4))
        cv.line(24, 8, 30, 6 + s, alpha(C(0x1A2E4A), 0.35))
        cv.line(24, 8, 30, 10 + s, alpha(C(0x1A2E4A), 0.35))
        cv.ring(14, 8, 12, alpha(P.white, 0.12))
        frames[f] = cv
    end
    regAnim("fish_shadow", frames, 3)

    frames = {}
    for f = 1, 2 do
        local cv = canvas(24, 12)
        local r = (f == 1) and 4 or 7
        cv.ring(12, 6, r, alpha(P.white, 0.6))
        if f == 2 then
            cv.px(4, 2, alpha(P.white, 0.7))
            cv.px(20, 3, alpha(P.white, 0.7))
            cv.px(12, 0, alpha(P.white, 0.7))
        end
        frames[f] = cv
    end
    regAnim("splash", frames, 6)

    frames = {}
    for f = 1, 2 do
        local cv = canvas(16, 32)
        cv.rect(7, 14, 3, 16, P.wood)
        cv.rect(5, 13, 7, 3, P.woodDark)
        local fx = (f == 1) and 8 or 9
        cv.disc(fx, 10, 4, C(0xE87A2E))
        cv.disc(fx, 8, 2, C(0xF2C96A))
        cv.px(fx, 5, alpha(C(0xF2C96A), 0.8))
        cv.px(fx - 1, 11, C(0xC0392B))
        frames[f] = cv
    end
    regAnim("torch", frames, 6)
end

-- ============================================================
-- ЧАСТИЦЫ
-- ============================================================

local function makeParticles()
    local cv = canvas(8, 8)
    cv.ellipse(4, 4, 3, 2, P.sakura)
    cv.px(6, 3, alpha(P.sakura, 0))
    cv.px(2, 3, P.sakuraLight)
    cv.px(5, 5, P.sakuraDark)
    Textures.particles.petal = cv.bake()

    cv = canvas(6, 6)
    cv.ellipse(3, 3, 2, 1, P.sakuraLight)
    cv.px(4, 2, P.sakura)
    Textures.particles.petal_small = cv.bake()

    cv = canvas(8, 6)
    cv.ellipse(4, 3, 3, 2, P.leaf)
    cv.line(1, 3, 7, 3, P.leafDark)
    Textures.particles.leaf = cv.bake()

    cv = canvas(9, 9)
    cv.line(4, 0, 4, 8, alpha(P.white, 0.9))
    cv.line(0, 4, 8, 4, alpha(P.white, 0.9))
    cv.px(4, 4, P.goldLight)
    cv.px(2, 2, alpha(P.goldLight, 0.6))
    cv.px(6, 6, alpha(P.goldLight, 0.6))
    Textures.particles.sparkle = cv.bake()

    cv = canvas(12, 12)
    cv.ring(6, 6, 4, alpha(P.white, 0.35))
    cv.disc(6, 6, 2, alpha(P.white, 0.18))
    Textures.particles.steam = cv.bake()

    cv = canvas(4, 7)
    cv.ellipse(2, 4, 1, 2, C(0x5E9AD6))
    cv.px(1, 3, C(0x9EC8E8))
    cv.px(2, 1, C(0x5E9AD6))
    Textures.particles.drop = cv.bake()

    cv = canvas(8, 8)
    cv.disc(4, 4, 3, alpha(C(0xC9B48A), 0.4))
    cv.disc(3, 3, 1, alpha(C(0xE0D2B4), 0.5))
    Textures.particles.dust = cv.bake()

    cv = canvas(10, 10)
    cv.disc(5, 5, 4, alpha(C(0x8E8A80), 0.35))
    cv.disc(4, 4, 2, alpha(C(0xB0ACA2), 0.3))
    Textures.particles.smoke = cv.bake()

    cv = canvas(6, 6)
    cv.disc(3, 3, 2, alpha(C(0xF2E87A), 0.85))
    cv.px(3, 3, P.white)
    Textures.particles.firefly = cv.bake()

    cv = canvas(24, 10)
    cv.ellipse(12, 5, 10, 3, alpha(P.ink, 0.28))
    Textures.particles.shadow = cv.bake()

    local function glow(hex)
        local g = canvas(32, 32)
        local col = C(hex)
        for y = 0, 31 do
            for x = 0, 31 do
                local d = sqrt((x - 15.5) * (x - 15.5) + (y - 15.5) * (y - 15.5)) / 16
                if d <= 1 then
                    local a = (1 - d) * (1 - d) * 0.55
                    g.px(x, y, { col[1], col[2], col[3], a })
                end
            end
        end
        return g.bake()
    end
    Textures.particles.glow_warm = glow(0xF2C96A)
    Textures.particles.glow_cool = glow(0x7ED8E8)
    Textures.particles.glow_red = glow(0xE87A5A)
end

-- ============================================================
-- ПЕРСОНАЖИ: 4 НАПРАВЛЕНИЯ x 4 КАДРА ХОДЬБЫ
-- ============================================================

local LOFF = { 0, -1, 0, 1 }
local ROFF = { 0, 1, 0, -1 }
local BOB = { 0, -1, 0, -1 }
local TRANS = { 0, 0, 0, 0 }

local function drawChar(cv, ox, oy, pal, dir, f)
    local sx, sy = ox + 8, oy + 4
    local b = BOB[f + 1]
    local lo, ro = LOFF[f + 1], ROFF[f + 1]
    local kim = pal.kim
    local kimS = shade(pal.kim, 0.8)
    local skinS = shade(pal.skin, 0.85)
    local ink = P.ink
    local geta = C(0x8A5A36)

    if pal.style == "long" and dir ~= "right" then
        cv.rect(sx + 2, sy + 2 + b, 2, 11, pal.hair)
        cv.rect(sx + 12, sy + 2 + b, 2, 11, pal.hair)
    end

    if dir == "right" then
        local stride = LOFF[f + 1]
        cv.rect(sx + 6 - stride, sy + 19, 3, 4, shade(pal.legs, 0.8))
        cv.rect(sx + 5 - stride, sy + 23, 4, 2, geta)
        cv.rect(sx + 7 + stride, sy + 19, 3, 4, pal.legs)
        cv.rect(sx + 6 + stride, sy + 23, 4, 2, geta)
        cv.rect(sx + 4, sy + 9 + b, 8, 7, kim)
        cv.rect(sx + 3, sy + 15 + b, 10, 4, kim)
        cv.rect(sx + 3, sy + 18 + b, 10, 1, pal.trim)
        cv.rect(sx + 4, sy + 12 + b, 8, 2, pal.obi)
        cv.rect(sx + 6 - stride, sy + 10 + b, 3, 5, kimS)
        cv.px(sx + 7 - stride, sy + 15 + b, pal.skin)
        cv.rect(sx + 5, sy + 2 + b, 7, 7, pal.skin)
        cv.rect(sx + 4, sy + 0 + b, 8, 3, pal.hair)
        cv.rect(sx + 4, sy + 2 + b, 3, 6, pal.hair)
        if pal.style == "long" then cv.rect(sx + 3, sy + 2 + b, 2, 10, pal.hair) end
        if pal.style == "bun" then cv.disc(sx + 6, sy - 1 + b, 2, pal.hair) end
        if pal.style == "topknot" then cv.rect(sx + 7, sy - 2 + b, 2, 2, pal.hair) end
        cv.px(sx + 10, sy + 5 + b, ink)
        cv.px(sx + 12, sy + 6 + b, skinS)
        cv.px(sx + 11, sy + 7 + b, skinS)
        cv.rect(sx + 7, sy + 8 + b, 2, 1, pal.skin)
    else
        cv.rect(sx + 3, sy + 19, 3, 4 + lo, pal.legs)
        cv.rect(sx + 2, sy + 23 + lo, 4, 2, geta)
        cv.rect(sx + 9, sy + 19, 3, 4 + ro, pal.legs)
        cv.rect(sx + 9, sy + 23 + ro, 4, 2, geta)
        cv.rect(sx + 2, sy + 9 + b, 12, 2, kim)
        cv.rect(sx + 3, sy + 10 + b, 10, 7, kim)
        cv.rect(sx + 1, sy + 16 + b, 14, 3, kim)
        cv.rect(sx + 1, sy + 18 + b, 14, 1, pal.trim)
        cv.rect(sx + 3, sy + 12 + b, 10, 2, pal.obi)
        cv.rect(sx + 0, sy + 10 + b + ro, 3, 5, kimS)
        cv.rect(sx + 13, sy + 10 + b + lo, 3, 5, kimS)
        cv.px(sx + 1, sy + 15 + b + ro, pal.skin)
        cv.px(sx + 14, sy + 15 + b + lo, pal.skin)
        cv.rect(sx + 7, sy + 8 + b, 2, 1, pal.skin)
        if dir == "down" then
            cv.rect(sx + 4, sy + 2 + b, 8, 7, pal.skin)
            cv.px(sx + 4, sy + 2 + b, TRANS)
            cv.px(sx + 11, sy + 2 + b, TRANS)
            cv.rect(sx + 3, sy + 0 + b, 10, 3, pal.hair)
            cv.rect(sx + 3, sy + 2 + b, 1, 4, pal.hair)
            cv.rect(sx + 12, sy + 2 + b, 1, 4, pal.hair)
            cv.px(sx + 6, sy + 5 + b, ink)
            cv.px(sx + 10, sy + 5 + b, ink)
            cv.px(sx + 5, sy + 6 + b, alpha(P.sakura, 0.5))
            cv.px(sx + 11, sy + 6 + b, alpha(P.sakura, 0.5))
            cv.px(sx + 8, sy + 7 + b, skinS)
            cv.line(sx + 6, sy + 9 + b, sx + 8, sy + 12 + b, pal.trim)
            cv.line(sx + 10, sy + 9 + b, sx + 8, sy + 12 + b, pal.trim)
        else
            cv.rect(sx + 4, sy + 2 + b, 8, 7, pal.hair)
            cv.rect(sx + 4, sy + 8 + b, 8, 1, shade(pal.hair, 0.8))
            cv.rect(sx + 3, sy + 0 + b, 10, 3, pal.hair)
            cv.rect(sx + 5, sy + 10 + b, 6, 2, pal.obi)
            cv.rect(sx + 6, sy + 9 + b, 4, 1, pal.trim)
        end
        if pal.style == "bun" then cv.disc(sx + 8, sy - 1 + b, 2, pal.hair) end
        if pal.style == "topknot" then cv.rect(sx + 7, sy - 2 + b, 3, 2, pal.hair) end
    end

    if pal.hat == "band" then
        cv.rect(sx + 3, sy + 2 + b, 10, 1, pal.bandColor)
        cv.px(sx + 12, sy + 3 + b, pal.bandColor)
    elseif pal.hat == "kasa" then
        cv.ellipse(sx + 8, sy + 1 + b, 8, 3, C(0xD9B86A))
        cv.ellipse(sx + 8, sy + 0 + b, 5, 2, C(0xE8CE8A))
        cv.rect(sx + 0, sy + 3 + b, 16, 1, C(0xA8842E))
        cv.px(sx + 8, sy - 2 + b, C(0xA8842E))
    end
end

-- Лист 128x128: ряды down/left/right/up, столбцы — 4 кадра ходьбы.
local function buildSheet(pal)
    local sheet = canvas(128, 128)
    for f = 0, 3 do
        drawChar(sheet, f * 32, 0, pal, "down", f)
        drawChar(sheet, f * 32, 96, pal, "up", f)
        local tmp = canvas(32, 32)
        drawChar(tmp, 0, 0, pal, "right", f)
        sheet.blit(tmp, f * 32, 64)
        sheet.blitFlipX(tmp, f * 32, 32)
    end
    local img = sheet.bake()
    local quads = {}
    for d = 1, 4 do
        quads[d] = {}
        for f = 1, 4 do
            quads[d][f] = lg.newQuad((f - 1) * 32, (d - 1) * 32, 32, 32, 128, 128)
        end
    end
    return { sheet = img, quads = quads, palette = pal }
end

local KIMONO_COLS = {
    0x3A5A8C, 0xE88FA8, 0x7A9A4E, 0xD9702E, 0x8E4A78, 0x3E8A7A,
    0xC9A23A, 0x5A6472, 0xB03A3A, 0x6FA8C9, 0x5E7A3A, 0x9A86C0
}
local TRIM_COLS = { 0xF2E8D0, 0xF5F5F0, 0xD9B44A, 0x2E2A26, 0xC0392B, 0x274060 }
local SKIN_COLS = { 0xF2C9A0, 0xE8B88A, 0xD9A878 }
local HAIR_COLS = { 0x2A2622, 0x4A342A, 0x6B4A32, 0x9A948C, 0x7A3A28, 0xE8E4DC }
local HAIR_STYLES = { "short", "long", "bun", "topknot" }

local function npcPalette(i)
    local rand = lcg(i * 7919 + 13)
    local kim = C(KIMONO_COLS[1 + floor(rand() * #KIMONO_COLS)])
    local trimIdx = 1 + floor(rand() * #TRIM_COLS)
    local obiIdx = 1 + floor(rand() * #TRIM_COLS)
    if obiIdx == trimIdx then obiIdx = obiIdx % #TRIM_COLS + 1 end
    local hatRoll = rand()
    local hat = nil
    local bandColor = nil
    if hatRoll < 0.30 then
        hat = "kasa"
    elseif hatRoll < 0.45 then
        hat = "band"
        bandColor = (rand() < 0.5) and P.white or P.red
    end
    return {
        skin = C(SKIN_COLS[1 + floor(rand() * #SKIN_COLS)]),
        hair = C(HAIR_COLS[1 + floor(rand() * #HAIR_COLS)]),
        style = HAIR_STYLES[1 + floor(rand() * #HAIR_STYLES)],
        hat = hat,
        bandColor = bandColor,
        kim = kim,
        trim = C(TRIM_COLS[trimIdx]),
        obi = C(TRIM_COLS[obiIdx]),
        legs = mix(kim, P.ink, 0.55)
    }
end
Textures.npcPalette = npcPalette

local function makeCharacters(onProgress)
    Textures.player = buildSheet({
        skin = C(0xF2C9A0),
        hair = C(0x4A342A),
        style = "short",
        hat = "kasa",
        bandColor = nil,
        kim = C(0x3E5C8A),
        trim = C(0xF2E8D0),
        obi = C(0xC0392B),
        legs = mix(C(0x3E5C8A), P.ink, 0.55)
    })
    for i = 1, Textures.NPC_COUNT do
        Textures.npc[i] = buildSheet(npcPalette(i))
        if onProgress and i % 20 == 0 then
            onProgress("Жители Коморэби", 0.78 + 0.14 * (i / Textures.NPC_COUNT))
        end
    end
end

-- ============================================================
-- УРОЖАЙ: 16 КУЛЬТУР x 5 СТАДИЙ
-- ============================================================

local cropDefs = {
    rice = { leaf = C(0x6EAE4E), fruit = C(0xD9C25A), style = "stalk" },
    daikon = { leaf = C(0x5E9A44), fruit = C(0xF2F0E8), style = "root" },
    tea = { leaf = C(0x4E8E3A), fruit = C(0x8ED45E), style = "bush" },
    soy = { leaf = C(0x7AA84E), fruit = C(0xB8C86A), style = "bush" },
    sweetpotato = { leaf = C(0x5E9A5E), fruit = C(0xB05A8C), style = "vine" },
    pumpkin = { leaf = C(0x4E8E3A), fruit = C(0xD9822E), style = "vine" },
    eggplant = { leaf = C(0x4E8E3A), fruit = C(0x6A3A8C), style = "stalk" },
    cucumber = { leaf = C(0x5EA04E), fruit = C(0x3E7E2E), style = "vine" },
    strawberry = { leaf = C(0x4E9A3A), fruit = C(0xD93A3A), style = "bush" },
    melon = { leaf = C(0x5E9A44), fruit = C(0x9EC86A), style = "vine" },
    wasabi = { leaf = C(0x3E8E4E), fruit = C(0x7EB86A), style = "rosette" },
    lotus = { leaf = C(0x4E9A6A), fruit = C(0xF2A8C0), style = "lotus" },
    sakura = { leaf = C(0x6E9A4E), fruit = C(0xF2A8C0), style = "tree" },
    bamboo = { leaf = C(0x7EB84E), fruit = C(0xA8C86A), style = "bamboo" },
    chrysanthemum = { leaf = C(0x5E9A44), fruit = C(0xF2D06A), style = "flower" },
    plum = { leaf = C(0x5E8E4E), fruit = C(0xE88FA8), style = "tree" }
}
Textures.cropDefs = cropDefs
Textures.cropOrder = {
    "rice", "daikon", "tea", "soy", "sweetpotato", "pumpkin", "eggplant", "cucumber",
    "strawberry", "melon", "wasabi", "lotus", "sakura", "bamboo", "chrysanthemum", "plum"
}

local function paintProduce(cv, cx, cy, id)
    local def = cropDefs[id]
    local fruit = def.fruit
    if id == "rice" then
        for _, hx in ipairs({ cx - 4, cx, cx + 4 }) do
            cv.line(hx, cy - 10, hx + 2, cy - 5, fruit)
            cv.px(hx + 1, cy - 7, shade(fruit, 1.2))
            cv.px(hx + 2, cy - 6, fruit)
            cv.px(hx + 3, cy - 5, shade(fruit, 0.85))
            cv.px(hx + 2, cy - 8, fruit)
        end
    elseif id == "daikon" then
        cv.ellipse(cx, cy - 2, 4, 6, fruit)
        cv.ellipse(cx + 1, cy - 2, 2, 5, shade(fruit, 0.9))
        cv.px(cx, cy + 4, shade(fruit, 0.85))
        cv.line(cx, cy - 8, cx - 2, cy - 11, def.leaf)
        cv.line(cx, cy - 8, cx + 2, cy - 11, def.leaf)
    elseif id == "tea" then
        cv.disc(cx - 4, cy - 6, 2, fruit)
        cv.disc(cx, cy - 9, 2, shade(fruit, 1.1))
        cv.disc(cx + 4, cy - 5, 2, fruit)
        cv.px(cx - 4, cy - 7, P.white)
    elseif id == "soy" then
        cv.rect(cx - 5, cy - 8, 2, 4, fruit)
        cv.rect(cx - 1, cy - 6, 2, 4, fruit)
        cv.rect(cx + 4, cy - 8, 2, 4, fruit)
        cv.rect(cx + 1, cy - 10, 2, 4, shade(fruit, 1.1))
        cv.px(cx - 5, cy - 8, shade(fruit, 1.25))
    elseif id == "sweetpotato" then
        cv.ellipse(cx - 4, cy + 1, 4, 2, fruit)
        cv.ellipse(cx + 4, cy + 1, 4, 2, fruit)
        cv.px(cx - 5, cy, shade(fruit, 1.25))
        cv.px(cx + 3, cy, shade(fruit, 1.25))
    elseif id == "pumpkin" then
        cv.disc(cx, cy - 2, 7, fruit)
        cv.line(cx - 3, cy - 8, cx - 3, cy + 4, shade(fruit, 0.8))
        cv.line(cx + 3, cy - 8, cx + 3, cy + 4, shade(fruit, 0.8))
        cv.disc(cx - 2, cy - 4, 2, shade(fruit, 1.2))
        cv.rect(cx - 1, cy - 10, 2, 3, P.leafDark)
    elseif id == "eggplant" then
        cv.ellipse(cx - 4, cy - 4, 3, 5, fruit)
        cv.ellipse(cx + 4, cy - 2, 3, 5, fruit)
        cv.px(cx - 5, cy - 6, shade(fruit, 1.4))
        cv.rect(cx - 5, cy - 10, 3, 2, P.leafDark)
        cv.rect(cx + 3, cy - 8, 3, 2, P.leafDark)
    elseif id == "cucumber" then
        cv.rect(cx - 5, cy - 8, 3, 9, fruit)
        cv.rect(cx + 3, cy - 6, 3, 8, fruit)
        cv.px(cx - 5, cy - 7, shade(fruit, 1.4))
        cv.px(cx + 3, cy - 5, shade(fruit, 1.4))
        cv.px(cx - 3, cy - 9, C(0xF2D06A))
    elseif id == "strawberry" then
        cv.disc(cx - 5, cy - 2, 2, fruit)
        cv.disc(cx, cy, 2, fruit)
        cv.disc(cx + 5, cy - 3, 2, fruit)
        cv.px(cx - 5, cy - 3, P.white)
        cv.px(cx + 1, cy - 1, P.white)
        cv.px(cx + 5, cy - 4, P.leafDark)
        cv.px(cx - 5, cy - 4, P.leafDark)
    elseif id == "melon" then
        cv.disc(cx, cy - 2, 7, fruit)
        cv.line(cx - 3, cy - 8, cx - 2, cy + 4, shade(fruit, 0.72))
        cv.line(cx + 3, cy - 8, cx + 2, cy + 4, shade(fruit, 0.72))
        cv.line(cx, cy - 9, cx, cy + 5, shade(fruit, 0.72))
        cv.disc(cx - 2, cy - 5, 2, shade(fruit, 1.18))
        cv.rect(cx - 1, cy - 10, 2, 2, P.leafDark)
    elseif id == "wasabi" then
        cv.ellipse(cx, cy + 1, 4, 3, fruit)
        cv.px(cx - 2, cy, shade(fruit, 1.25))
        cv.px(cx + 1, cy + 2, shade(fruit, 0.8))
        cv.px(cx + 2, cy, shade(fruit, 1.25))
    elseif id == "lotus" then
        cv.disc(cx - 4, cy - 8, 3, fruit)
        cv.disc(cx + 4, cy - 8, 3, fruit)
        cv.disc(cx, cy - 11, 3, shade(fruit, 1.12))
        cv.disc(cx, cy - 6, 3, shade(fruit, 1.12))
        cv.disc(cx, cy - 8, 2, P.gold)
    elseif id == "sakura" then
        cv.disc(cx - 4, cy - 10, 4, fruit)
        cv.disc(cx + 4, cy - 10, 4, fruit)
        cv.disc(cx, cy - 13, 4, shade(fruit, 1.12))
        cv.px(cx - 4, cy - 11, P.white)
        cv.px(cx + 3, cy - 12, P.white)
        cv.px(cx, cy - 14, P.white)
    elseif id == "bamboo" then
        cv.rect(cx - 2, cy - 12, 5, 14, fruit)
        cv.rect(cx - 2, cy - 12, 1, 14, shade(fruit, 1.15))
        for y = cy - 8, cy, 4 do cv.rect(cx - 2, y, 5, 1, shade(fruit, 0.75)) end
        cv.line(cx, cy - 12, cx + 1, cy - 15, P.leafDark)
    elseif id == "chrysanthemum" then
        for k = 0, 7 do
            local a = k / 8 * 2 * pi
            cv.disc(cx + cos(a) * 4, cy - 10 + sin(a) * 4, 2, fruit)
        end
        cv.disc(cx, cy - 10, 2, shade(fruit, 0.75))
        cv.px(cx - 1, cy - 11, shade(fruit, 1.25))
    elseif id == "plum" then
        cv.disc(cx - 4, cy - 11, 2, fruit)
        cv.disc(cx + 3, cy - 12, 2, fruit)
        cv.disc(cx, cy - 8, 2, shade(fruit, 1.1))
        cv.disc(cx + 5, cy - 8, 2, fruit)
        cv.px(cx - 4, cy - 12, P.white)
        cv.px(cx + 3, cy - 13, P.white)
    end
end
Textures.paintProduce = paintProduce

local function paintCropStage(cv, id, stage)
    local def = cropDefs[id]
    local leaf = def.leaf
    local dark = shade(leaf, 0.7)
    if stage == 1 then
        cv.line(16, 27, 16, 24, dark)
        cv.px(15, 23, leaf)
        cv.px(17, 23, leaf)
        cv.px(16, 22, shade(leaf, 1.2))
        return
    end
    if stage == 2 then
        cv.line(16, 27, 16, 20, dark)
        cv.line(16, 23, 12, 20, leaf)
        cv.line(16, 23, 20, 20, leaf)
        cv.line(16, 21, 13, 17, leaf)
        cv.line(16, 21, 19, 17, leaf)
        cv.px(16, 16, shade(leaf, 1.2))
        return
    end
    local big = (stage >= 4)
    local style = def.style
    if style == "stalk" or style == "root" then
        for k = -1, 1 do
            local x = 16 + k * 5
            cv.line(x, 27, x + k, big and 12 or 16, dark)
            cv.line(x + k, big and 14 or 18, x + k - 3, big and 11 or 15, leaf)
            cv.line(x + k, big and 16 or 20, x + k + 3, big and 13 or 17, leaf)
        end
    elseif style == "bush" then
        cv.disc(16, big and 20 or 23, big and 8 or 5, dark)
        cv.disc(16, big and 19 or 22, big and 7 or 4, leaf)
        cv.disc(13, big and 16 or 20, big and 4 or 2, shade(leaf, 1.15))
        if big then cv.disc(20, 17, 3, shade(leaf, 1.1)) end
    elseif style == "vine" then
        cv.line(8, 27, 24, 27, dark)
        cv.disc(10, 25, big and 4 or 2, leaf)
        cv.disc(22, 25, big and 4 or 2, leaf)
        cv.disc(16, big and 22 or 25, big and 5 or 3, shade(leaf, 1.1))
        if big then
            cv.line(16, 22, 16, 17, dark)
            cv.disc(16, 16, 3, leaf)
        end
    elseif style == "rosette" then
        for k = 0, 5 do
            local a = k / 6 * 2 * pi
            local len = big and 9 or 5
            cv.line(16, 25, 16 + cos(a) * len, 23 + sin(a) * len * 0.6, leaf)
        end
        cv.disc(16, 23, big and 3 or 2, shade(leaf, 1.2))
    elseif style == "lotus" then
        cv.ellipse(16, 26, big and 10 or 6, big and 4 or 2, leaf)
        cv.ellipse(16, 25, big and 8 or 4, big and 3 or 1, shade(leaf, 1.15))
        if big then cv.line(16, 24, 16, 16, dark) end
    elseif style == "tree" then
        cv.rect(15, big and 16 or 22, 3, big and 12 or 6, P.woodDark)
        cv.disc(16, big and 14 or 20, big and 7 or 4, leaf)
        cv.disc(13, big and 12 or 19, big and 4 or 2, shade(leaf, 1.15))
    elseif style == "bamboo" then
        local top = big and 8 or 16
        cv.rect(14, top, 5, 28 - top, leaf)
        cv.rect(14, top, 1, 28 - top, shade(leaf, 1.2))
        for y = top + 4, 26, 6 do cv.rect(14, y, 5, 1, dark) end
        cv.line(19, top + 3, 23, top, shade(leaf, 1.15))
        cv.line(14, top + 6, 10, top + 3, shade(leaf, 1.15))
    elseif style == "flower" then
        cv.line(16, 27, 16, big and 14 or 20, dark)
        cv.line(16, 24, 12, 21, leaf)
        cv.line(16, 24, 20, 21, leaf)
        if big then cv.disc(16, 12, 4, dark) end
    end
    if stage == 5 then paintProduce(cv, 16, 24, id) end
end

local function makeCrops()
    for _, id in ipairs(Textures.cropOrder) do
        Textures.crops[id] = {}
        for stage = 1, 5 do
            local cv = canvas(32, 32)
            paintCropStage(cv, id, stage)
            Textures.crops[id][stage] = cv.bake()
        end
    end
end

-- ============================================================
-- ИКОНКИ 24x24: ИНСТРУМЕНТЫ, СЕМЕНА, УРОЖАЙ, 20 РЫБ, РУДЫ,
-- БЛЮДА, ПОДАРКИ, МАТЕРИАЛЫ, КАТЕГОРИИ ДОСТИЖЕНИЙ
-- ============================================================

local function iconCanvas()
    return canvas(24, 24)
end

local function regIcon(name, cv)
    Textures.icons[name] = cv.bake()
end

local function toolHoe(cv, metal)
    cv.line(5, 20, 15, 8, P.wood)
    cv.line(6, 20, 16, 8, shade(P.wood, 1.2))
    cv.rect(13, 4, 8, 4, metal)
    cv.rect(13, 4, 8, 1, shade(metal, 1.3))
    cv.rect(19, 8, 2, 2, shade(metal, 0.8))
    cv.px(14, 8, P.red)
end

local function toolCan(cv, body)
    cv.rect(6, 10, 10, 9, body)
    cv.rect(6, 10, 10, 2, shade(body, 1.25))
    cv.px(6, 10, TRANS)
    cv.px(15, 10, TRANS)
    cv.px(6, 18, TRANS)
    cv.px(15, 18, TRANS)
    cv.line(16, 13, 20, 8, body)
    cv.line(17, 13, 21, 9, shade(body, 0.85))
    cv.disc(21, 7, 2, shade(body, 1.2))
    for a = pi, 2 * pi, 0.25 do
        cv.px(11 + cos(a) * 4, 9 + sin(a) * 4, shade(body, 0.8))
    end
    cv.px(22, 10, C(0x5E9AD6))
    cv.px(23, 12, C(0x5E9AD6))
    cv.px(21, 12, C(0x9EC8E8))
end

local function toolSickle(cv, metal)
    cv.rect(6, 14, 3, 7, P.wood)
    cv.rect(6, 14, 1, 7, shade(P.wood, 1.2))
    for a = -0.2, pi * 1.05, 0.12 do
        cv.px(12 + cos(a) * 7, 11 + sin(a) * 7, metal)
        cv.px(12 + cos(a) * 6, 11 + sin(a) * 6, shade(metal, 1.25))
    end
end

local function toolAxe(cv, metal)
    cv.line(7, 20, 16, 6, P.wood)
    cv.line(8, 20, 17, 6, shade(P.wood, 1.2))
    cv.rect(13, 4, 7, 7, metal)
    cv.rect(20, 5, 2, 6, shade(metal, 1.35))
    cv.rect(13, 4, 7, 1, shade(metal, 1.2))
    cv.rect(13, 10, 4, 2, shade(metal, 0.8))
    cv.px(15, 7, P.red)
end

local function toolPick(cv, metal)
    cv.line(7, 20, 16, 7, P.wood)
    cv.line(8, 20, 17, 7, shade(P.wood, 1.2))
    for a = pi * 1.1, pi * 1.9, 0.08 do
        cv.px(12 + cos(a) * 9, 13 + sin(a) * 9, metal)
        cv.px(12 + cos(a) * 8, 13 + sin(a) * 8, shade(metal, 1.25))
    end
    cv.px(3, 10, shade(metal, 1.35))
    cv.px(21, 10, shade(metal, 1.35))
end

local function toolRod(cv, tip)
    cv.line(4, 20, 19, 4, P.wood)
    cv.line(5, 20, 20, 4, shade(P.wood, 1.25))
    cv.px(10, 14, P.steelDark)
    cv.px(15, 9, P.steelDark)
    cv.line(19, 4, 21, 12, alpha(P.white, 0.8))
    cv.disc(21, 13, 2, tip)
    cv.rect(20, 14, 3, 1, P.white)
    cv.px(21, 11, P.ink)
end

local function makeToolIcons()
    local steel = P.steel
    local gold = C(0xE8C85A)
    local cv = iconCanvas(); toolHoe(cv, steel); regIcon("hoe", cv)
    cv = iconCanvas(); toolHoe(cv, gold); regIcon("hoe_gold", cv)
    cv = iconCanvas(); toolCan(cv, C(0x4E8AB8)); regIcon("can", cv)
    cv = iconCanvas(); toolCan(cv, C(0x5EAE8C)); regIcon("can_jade", cv)
    cv = iconCanvas(); toolSickle(cv, steel); regIcon("sickle", cv)
    cv = iconCanvas(); toolSickle(cv, gold); regIcon("sickle_gold", cv)
    cv = iconCanvas(); toolAxe(cv, steel); regIcon("axe", cv)
    cv = iconCanvas(); toolAxe(cv, gold); regIcon("axe_gold", cv)
    cv = iconCanvas(); toolPick(cv, steel); regIcon("pick", cv)
    cv = iconCanvas(); toolPick(cv, gold); regIcon("pick_gold", cv)
    cv = iconCanvas(); toolRod(cv, P.red); regIcon("rod", cv)
    cv = iconCanvas(); toolRod(cv, gold); regIcon("rod_gold", cv)
end

local function makeSeedAndCropIcons()
    for _, id in ipairs(Textures.cropOrder) do
        local def = cropDefs[id]
        local cv = iconCanvas()
        cv.rect(4, 3, 16, 18, C(0xE8D9B0))
        cv.frame(4, 3, 16, 18, C(0xA8842E))
        cv.rect(4, 3, 16, 4, C(0xD9C8A0))
        cv.rect(4, 6, 16, 1, C(0xA8842E))
        cv.line(12, 12, 12, 9, P.leafDark)
        cv.px(10, 9, P.leaf)
        cv.px(14, 9, P.leaf)
        cv.px(12, 8, P.leafLight)
        cv.disc(9, 16, 1, def.fruit)
        cv.disc(13, 18, 1, def.fruit)
        cv.disc(16, 15, 1, shade(def.fruit, 0.85))
        cv.px(18, 5, P.red)
        regIcon("seed_" .. id, cv)

        cv = iconCanvas()
        cv.ellipse(12, 20, 8, 2, alpha(P.ink, 0.15))
        if id == "sakura" or id == "plum" then
            cv.rect(11, 14, 2, 6, P.woodDark)
            cv.disc(12, 12, 5, def.leaf)
        elseif id == "lotus" then
            cv.ellipse(12, 19, 8, 3, def.leaf)
        elseif id == "wasabi" then
            for k = 0, 4 do
                local a = pi + k / 4 * pi
                cv.line(12, 17, 12 + cos(a) * 7, 15 + sin(a) * 6, def.leaf)
            end
        elseif id == "tea" then
            cv.disc(12, 15, 6, def.leaf)
            cv.disc(9, 13, 3, shade(def.leaf, 1.15))
        elseif id == "rice" then
            cv.line(9, 20, 9, 10, def.leaf)
            cv.line(12, 20, 12, 8, def.leaf)
            cv.line(15, 20, 15, 10, def.leaf)
        elseif id == "bamboo" then
            cv.rect(9, 16, 6, 4, shade(def.leaf, 0.8))
        end
        paintProduce(cv, 12, 16, id)
        regIcon(id, cv)
    end
end

Textures.fishOrder = {
    "koi", "ayu", "salmon", "trout", "carp", "crucian", "catfish", "eel", "pike", "perch",
    "mackerel", "sardine", "tuna", "seabream", "flounder", "fugu", "squid", "octopus", "shrimp", "crab"
}

local function fishGeneric(cv, body, belly, pattern, fin)
    cv.ellipse(10, 12, 7, 4, body)
    cv.ellipse(10, 14, 6, 2, belly)
    for i = 0, 4 do
        cv.rect(17 + i, 12 - i, 1, 1 + i * 2, body)
    end
    cv.px(6, 11, P.ink)
    cv.px(6, 10, P.white)
    cv.line(9, 8, 12, 6, fin)
    cv.line(10, 16, 12, 18, fin)
    cv.line(8, 9, 8, 15, shade(body, 0.8))
    if pattern == "stripes" then
        for x = 10, 15, 2 do cv.line(x, 9, x, 13, shade(body, 0.65)) end
    elseif pattern == "spots" then
        cv.px(11, 10, shade(body, 0.6))
        cv.px(14, 12, shade(body, 0.6))
        cv.px(12, 14, shade(body, 0.6))
    elseif pattern == "top" then
        cv.rect(4, 8, 12, 2, shade(body, 0.6))
    end
end

local function makeFishIcons()
    for _, id in ipairs(Textures.fishOrder) do
        local cv = iconCanvas()
        if id == "koi" then
            fishGeneric(cv, P.white, C(0xE8E0D0), nil, C(0xE87A2E))
            cv.disc(9, 11, 2, C(0xE87A2E))
            cv.disc(13, 13, 2, C(0xE87A2E))
            cv.px(4, 13, C(0xE87A2E))
            cv.px(3, 14, P.ink)
        elseif id == "ayu" then
            fishGeneric(cv, C(0xA8C86A), C(0xE8E8C8), "top", C(0xD9C25A))
        elseif id == "salmon" then
            fishGeneric(cv, C(0xD98A7A), C(0xF2E0D0), "top", C(0x8E5A4A))
            cv.line(3, 13, 5, 14, C(0x8E5A4A))
        elseif id == "trout" then
            fishGeneric(cv, C(0x7A9A6A), C(0xD9D9B8), "spots", C(0x5E7A4A))
            cv.px(10, 12, C(0xD96A5A))
        elseif id == "carp" then
            fishGeneric(cv, C(0xB08A4A), C(0xD9C8A0), nil, C(0x8E6A3A))
            cv.px(10, 11, shade(C(0xB08A4A), 0.8))
            cv.px(12, 12, shade(C(0xB08A4A), 0.8))
            cv.px(11, 13, shade(C(0xB08A4A), 0.8))
            cv.px(3, 14, P.ink)
        elseif id == "crucian" then
            fishGeneric(cv, C(0xC9B86A), C(0xE8E0C0), nil, C(0xA8944A))
        elseif id == "catfish" then
            fishGeneric(cv, C(0x6E7A88), C(0xB0B8C0), "top", C(0x4E5A68))
            cv.line(4, 11, 1, 9, C(0x4E5A68))
            cv.line(4, 13, 1, 15, C(0x4E5A68))
            cv.rect(3, 10, 4, 4, C(0x6E7A88))
        elseif id == "eel" then
            for i = 0, 17 do
                local y = 11 + floor(2 * sin(i * 0.55))
                cv.rect(3 + i, y, 1, 3, C(0x5A6E4A))
                cv.px(3 + i, y, C(0x8EA86A))
            end
            cv.disc(4, 12, 2, C(0x5A6E4A))
            cv.px(3, 11, P.ink)
        elseif id == "pike" then
            cv.ellipse(11, 12, 9, 3, C(0x6E8E4A))
            cv.ellipse(11, 14, 8, 1, C(0xC9D9A0))
            cv.rect(1, 11, 4, 2, C(0x5E7A3A))
            for i = 0, 3 do cv.rect(19 + i, 12 - i, 1, 1 + i * 2, C(0x5E7A3A)) end
            cv.px(5, 10, P.ink)
            cv.px(9, 11, C(0xD9D9A0))
            cv.px(13, 12, C(0xD9D9A0))
        elseif id == "perch" then
            fishGeneric(cv, C(0x8E9A5A), C(0xD9D9B0), "stripes", C(0xD96A3A))
        elseif id == "mackerel" then
            fishGeneric(cv, C(0x5E8AA8), C(0xC9D9E8), "top", C(0x3E5E78))
            for x = 6, 14, 2 do cv.line(x, 8, x + 1, 10, C(0x2E4A60)) end
        elseif id == "sardine" then
            fishGeneric(cv, C(0xA8B8C8), C(0xE8EEF2), "top", C(0x7E8E9E))
        elseif id == "tuna" then
            fishGeneric(cv, C(0x3E5E8E), C(0xC9D2E0), "top", C(0xE8C85A))
            cv.px(15, 9, C(0xE8C85A))
            cv.px(16, 15, C(0xE8C85A))
        elseif id == "seabream" then
            fishGeneric(cv, C(0xE8A8A0), C(0xF2E0DC), nil, C(0xD97F7A))
            cv.px(9, 9, C(0x5E9AD6))
            cv.px(12, 10, C(0x5E9AD6))
            cv.px(14, 12, C(0x5E9AD6))
        elseif id == "flounder" then
            cv.ellipse(11, 13, 9, 4, C(0x8E7A5A))
            cv.ellipse(11, 15, 8, 2, C(0xC9B898))
            cv.px(8, 10, P.ink)
            cv.px(10, 10, P.ink)
            cv.px(9, 9, P.white)
            cv.px(13, 12, C(0x6E5A3A))
            cv.px(15, 14, C(0x6E5A3A))
            cv.px(7, 14, C(0x6E5A3A))
            for i = 0, 2 do cv.rect(20 + i, 13 - i, 1, 1 + i * 2, C(0x6E5A3A)) end
        elseif id == "fugu" then
            cv.disc(11, 12, 6, C(0xC9B86A))
            cv.disc(11, 14, 4, C(0xE8E0C0))
            for k = 0, 7 do
                local a = k / 8 * 2 * pi
                cv.line(11 + cos(a) * 6, 12 + sin(a) * 6, 11 + cos(a) * 8, 12 + sin(a) * 8, C(0x8E7A3A))
            end
            cv.px(8, 10, P.ink)
            cv.px(8, 9, P.white)
            cv.px(13, 11, C(0x8E7A3A))
        elseif id == "squid" then
            for i = 0, 7 do
                local w = 1 + floor(i * 0.8)
                cv.rect(11 - w, 3 + i, w * 2 + 1, 1, C(0xE8C8D9))
            end
            cv.px(8, 4, C(0xD9A8C0))
            cv.px(14, 4, C(0xD9A8C0))
            for _, tx in ipairs({ 8, 10, 12, 14 }) do
                cv.line(tx, 11, tx + (tx - 11) * 0.4, 19, C(0xD9A8C0))
            end
            cv.px(9, 8, P.ink)
            cv.px(13, 8, P.ink)
        elseif id == "octopus" then
            cv.disc(11, 9, 6, C(0xC05A6E))
            cv.disc(9, 7, 2, C(0xD97F90))
            for _, tx in ipairs({ 5, 8, 11, 14, 17 }) do
                cv.line(tx, 13, tx + (tx - 11) * 0.5, 20, C(0xC05A6E))
                cv.px(tx + (tx - 11) * 0.5, 20, C(0xD97F90))
            end
            cv.px(9, 9, P.white)
            cv.px(13, 9, P.white)
            cv.px(9, 10, P.ink)
            cv.px(13, 10, P.ink)
        elseif id == "shrimp" then
            cv.disc(5, 8, 3, C(0xE89A6A))
            cv.disc(9, 10, 3, C(0xE89A6A))
            cv.disc(13, 12, 3, C(0xE89A6A))
            cv.disc(16, 15, 3, C(0xE89A6A))
            cv.line(18, 17, 21, 15, C(0xD97F4A))
            cv.line(18, 17, 21, 19, C(0xD97F4A))
            cv.line(4, 6, 1, 3, C(0xD97F4A))
            cv.line(5, 6, 3, 2, C(0xD97F4A))
            cv.px(4, 7, P.ink)
            cv.px(8, 9, C(0xF2C9A0))
            cv.px(12, 11, C(0xF2C9A0))
        elseif id == "crab" then
            cv.disc(11, 13, 6, C(0xC8402E))
            cv.disc(9, 11, 2, C(0xE87A5A))
            cv.disc(4, 8, 3, C(0xC8402E))
            cv.disc(18, 8, 3, C(0xC8402E))
            cv.px(3, 6, C(0x8E2A20))
            cv.px(19, 6, C(0x8E2A20))
            cv.line(6, 16, 3, 19, C(0x8E2A20))
            cv.line(9, 18, 7, 21, C(0x8E2A20))
            cv.line(16, 16, 19, 19, C(0x8E2A20))
            cv.line(13, 18, 15, 21, C(0x8E2A20))
            cv.px(9, 10, P.white)
            cv.px(13, 10, P.white)
            cv.px(9, 11, P.ink)
            cv.px(13, 11, P.ink)
        end
        regIcon("fish_" .. id, cv)
    end
end

local function makeMaterialIcons()
    local ores = {
        stone = { col = nil, spark = false },
        coal = { col = C(0x2E2A28), spark = false },
        copper = { col = C(0xC87A3A), spark = false },
        iron = { col = C(0x8E9AA8), spark = false },
        gold = { col = C(0xE8C85A), spark = true },
        jade = { col = C(0x4EAE7A), spark = true }
    }
    for name, def in pairs(ores) do
        local cv = iconCanvas()
        cv.ellipse(12, 14, 9, 7, P.stoneDark)
        cv.ellipse(10, 12, 7, 5, P.stone)
        cv.ellipse(8, 10, 3, 2, P.stoneLight)
        if def.col then
            cv.rect(8, 12, 3, 2, def.col)
            cv.rect(13, 15, 3, 2, def.col)
            cv.rect(14, 10, 2, 2, def.col)
            cv.px(8, 12, shade(def.col, 1.3))
            if def.spark then cv.px(11, 9, P.white) end
        end
        regIcon(name, cv)
    end

    local cv = iconCanvas()
    cv.ellipse(12, 18, 8, 3, shade(P.stoneDark, 0.9))
    diamond(cv, 8, 13, 4, C(0x7ED8E8))
    diamond(cv, 14, 10, 6, C(0x9EE8F2))
    diamond(cv, 18, 15, 3, C(0x5EC8DC))
    cv.line(14, 5, 14, 10, P.white)
    regIcon("crystal", cv)

    cv = iconCanvas()
    cv.rect(3, 10, 17, 8, P.wood)
    cv.rect(3, 10, 17, 2, P.woodLight)
    cv.rect(3, 16, 17, 2, P.woodDark)
    cv.ellipse(20, 14, 2, 4, shade(P.wood, 1.2))
    cv.ellipse(20, 14, 1, 2, P.woodDark)
    regIcon("wood", cv)

    cv = iconCanvas()
    cv.rect(9, 3, 5, 18, C(0x7EB84E))
    cv.rect(9, 3, 1, 18, shade(C(0x7EB84E), 1.2))
    for y = 7, 19, 5 do cv.rect(9, y, 5, 1, C(0x5E9436)) end
    cv.line(14, 6, 19, 3, P.leafLight)
    cv.line(9, 10, 4, 7, P.leafLight)
    regIcon("bamboo", cv)

    cv = iconCanvas()
    cv.rect(10, 13, 4, 7, C(0xE8DCC8))
    cv.ellipse(12, 11, 7, 4, C(0x8A5A3A))
    cv.ellipse(9, 9, 3, 1, C(0xA8764A))
    cv.px(10, 12, C(0xE8DCC8))
    cv.px(14, 12, C(0xE8DCC8))
    regIcon("shiitake", cv)

    cv = iconCanvas()
    cv.line(12, 20, 12, 8, P.leafDark)
    cv.line(12, 14, 6, 10, P.leafLight)
    cv.line(12, 14, 18, 10, P.leafLight)
    cv.line(12, 10, 7, 6, P.leafLight)
    cv.line(12, 10, 17, 6, P.leafLight)
    cv.disc(12, 6, 2, P.white)
    cv.px(12, 6, P.gold)
    regIcon("herb", cv)

    cv = iconCanvas()
    cv.ellipse(12, 13, 5, 7, P.white)
    cv.ellipse(10, 10, 2, 3, C(0xF2EAD8))
    cv.ellipse(13, 16, 3, 2, C(0xE0D2B4))
    regIcon("egg", cv)

    cv = iconCanvas()
    cv.rect(8, 8, 8, 12, P.white)
    cv.rect(8, 8, 2, 12, C(0xE8EEF2))
    cv.rect(9, 4, 6, 4, C(0x5E9AD6))
    cv.rect(9, 4, 6, 1, C(0x9EC8E8))
    cv.rect(9, 13, 6, 4, C(0xE8F0F6))
    cv.px(11, 15, C(0x5E9AD6))
    regIcon("milk", cv)

    cv = iconCanvas()
    cv.rect(5, 7, 14, 13, C(0xD9C8A0))
    cv.frame(5, 7, 14, 13, C(0xA8842E))
    cv.rect(9, 4, 6, 3, C(0xA8842E))
    cv.line(12, 16, 12, 12, P.leafDark)
    cv.px(10, 12, P.leaf)
    cv.px(14, 12, P.leaf)
    cv.px(12, 10, P.leafLight)
    regIcon("fertilizer", cv)

    cv = iconCanvas()
    for a = pi * 1.05, pi * 1.95, 0.1 do
        local col = (floor(a * 10) % 2 == 0) and P.red or P.paper
        cv.line(12, 18, 12 + cos(a) * 10, 18 + sin(a) * 10, col)
    end
    for a = pi * 1.05, pi * 1.95, 0.1 do
        cv.px(12 + cos(a) * 10, 18 + sin(a) * 10, P.goldDark)
    end
    cv.disc(12, 18, 1, P.gold)
    regIcon("fan", cv)

    cv = iconCanvas()
    cv.ellipse(12, 14, 8, 6, C(0x3E5A3A))
    cv.ellipse(12, 12, 6, 3, C(0x8EBE6A))
    cv.ellipse(10, 11, 2, 1, C(0xB8D98A))
    cv.rect(10, 19, 4, 2, C(0x2E4A2A))
    cv.px(9, 6, alpha(P.white, 0.6))
    cv.px(13, 5, alpha(P.white, 0.6))
    regIcon("matcha", cv)

    cv = iconCanvas()
    cv.line(12, 20, 12, 12, P.leafDark)
    cv.line(12, 16, 8, 14, P.leaf)
    for k = 0, 4 do
        local a = k / 5 * 2 * pi - pi / 2
        cv.disc(12 + cos(a) * 4, 9 + sin(a) * 4, 3, C(0x5E8AE8))
        cv.px(12 + cos(a) * 4, 8 + sin(a) * 4, C(0x9EB8F2))
    end
    cv.disc(12, 9, 2, P.gold)
    cv.px(17, 5, P.white)
    cv.px(6, 7, alpha(P.white, 0.7))
    regIcon("flower_rare", cv)

    cv = iconCanvas()
    cv.rect(3, 5, 18, 15, P.wood)
    for y = 9, 17, 4 do cv.rect(3, y, 18, 1, P.woodDark) end
    cv.rect(3, 5, 18, 2, P.woodLight)
    cv.frame(3, 5, 18, 15, P.woodDark)
    cv.rect(10, 10, 4, 5, P.paper)
    regIcon("crate", cv)
end

local function makeDishIcons()
    local cv = iconCanvas()
    cv.line(12, 4, 5, 18, P.white)
    cv.line(12, 4, 19, 18, P.white)
    cv.line(5, 18, 19, 18, P.white)
    for i = 0, 13 do
        local w = floor(i * 0.5)
        cv.rect(12 - w, 5 + i, w * 2 + 1, 1, P.white)
    end
    cv.rect(8, 14, 8, 5, C(0x2E3A2E))
    cv.px(10, 8, C(0xE0D2B4))
    regIcon("onigiri", cv)

    cv = iconCanvas()
    cv.ellipse(12, 14, 8, 5, C(0x8E2A20))
    cv.ellipse(12, 12, 6, 2, C(0xC9A25A))
    cv.px(10, 12, P.white)
    cv.px(14, 12, C(0x4E8E3A))
    cv.rect(10, 19, 4, 2, C(0x5E1A14))
    cv.px(9, 6, alpha(P.white, 0.6))
    cv.px(13, 5, alpha(P.white, 0.6))
    regIcon("miso", cv)

    cv = iconCanvas()
    cv.ellipse(12, 15, 8, 4, P.white)
    cv.ellipse(12, 11, 7, 3, C(0xE87A5A))
    cv.ellipse(10, 10, 3, 1, C(0xF2A88A))
    cv.line(6, 11, 18, 11, C(0xD96A4A))
    regIcon("sushi", cv)

    cv = iconCanvas()
    cv.ellipse(12, 17, 9, 3, C(0xE8E0D0))
    cv.rect(5, 9, 5, 7, C(0xE87A6A))
    cv.rect(11, 8, 5, 8, C(0xF2A88A))
    cv.rect(17, 10, 4, 6, C(0xD96A5A))
    cv.line(6, 10, 9, 10, P.white)
    cv.line(12, 9, 15, 9, P.white)
    cv.px(4, 15, C(0x4E8E3A))
    regIcon("sashimi", cv)

    cv = iconCanvas()
    cv.ellipse(12, 14, 9, 6, C(0xB03A3A))
    cv.ellipse(12, 12, 7, 3, C(0xE8C87A))
    for x = 6, 17, 2 do cv.line(x, 11, x + 1, 13, C(0xD9B45A)) end
    cv.disc(15, 11, 2, P.white)
    cv.px(15, 11, C(0xE8A23A))
    cv.px(8, 10, C(0x4E8E3A))
    cv.rect(9, 19, 6, 2, C(0x8E2A20))
    cv.px(10, 5, alpha(P.white, 0.6))
    regIcon("ramen", cv)

    cv = iconCanvas()
    cv.disc(8, 10, 3, C(0xE8C87A))
    cv.disc(12, 12, 3, C(0xE8C87A))
    cv.disc(16, 15, 3, C(0xE8C87A))
    cv.line(18, 17, 21, 15, C(0xE89A6A))
    cv.line(18, 17, 21, 19, C(0xE89A6A))
    cv.px(7, 9, C(0xF2D9A0))
    cv.px(11, 11, C(0xF2D9A0))
    cv.ellipse(12, 20, 8, 2, C(0xE8E0D0))
    regIcon("tempura", cv)

    cv = iconCanvas()
    cv.ellipse(8, 14, 5, 4, P.sakuraLight)
    cv.ellipse(16, 14, 5, 4, P.white)
    cv.ellipse(7, 12, 2, 1, P.white)
    cv.ellipse(15, 12, 2, 1, C(0xF2EAD8))
    cv.px(8, 14, P.sakura)
    regIcon("mochi", cv)

    cv = iconCanvas()
    cv.line(12, 3, 12, 21, P.wood)
    cv.disc(12, 6, 3, C(0xE88FA8))
    cv.disc(12, 12, 3, P.white)
    cv.disc(12, 18, 3, C(0x9EC86A))
    cv.px(11, 5, P.white)
    cv.px(11, 17, C(0xC9E8A0))
    regIcon("dango", cv)

    cv = iconCanvas()
    cv.rect(3, 6, 18, 13, C(0x8E2A20))
    cv.frame(3, 6, 18, 13, C(0x5E1A14))
    cv.rect(5, 8, 8, 9, P.white)
    cv.rect(15, 8, 4, 4, C(0xE87A5A))
    cv.rect(15, 13, 4, 4, C(0x9EC86A))
    cv.px(8, 11, P.red)
    cv.line(6, 14, 11, 14, C(0xE0D2B4))
    regIcon("bento", cv)

    cv = iconCanvas()
    cv.ellipse(12, 14, 7, 5, C(0x4E8E3A))
    cv.ellipse(12, 12, 5, 2, C(0x8EBE6A))
    cv.rect(9, 19, 6, 2, C(0x3A6E2A))
    cv.px(9, 6, alpha(P.white, 0.6))
    cv.px(13, 5, alpha(P.white, 0.6))
    regIcon("tea_cup", cv)
end

local function makeCategoryIcons()
    local cv = iconCanvas()
    cv.line(8, 14, 8, 8, P.leafDark)
    cv.line(8, 10, 4, 7, P.leaf)
    cv.line(8, 10, 12, 7, P.leafLight)
    cv.px(8, 6, P.leafLight)
    regIcon("cat_farm", cv)

    cv = iconCanvas()
    cv.disc(8, 8, 6, P.gold)
    cv.ring(8, 8, 6, P.goldDark)
    cv.line(5, 4, 8, 7, P.ink)
    cv.line(11, 4, 8, 7, P.ink)
    cv.line(8, 7, 8, 12, P.ink)
    cv.rect(5, 8, 7, 1, P.ink)
    regIcon("cat_wealth", cv)

    cv = iconCanvas()
    cv.disc(5, 6, 3, P.red)
    cv.disc(11, 6, 3, P.red)
    for i = 0, 5 do cv.rect(2 + i, 7 + i, 11 - 2 * i, 1, P.red) end
    cv.px(4, 5, C(0xF2A8A0))
    regIcon("cat_relations", cv)

    cv = iconCanvas()
    fishGeneric(cv, C(0x5E9AD6), C(0xC9D9E8), nil, C(0x3E6E9E))
    regIcon("cat_fish", cv)

    cv = iconCanvas()
    toolPick(cv, P.steel)
    regIcon("cat_mine", cv)

    cv = iconCanvas()
    cv.rect(4, 4, 9, 5, P.steelDark)
    cv.rect(4, 4, 9, 1, P.steel)
    cv.line(8, 9, 12, 15, P.wood)
    cv.line(9, 9, 13, 15, shade(P.wood, 1.2))
    regIcon("cat_build", cv)

    cv = iconCanvas()
    cv.ellipse(8, 10, 7, 4, C(0xB03A3A))
    cv.ellipse(8, 8, 5, 2, C(0xE8C87A))
    cv.rect(6, 13, 4, 2, C(0x8E2A20))
    cv.px(6, 3, alpha(P.white, 0.6))
    regIcon("cat_cook", cv)

    cv = iconCanvas()
    cv.disc(8, 8, 5, P.steelDark)
    for k = 0, 7 do
        local a = k / 8 * 2 * pi
        cv.rect(8 + cos(a) * 6 - 1, 8 + sin(a) * 6 - 1, 3, 3, P.steelDark)
    end
    cv.disc(8, 8, 2, P.paper)
    cv.px(6, 6, P.steel)
    regIcon("cat_mech", cv)
end

-- ============================================================
-- ИНТЕРФЕЙС: СЛОТЫ, СЕРДЦА, МОНЕТА, ПЕЧАТЬ, МАРКЕРЫ, КУРСОР
-- ============================================================

local function paintHeart(cv, cL, cR)
    local segs = {
        { 0, 2, 4 }, { 0, 8, 10 }, { 1, 1, 5 }, { 1, 7, 11 }, { 2, 1, 11 },
        { 3, 1, 11 }, { 4, 2, 10 }, { 5, 3, 9 }, { 6, 4, 8 }, { 7, 5, 7 }, { 8, 6, 6 }
    }
    for i = 1, #segs do
        local s = segs[i]
        for x = s[2], s[3] do
            cv.px(x, s[1], x < 6 and cL or cR)
        end
    end
    cv.px(2, 1, alpha(P.white, 0.8))
end

local function makeUI()
    local cv = canvas(40, 40)
    cv.rect(0, 0, 40, 40, P.woodDark)
    cv.rect(2, 2, 36, 36, P.paper)
    local rand = lcg(3131)
    cv.dither(2, 2, 36, 36, P.paperDark, 0.05, rand)
    cv.frame(2, 2, 36, 36, shade(P.paper, 0.88))
    cv.px(0, 0, P.woodLight)
    cv.px(39, 0, P.woodLight)
    cv.px(0, 39, P.woodLight)
    cv.px(39, 39, P.woodLight)
    Textures.ui.slot = cv.bake()

    cv = canvas(40, 40)
    cv.rect(0, 0, 40, 40, P.gold)
    cv.rect(3, 3, 34, 34, shade(P.paper, 1.04))
    rand = lcg(3232)
    cv.dither(3, 3, 34, 34, P.paperDark, 0.04, rand)
    cv.frame(0, 0, 40, 40, P.goldDark)
    cv.frame(3, 3, 34, 34, alpha(P.gold, 0.6))
    cv.rect(0, 37, 40, 3, P.red)
    cv.px(1, 1, P.goldLight)
    cv.px(38, 1, P.goldLight)
    Textures.ui.slot_sel = cv.bake()

    cv = canvas(32, 32)
    cv.rect(0, 0, 32, 32, P.paper)
    rand = lcg(3333)
    cv.dither(0, 0, 32, 32, P.paperDark, 0.06, rand)
    cv.dither(0, 0, 32, 32, shade(P.paper, 1.03), 0.05, rand)
    for i = 1, 4 do
        local x = floor(rand() * 28)
        local y = floor(rand() * 32)
        cv.line(x, y, x + 4, y, alpha(P.paperDark, 0.5))
    end
    Textures.ui.paper = cv.bake()

    cv = canvas(240, 64)
    cv.rect(0, 0, 240, 64, P.paper)
    rand = lcg(3434)
    cv.dither(0, 0, 240, 64, P.paperDark, 0.04, rand)
    cv.frame(0, 0, 240, 64, P.goldDark)
    cv.frame(1, 1, 238, 62, P.gold)
    cv.rect(3, 3, 14, 58, P.red)
    cv.rect(3, 3, 14, 2, shade(P.red, 1.25))
    cv.disc(228, 12, 4, alpha(P.sakura, 0.5))
    cv.disc(222, 54, 3, alpha(P.sakura, 0.4))
    cv.rect(0, 62, 240, 2, alpha(P.ink, 0.2))
    Textures.ui.toast = cv.bake()

    cv = canvas(13, 10)
    paintHeart(cv, P.red, P.red)
    Textures.ui.heart = cv.bake()

    cv = canvas(13, 10)
    paintHeart(cv, C(0x5A544C), C(0x5A544C))
    Textures.ui.heart_empty = cv.bake()

    cv = canvas(13, 10)
    paintHeart(cv, P.red, C(0x5A544C))
    Textures.ui.heart_half = cv.bake()

    cv = canvas(14, 14)
    cv.disc(7, 7, 6, P.gold)
    cv.ring(7, 7, 6, P.goldDark)
    cv.disc(5, 5, 2, P.goldLight)
    cv.line(4, 3, 7, 6, P.ink)
    cv.line(10, 3, 7, 6, P.ink)
    cv.line(7, 6, 7, 11, P.ink)
    cv.rect(4, 7, 7, 1, P.ink)
    cv.rect(4, 9, 7, 1, P.ink)
    Textures.ui.coin = cv.bake()

    cv = canvas(12, 14)
    local bolt = C(0xB8D94E)
    cv.rect(5, 0, 4, 2, bolt)
    cv.rect(4, 2, 4, 2, bolt)
    cv.rect(3, 4, 4, 2, bolt)
    cv.rect(2, 6, 8, 2, bolt)
    cv.rect(6, 8, 4, 2, bolt)
    cv.rect(5, 10, 4, 2, bolt)
    cv.rect(4, 12, 3, 2, bolt)
    cv.px(6, 1, P.white)
    cv.px(3, 6, shade(bolt, 1.25))
    Textures.ui.energy = cv.bake()

    cv = canvas(12, 12)
    cv.disc(6, 6, 3, P.gold)
    cv.rect(5, 0, 2, 3, P.gold)
    cv.rect(5, 9, 2, 3, P.gold)
    cv.rect(0, 5, 3, 2, P.gold)
    cv.rect(9, 5, 3, 2, P.gold)
    cv.px(2, 2, P.gold)
    cv.px(9, 2, P.gold)
    cv.px(2, 9, P.gold)
    cv.px(9, 9, P.gold)
    cv.px(5, 4, P.goldLight)
    Textures.ui.star = cv.bake()

    cv = canvas(12, 16)
    cv.rect(0, 0, 12, 12, P.white)
    cv.frame(0, 0, 12, 12, P.ink)
    cv.px(5, 12, P.ink)
    cv.px(6, 13, P.ink)
    cv.px(5, 13, P.white)
    cv.rect(5, 2, 2, 6, P.red)
    cv.rect(5, 9, 2, 2, P.red)
    Textures.ui.quest_mark = cv.bake()

    cv = canvas(26, 26)
    cv.disc(13, 13, 12, P.goldDark)
    cv.disc(13, 13, 11, P.gold)
    cv.disc(10, 10, 4, P.goldLight)
    cv.disc(13, 13, 8, P.red)
    cv.disc(11, 11, 3, shade(P.red, 1.25))
    cv.rect(10, 9, 6, 1, P.white)
    cv.rect(12, 10, 2, 6, P.white)
    cv.rect(9, 13, 8, 1, P.white)
    cv.rect(10, 16, 6, 1, P.white)
    Textures.ui.seal = cv.bake()

    cv = canvas(26, 26)
    cv.disc(13, 13, 12, C(0x4A443E))
    cv.disc(13, 13, 11, C(0x6E685E))
    cv.disc(13, 13, 8, C(0x3A342E))
    cv.rect(10, 9, 6, 1, C(0x8E887E))
    cv.rect(12, 10, 2, 6, C(0x8E887E))
    cv.rect(9, 13, 8, 1, C(0x8E887E))
    cv.rect(10, 16, 6, 1, C(0x8E887E))
    Textures.ui.seal_locked = cv.bake()

    local dirs = { "up", "down", "left", "right" }
    for _, d in ipairs(dirs) do
        cv = canvas(16, 16)
        cv.rect(1, 1, 14, 14, P.paper)
        cv.frame(1, 1, 14, 14, P.ink)
        if d == "up" then
            for i = 0, 5 do cv.rect(8 - i, 4 + i, 1 + 2 * i, 1, P.ink) end
            cv.rect(7, 10, 3, 3, P.ink)
        elseif d == "down" then
            for i = 0, 5 do cv.rect(3 + i, 11 - i, 11 - 2 * i, 1, P.ink) end
            cv.rect(7, 3, 3, 3, P.ink)
        elseif d == "left" then
            for i = 0, 5 do cv.rect(4 + i, 8 - i, 1, 1 + 2 * i, P.ink) end
            cv.rect(10, 7, 3, 3, P.ink)
        else
            for i = 0, 5 do cv.rect(11 - i, 3 + i, 1, 11 - 2 * i, P.ink) end
            cv.rect(3, 7, 3, 3, P.ink)
        end
        Textures.ui["arrow_" .. d] = cv.bake()
    end

    cv = canvas(32, 32)
    cv.frame(0, 0, 32, 32, alpha(P.white, 0.7))
    local corner = P.gold
    cv.rect(0, 0, 6, 2, corner); cv.rect(0, 0, 2, 6, corner)
    cv.rect(26, 0, 6, 2, corner); cv.rect(30, 0, 2, 6, corner)
    cv.rect(0, 30, 6, 2, corner); cv.rect(0, 26, 2, 6, corner)
    cv.rect(26, 30, 6, 2, corner); cv.rect(30, 26, 2, 6, corner)
    Textures.ui.tile_cursor = cv.bake()

    cv = canvas(32, 32)
    cv.frame(0, 0, 32, 32, alpha(P.red, 0.8))
    cv.rect(0, 0, 6, 2, P.red); cv.rect(0, 0, 2, 6, P.red)
    cv.rect(26, 0, 6, 2, P.red); cv.rect(30, 0, 2, 6, P.red)
    cv.rect(0, 30, 6, 2, P.red); cv.rect(0, 26, 2, 6, P.red)
    cv.rect(26, 30, 6, 2, P.red); cv.rect(30, 26, 2, 6, P.red)
    Textures.ui.tile_cursor_bad = cv.bake()

    cv = canvas(8, 12)
    cv.rect(3, 0, 2, 3, P.ink)
    cv.disc(4, 6, 3, P.red)
    cv.rect(1, 7, 7, 3, P.white)
    cv.ring(4, 6, 3, P.ink)
    Textures.ui.bobber = cv.bake()

    local markers = {
        home = 0xC0392B, haru = 0x4E9A3A, tetsu = 0x7E848E, itiban = 0xD9482E,
        kenji = 0xA8764A, board = 0xF4EAD2, mine = 0x4A443E, onsen = 0x7EC8C0,
        torii = 0xD9482E, field = 0x6EAE4E, bridge = 0xC0392B, player = 0xFFFFFF, npc = 0x5E9AD6
    }
    Textures.markerColors = {}
    for name, hex in pairs(markers) do
        Textures.markerColors[name] = C(hex)
        cv = canvas(10, 10)
        local col = C(hex)
        if name == "home" then
            cv.rect(1, 4, 8, 5, P.paper)
            for i = 0, 3 do cv.rect(5 - i, 1 + i, 2 * i + 1, 1, col) end
            cv.rect(4, 6, 2, 3, P.woodDark)
        elseif name == "torii" then
            cv.rect(0, 1, 10, 2, col)
            cv.rect(1, 4, 8, 1, col)
            cv.rect(2, 2, 2, 8, col)
            cv.rect(6, 2, 2, 8, col)
        elseif name == "field" then
            cv.rect(0, 0, 10, 10, C(0x7A4E30))
            for y = 1, 8, 3 do cv.rect(1, y, 8, 1, col) end
        elseif name == "bridge" then
            cv.rect(0, 2, 10, 2, col)
            cv.rect(0, 6, 10, 2, col)
            cv.rect(1, 4, 2, 2, P.goldDark)
            cv.rect(7, 4, 2, 2, P.goldDark)
        elseif name == "board" then
            cv.rect(1, 1, 8, 7, col)
            cv.frame(1, 1, 8, 7, P.woodDark)
            cv.rect(2, 8, 2, 2, P.woodDark)
            cv.rect(6, 8, 2, 2, P.woodDark)
            cv.px(4, 3, P.red)
        elseif name == "mine" then
            cv.disc(5, 5, 4, col)
            cv.rect(3, 4, 4, 5, C(0x1A1614))
            cv.line(2, 2, 8, 2, P.wood)
        elseif name == "onsen" then
            cv.ellipse(5, 7, 4, 2, col)
            cv.px(3, 3, alpha(P.white, 0.8))
            cv.px(5, 1, alpha(P.white, 0.8))
            cv.px(7, 3, alpha(P.white, 0.8))
        elseif name == "player" then
            cv.disc(5, 5, 4, P.ink)
            cv.disc(5, 5, 3, col)
            cv.px(4, 4, P.goldLight)
        elseif name == "npc" then
            cv.disc(5, 5, 4, P.ink)
            cv.disc(5, 5, 3, col)
        elseif name == "tetsu" then
            cv.rect(1, 3, 8, 3, col)
            cv.rect(3, 6, 4, 2, shade(col, 0.7))
            cv.rect(2, 8, 6, 1, shade(col, 0.7))
        elseif name == "itiban" then
            cv.ellipse(5, 6, 4, 3, col)
            cv.ellipse(5, 5, 3, 1, P.paper)
            cv.px(4, 1, alpha(P.white, 0.8))
        elseif name == "kenji" then
            cv.rect(2, 2, 6, 3, col)
            cv.line(5, 5, 7, 9, P.woodDark)
        else
            cv.disc(5, 5, 4, shade(col, 0.7))
            cv.disc(5, 4, 3, col)
            cv.px(4, 3, shade(col, 1.3))
        end
        Textures.ui["marker_" .. name] = cv.bake()
    end
end

-- ============================================================
-- ПАНОРАМА ГЛАВНОГО МЕНЮ И ИКОНКА ОКНА
-- ============================================================

local function makeBackdrop()
    local cv = canvas(480, 270)
    for y = 0, 269 do
        local t = y / 269
        local c
        if t < 0.6 then
            c = mix(C(0x3A4A7A), C(0xE89A6A), t / 0.6)
        else
            c = mix(C(0xE89A6A), C(0xF2D9A0), (t - 0.6) / 0.4)
        end
        cv.rect(0, y, 480, 1, c)
    end
    cv.disc(350, 96, 30, alpha(C(0xE87A5A), 0.35))
    cv.disc(350, 96, 26, C(0xC8402E))
    cv.disc(344, 90, 8, C(0xD96A4A))
    cv.ellipse(120, 62, 60, 5, alpha(C(0xF2D9A0), 0.35))
    cv.ellipse(300, 44, 80, 4, alpha(C(0xF2D9A0), 0.3))
    cv.ellipse(200, 110, 90, 5, alpha(C(0xF2D9A0), 0.25))
    for x = 0, 479 do
        local h = 150 - 30 * sin(x * 0.02) - 12 * sin(x * 0.05 + 2)
        cv.rect(x, h, 1, 270 - h, C(0x6E7FA0))
    end
    for x = 0, 479 do
        local h = 182 - 22 * sin(x * 0.03 + 1) - 8 * sin(x * 0.07)
        cv.rect(x, h, 1, 270 - h, C(0x4E5E80))
    end
    for x = 0, 479 do
        local h = 212 - 14 * sin(x * 0.025 + 4)
        cv.rect(x, h, 1, 270 - h, C(0x3A4A5E))
    end
    cv.rect(0, 236, 480, 34, C(0x2E3E36))
    cv.rect(0, 168, 480, 6, alpha(C(0xF2D9A0), 0.12))
    cv.rect(0, 198, 480, 6, alpha(C(0xF2D9A0), 0.1))
    local toriiC = C(0x8E2A20)
    cv.rect(50, 190, 50, 6, toriiC)
    cv.rect(48, 188, 5, 4, toriiC)
    cv.rect(97, 188, 5, 4, toriiC)
    cv.rect(54, 204, 42, 4, toriiC)
    cv.rect(58, 196, 6, 40, toriiC)
    cv.rect(86, 196, 6, 40, toriiC)
    cv.line(0, 26, 70, 44, P.woodDark)
    cv.line(0, 27, 70, 45, P.woodDark)
    cv.line(30, 34, 52, 24, P.woodDark)
    cv.line(52, 40, 78, 52, P.woodDark)
    canopy(cv, 30, 30, 8, P.sakura, P.sakuraDark, P.sakuraLight)
    canopy(cv, 52, 22, 7, P.sakura, P.sakuraDark, P.sakuraLight)
    canopy(cv, 70, 44, 9, P.sakura, P.sakuraDark, P.sakuraLight)
    canopy(cv, 14, 22, 6, P.sakura, P.sakuraDark, P.sakuraLight)
    canopy(cv, 82, 52, 6, P.sakura, P.sakuraDark, P.sakuraLight)
    local rand = lcg(4141)
    for i = 1, 46 do
        cv.px(floor(rand() * 480), floor(rand() * 200), alpha(P.sakuraLight, 0.8))
    end
    cv.dither(0, 0, 480, 270, alpha(P.ink, 0.06), 0.015, rand)
    Textures.backdrop = cv.bake()

    local icon = canvas(32, 32)
    icon.disc(16, 16, 15, P.paper)
    icon.ring(16, 16, 15, P.ink)
    for k = 0, 4 do
        local a = k / 5 * 2 * pi - pi / 2
        local px = 16 + cos(a) * 7
        local py = 16 + sin(a) * 7
        icon.disc(px, py, 5, P.sakura)
        icon.disc(px - 1, py - 1, 2, P.sakuraLight)
    end
    icon.disc(16, 16, 4, P.gold)
    icon.disc(15, 15, 1, P.goldLight)
    Textures.windowIcon = icon.id
end

-- ============================================================
-- ЗАГРУЗКА И ПУБЛИЧНЫЙ API
-- ============================================================

function Textures.load(onProgress)
    if Textures.loaded then return end
    lg.setDefaultFilter("nearest", "nearest")
    local function report(label, frac)
        if onProgress then onProgress(label, frac) end
    end
    report("Тайлы земли и воды", 0.02)
    makeTiles()
    report("Японские постройки", 0.14)
    makeBuildings()
    report("Природа и руды", 0.30)
    makeNature()
    report("Интерьер дома", 0.40)
    makeInterior()
    report("Живность деревни", 0.44)
    makeAnimated()
    report("Лепестки и частицы", 0.50)
    makeParticles()
    report("Урожай: 16 культур", 0.54)
    makeCrops()
    report("Иконки инструментов", 0.60)
    makeToolIcons()
    makeSeedAndCropIcons()
    report("20 видов рыбы", 0.66)
    makeFishIcons()
    makeMaterialIcons()
    makeDishIcons()
    makeCategoryIcons()
    report("Свиток интерфейса", 0.72)
    makeUI()
    report("Жители Коморэби", 0.78)
    makeCharacters(onProgress)
    report("Панорама рассвета", 0.94)
    makeBackdrop()
    report("Готово", 1.0)
    Textures.loaded = true
end

function Textures.getIcon(id)
    return Textures.icons[id] or Textures.icons["crate"]
end

function Textures.cropStage(cropId, stage)
    local set = Textures.crops[cropId]
    if not set then return nil end
    return set[max(1, min(#set, stage))]
end

function Textures.waterFrame(kind, time)
    local set = Textures.water[kind] or Textures.water.pond
    return set[floor(time * 2.5) % #set + 1]
end

function Textures.animFrame(name, time)
    local a = Textures.animated[name]
    if not a then return nil end
    return a.frames[floor(time * a.fps) % #a.frames + 1]
end

function Textures.charQuad(entity, dir, frame)
    return entity.quads[dir][frame]
end

return Textures
