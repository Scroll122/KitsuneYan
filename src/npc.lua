-- src/npc.lua
-- «Коморэби: Сад Тысячи Лепестков»
-- Ровно 100 японских NPC: имена, профессии, дома в деревне, распорядок дня,
-- 4-кадровая ходьба (листы из textures.lua), маршруты по коридорам деревни,
-- сердечки дружбы, подарки, личные квесты с «!» над головой, свадьба,
-- сохранение через хуки mechanics.lua (SQLite).

local okW, W = pcall(require, "world")
if not okW then W = require("src.world") end
local okT, T = pcall(require, "textures")
if not okT then T = require("src.textures") end

local NPC = {}
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local sqrt, sin, cos = math.sqrt, math.sin, math.cos
local random = math.random

NPC.list = {}
NPC.M = nil

local MALE = {
    "Харуто", "Юкио", "Кэндзи", "Такаси", "Хироси", "Акира", "Сатоси", "Итиро",
    "Дайсукэ", "Синдзи", "Рэн", "Кайто", "Сота", "Рёта", "Такэси", "Масару",
    "Осаму", "Нобору", "Сигэру", "Мамору", "Тэцуя", "Горо", "Хидэо", "Кодзи",
    "Рюдзи", "Сабуо", "Сиро", "Таро", "Дзиро", "Кэнъити", "Ёсио", "Ясуо",
    "Мицуо", "Тацуо", "Кадзуо", "Хаято", "Юта", "Рё", "Макото", "Тору",
    "Ацуси", "Наоки", "Сёта", "Юсукэ", "Кота", "Ринтаро", "Соити", "Эйдзи",
    "Фумио", "Исао"
}
local FEMALE = {
    "Сакура", "Хана", "Юки", "Аой", "Химари", "Мэй", "Рин", "Юи", "Мию", "Саки",
    "Аяка", "Харуна", "Кана", "Нана", "Момока", "Кохару", "Хина", "Аканэ",
    "Каэдэ", "Мио", "Рио", "Юмэ", "Хотару", "Судзунэ", "Фуми", "Кику", "Умэ",
    "Цубаки", "Адзисай", "Аямэ", "Касуми", "Норико", "Сэцуко", "Ёко", "Митико",
    "Кэйко", "Рэйко", "Таэ", "Токи", "Харуко", "Акико", "Нацуми", "Фуюми",
    "Сидзука", "Каору", "Мадока", "Идзуми", "Тихиро", "Мидори", "Сумирэ"
}
local PROFESSIONS = {
    "Фермер", "Рыбак", "Кузнец", "Плотник", "Торговец", "Повар", "Монах",
    "Садовник", "Ткач", "Гончар", "Лекарь", "Учитель", "Ронин", "Чайный мастер",
    "Мастер васи", "Фонарщик", "Пастух", "Пчеловод", "Резчик", "Артист"
}
local FAVORITES = {
    "matcha", "fan", "flower_rare", "lotus", "tea", "mochi", "dango", "sushi",
    "onigiri", "strawberry", "melon", "plum", "chrysanthemum", "shiitake", "milk", "egg"
}
local QUEST_POOL = {
    { item = "fan", count = 1, text = "Я обронил веер сэнсу у реки. Принесите мне новый веер, прошу." },
    { item = "matcha", count = 1, text = "Мечтаю о чашке настоящего матча. Принесите чай матча?" },
    { item = "flower_rare", count = 1, text = "Говорят, в роще цветёт редкий цветок. Найдите его для меня." },
    { item = "lotus", count = 2, text = "Для алтаря нужны два цветка лотоса с реки Сакуры." },
    { item = "shiitake", count = 3, text = "Для ужина нужны три гриба шиитаке из бамбуковой рощи." },
    { item = "herb", count = 4, text = "Лекарь просил четыре пучка диких трав. Выручите!" },
    { item = "tea", count = 2, text = "Мой запас зелёного чая иссяк. Принесите два пучка листьев." },
    { item = "egg", count = 2, text = "Для праздника нужны два свежих яйца из курятника." },
    { item = "milk", count = 1, text = "Принесите молоко коровы вагю — хочу испечь моти." },
    { item = "rice", count = 5, text = "Мне нужно пять снопов риса для семейного праздника." }
}
local GREETINGS = {
    "Коморэби сегодня особенно красив, не правда ли?",
    "Свет сквозь листву — само сердце деревни.",
    "Доброго дня! Пусть лепестки будут к вам добры.",
    "О, гость поместья! Как поживает ваш сад?",
    "Слышали? Ветер сегодня шепчет о хорошем урожае.",
    "Мир вам. Чай уже почти заварен.",
    "Какой день! Даже кицунэ вышли погреться.",
    "Приветствую. Дорога от вашего дома не утомила?"
}
local SEASON_LINES = {
    "Весна: сакура осыпает тропы розовым снегом.",
    "Лето: цикады поют над рекой с рассвета до звёзд.",
    "Осень: момидзи горят, как фонарики на ветру.",
    "Зима: онсэн спасает от стужи, попробуйте!"
}
local FRIEND_LINES = {
    "С вами деревня стала теплее. Заходите чаще!",
    "Вы уже как родной человек в Коморэби.",
    "Я приберёг для вас лучший чай.",
    "Друзья как лепестки — их берегут. Спасибо вам."
}
local SPOUSE_LINES = {
    "Люблю тебя. Ужин будет ждать у футона.",
    "С тобой каждый день — фестиваль лепестков.",
    "Береги себя на шахте, сердце моё."
}

local function lcg(seed)
    local s = seed % 2147483647
    if s <= 0 then s = s + 2147483646 end
    return function()
        s = (s * 16807) % 2147483647
        return (s - 1) / 2147483646
    end
end

-- ============================================================
-- ИНИЦИАЛИЗАЦИЯ 100 ЖИТЕЛЕЙ
-- ============================================================

function NPC.init()
    NPC.list = {}
    local M = NPC.M
    for i = 1, 100 do
        local rand = lcg(i * 104729 + 7)
        local house = W.npcHouses[i]
        local male = (i % 2 == 1)
        local name = male and MALE[(i + 1) / 2] or FEMALE[i / 2]
        local prof = PROFESSIONS[(i - 1) % #PROFESSIONS + 1]
        local fav = FAVORITES[1 + floor(rand() * #FAVORITES)]
        local anchor
        if prof == "Рыбак" then
            anchor = (i % 4 < 2) and { x = 128, y = 158 + (i % 5) * 4 } or { x = 138 + (i % 6), y = 197 }
        elseif prof == "Монах" then
            anchor = { x = 121, y = 65 }
        elseif prof == "Фермер" then
            anchor = { x = 141 + (i % 4), y = 122 + (i % 5) }
        elseif prof == "Пастух" then
            anchor = { x = 97, y = 140 }
        else
            local spots = {
                { 151, 127 }, { 159, 127 }, { 167, 127 }, { 175, 127 },
                { 160, 131 }, { 166, 132 }, { 150 + (i % 40), 128 }, { 163, 134 }
            }
            local s = spots[1 + floor(rand() * #spots)]
            anchor = { x = s[1], y = s[2] }
        end
        local door = house and house.door or { 160, 130 }
        NPC.list[i] = {
            id = i, name = name, prof = prof, male = male, fav = fav,
            home = house, door = { door[1], door[2] },
            anchor = anchor,
            x = (door[1] + 0.5) * 32, y = (door[2] + 1) * 32 - 4,
            dir = 1, frame = 1, animT = 0, moving = false,
            visible = false, phase = "sleep",
            route = nil, ri = 1, idleT = rand() * 3, stuckT = 0, fixCount = 0,
            lastX = 0, lastY = 0, checkT = 0.5,
            hearts = 0, married = false,
            quest = nil, qCooldown = 0, talkedDay = 0, giftedDay = 0,
            sheet = T.npc[i], speed = 38 + rand() * 14
        }
    end
    NPC.recount()
end

function NPC.register(M)
    NPC.M = M
    M.hooks.npcSave = function()
        local out = {}
        for i, n in ipairs(NPC.list) do
            out[i] = {
                h = n.hearts, m = n.married, q = n.quest, cd = n.qCooldown,
                td = n.talkedDay, gd = n.giftedDay
            }
        end
        return out
    end
    M.hooks.npcLoad = function(data)
        NPC.init()
        for i, d in ipairs(data or {}) do
            local n = NPC.list[i]
            if n then
                n.hearts = d.h or 0
                n.married = d.m or false
                n.quest = d.q
                n.qCooldown = d.cd or 0
                n.talkedDay = d.td or 0
                n.giftedDay = d.gd or 0
            end
        end
        NPC.recount()
    end
end

function NPC.recount()
    local M = NPC.M
    if not M then return end
    local friends, maxH, spouse = 0, 0, 0
    for _, n in ipairs(NPC.list) do
        if n.hearts >= 5 then friends = friends + 1 end
        if n.hearts > maxH then maxH = n.hearts end
        if n.married then spouse = n.id end
    end
    M.state.stats.friends5 = friends
    M.state.stats.maxHearts = maxH
    M.state.stats.spouse = spouse
end

-- ============================================================
-- МАРШРУТЫ: КОРИДОРЫ ДЕРЕВНИ, ОБХОД РЕКИ И РОЩИ
-- ============================================================

local function segClear(x0, y0, x1, y1)
    local m = W.map
    if x0 == x1 then
        local a, b = min(y0, y1), max(y0, y1)
        for y = a, b do if W.isSolid(m, x0, y) then return false end end
        return true
    elseif y0 == y1 then
        local a, b = min(x0, x1), max(x0, x1)
        for x = a, b do if W.isSolid(m, x, y0) then return false end end
        return true
    end
    return false
end

local function snapCol(x)
    if x < 145 or x > 194 then return x end
    return 145 + 4 * floor((x - 145) / 4 + 0.5)
end
local function snapRow(y)
    if y < 111 or y > 150 then return y end
    return 114 + 4 * floor((y - 114) / 4 + 0.5)
end

local function buildRoute(n, tx, ty)
    local cx, cy = floor(n.x / 32), floor(n.y / 32)
    local pts = {}
    local function add(x, y) pts[#pts + 1] = { x = x, y = y } end
    -- Дальние цели: обход по главным тропам
    if ty < 100 then
        add(134, 128) add(134, 70)
        if tx < 130 then add(121, 70) end
        add(tx, 70) add(tx, ty)
        return pts
    end
    if ty > 150 and tx < 131 then
        add(163, 134) add(163, 150) add(137, 160) add(128, 160)
        add(tx, 160) add(tx, ty)
        return pts
    end
    if ty > 190 then
        add(163, 134) add(163, 195) add(tx, 196) add(tx, ty)
        return pts
    end
    -- Манхэттен с проверкой прямых отрезков
    if segClear(cx, cy, tx, cy) and segClear(tx, cy, tx, ty) then
        add(tx, cy) add(tx, ty)
        return pts
    end
    if segClear(cx, cy, cx, ty) and segClear(cx, ty, tx, ty) then
        add(cx, ty) add(tx, ty)
        return pts
    end
    local sc, sr = snapCol(cx), snapRow(ty)
    add(sc, cy) add(sc, sr) add(tx, sr) add(tx, ty)
    return pts
end

local function targetFor(n, hour, day)
    if hour >= 21 or hour < 6 then return nil end
    if hour < 8 then
        return { n.door[1] + random(-2, 2), n.door[2] + random(0, 2) }
    end
    if hour >= 12 and hour < 13 then
        return { 160 + random(-3, 6), 131 + random(0, 2) }
    end
    if hour >= 18 then
        local spots = { { 163, 134 }, { 150 + random(0, 40), 128 }, { 163, 150 } }
        local s = spots[random(#spots)]
        return { s[1], s[2] }
    end
    if random() < 0.75 then
        return { n.anchor.x + random(-2, 2), n.anchor.y + random(-1, 2) }
    end
    return { n.door[1] + random(-2, 2), n.door[2] + random(0, 1) }
end

local function clampTarget(t)
    t[1] = min(250, max(5, t[1]))
    t[2] = min(250, max(5, t[2]))
    local tries = 0
    while W.isSolid(W.map, t[1], t[2]) and tries < 12 do
        t[1] = t[1] + random(-1, 1)
        t[2] = t[2] + random(-1, 1)
        tries = tries + 1
    end
    return t
end

-- ============================================================
-- ОБНОВЛЕНИЕ: РАСПОРЯДОК И ХОДЬБА
-- ============================================================

function NPC.update(dt, clock, playerX, playerY)
    local hour = floor(clock / 60) % 24
    local day = NPC.M and NPC.M.state.day or 1
    for _, n in ipairs(NPC.list) do
        if hour >= 21 or hour < 6 then
            n.visible = false
            n.phase = "sleep"
            n.route = nil
            n.x = (n.door[1] + 0.5) * 32
            n.y = (n.door[2] + 0.5) * 32
        else
            n.visible = true
            n.phase = (hour >= 8 and hour < 18) and "work" or "stroll"
            if not n.route then
                n.idleT = n.idleT - dt
                n.moving = false
                if n.idleT <= 0 then
                    local t = targetFor(n, hour, day)
                    if t then
                        t = clampTarget(t)
                        n.route = buildRoute(n, t[1], t[2])
                        n.ri = 1
                        n.fixCount = 0
                    end
                    n.idleT = 1 + random() * 4
                end
            else
                local wp = n.route[n.ri]
                local tx = (wp.x + 0.5) * 32
                local ty = (wp.y + 1) * 32 - 4
                local dx, dy = tx - n.x, ty - n.y
                local d = sqrt(dx * dx + dy * dy)
                if d < 5 then
                    n.ri = n.ri + 1
                    if n.ri > #n.route then
                        n.route = nil
                        n.idleT = 2 + random() * 6
                    end
                else
                    local late = (hour >= 20 or hour < 7)
                    local sp = n.speed * (late and 1.7 or 1)
                    local vx, vy = dx / d * sp, dy / d * sp
                    local nx, ny = n.x + vx * dt, n.y + vy * dt
                    local m = W.map
                    local function blocked(px, py)
                        return W.isSolid(m, floor((px - 6) / 32), floor((py - 2) / 32))
                            or W.isSolid(m, floor((px + 6) / 32), floor((py - 2) / 32))
                    end
                    local movedX, movedY = false, false
                    if not blocked(nx, n.y) then n.x = nx movedX = true end
                    if not blocked(n.x, ny) then n.y = ny movedY = true end
                    n.moving = movedX or movedY
                    if abs(vx) > abs(vy) then
                        n.dir = vx > 0 and 3 or 2
                    else
                        n.dir = vy > 0 and 1 or 4
                    end
                    if not movedX and not movedY then
                        n.stuckT = n.stuckT + dt
                        if n.stuckT > 1.0 then
                            n.stuckT = 0
                            n.fixCount = n.fixCount + 1
                            if n.fixCount > 2 then
                                n.x, n.y = tx, ty
                                n.ri = n.ri + 1
                                if n.ri > #n.route then n.route = nil end
                            else
                                local t = clampTarget({ wp.x + random(-2, 2), wp.y + random(-2, 2) })
                                n.route = buildRoute(n, t[1], t[2])
                                n.ri = 1
                            end
                        end
                    else
                        n.stuckT = 0
                    end
                end
            end
            if n.moving then
                n.animT = n.animT + dt * 7
                n.frame = floor(n.animT) % 4 + 1
            else
                n.frame = 1
            end
        end
    end
end

-- ============================================================
-- ОТРИСОВКА: СБОР ВИДИМЫХ + МАРКЕРЫ КВЕСТОВ
-- ============================================================

function NPC.collect(cam, out)
    for _, n in ipairs(NPC.list) do
        if n.visible and n.x > cam.x - 48 and n.x < cam.x + cam.w + 48
            and n.y > cam.y - 64 and n.y < cam.y + cam.h + 64 then
            out[#out + 1] = {
                img = T.particles.shadow, x = n.x - 12, y = n.y - 6, sy = n.y - 0.4
            }
            out[#out + 1] = {
                img = n.sheet.sheet,
                quad = n.sheet.quads[n.dir][n.frame],
                x = n.x - 16, y = n.y - 28, sy = n.y, npc = n
            }
        end
    end
    return out
end

function NPC.markerFor(n)
    if not n.visible then return nil end
    local M = NPC.M
    if n.quest then
        if M and M.invCount(n.quest.item) >= n.quest.count then return "?" end
        return nil
    end
    local day = M and M.state.day or 1
    if day >= n.qCooldown then return "!" end
    return nil
end

function NPC.nearest(px, py, maxDist)
    local best, bestD = nil, maxDist * maxDist
    for _, n in ipairs(NPC.list) do
        if n.visible then
            local dx, dy = n.x - px, n.y - py
            local d = dx * dx + dy * dy
            if d < bestD then bestD = d best = n end
        end
    end
    return best
end

-- ============================================================
-- ОБЩЕНИЕ, ПОДАРКИ, КВЕСТЫ, СВАДЬБА
-- ============================================================

function NPC.greeting(n)
    local M = NPC.M
    if n.married then return SPOUSE_LINES[random(#SPOUSE_LINES)] end
    if n.hearts >= 8 then return FRIEND_LINES[random(#FRIEND_LINES)] end
    local line = GREETINGS[random(#GREETINGS)]
    if random() < 0.4 then
        line = line .. " " .. SEASON_LINES[M and M.state.season or 1]
    end
    return line
end

function NPC.talk(n)
    local M = NPC.M
    local day = M.state.day
    if n.talkedDay ~= day then
        n.talkedDay = day
        n.hearts = min(10, n.hearts + 0.25)
        M.bump("talks")
        NPC.recount()
        return NPC.greeting(n), true
    end
    return NPC.greeting(n), false
end

function NPC.gift(n, itemId)
    local M = NPC.M
    local it = M.ITEMS[itemId]
    if not it then return false, "Это нельзя подарить" end
    if n.giftedDay == M.state.day then
        return false, n.name .. " сегодня уже получил подарок"
    end
    if not M.invRemove(itemId, 1) then return false, "Нет предмета" end
    n.giftedDay = M.state.day
    local delta = 0.4
    if it.cat == "gift" then delta = delta + 0.3 end
    if itemId == n.fav then delta = 1.4 end
    delta = delta + (M.state.bonuses.gift or 0) * 0.1
    n.hearts = min(10, n.hearts + delta)
    M.bump("gifts")
    NPC.recount()
    local favName = M.ITEMS[n.fav] and M.ITEMS[n.fav].name or n.fav
    local msg
    if itemId == n.fav then
        msg = n.name .. ": «" .. it.name .. "! Это же моя любовь! Спасибо!»"
    elseif delta >= 0.7 then
        msg = n.name .. ": «Какой чудесный дар — " .. it.name .. "!»"
    else
        msg = n.name .. ": «Благодарю за " .. it.name .. ". Кстати, я люблю " .. favName .. ".»"
    end
    return true, msg, delta
end

function NPC.offerQuest(n)
    local M = NPC.M
    if n.quest then return false, "Поручение уже выдано" end
    local rand = lcg(n.id * 31 + M.state.day * 7)
    local tpl = QUEST_POOL[1 + floor(rand() * #QUEST_POOL)]
    local price = M.ITEMS[tpl.item] and (M.ITEMS[tpl.item].sell + M.ITEMS[tpl.item].buy) or 40
    local reward = 150 + floor(price * tpl.count * 1.2)
    local seedReward = nil
    if rand() < 0.45 then
        local rareSeeds = { "seed_sakura", "seed_plum", "seed_melon", "seed_lotus", "seed_wasabi" }
        seedReward = { id = rareSeeds[1 + floor(rand() * #rareSeeds)], count = 2 }
    end
    n.quest = {
        item = tpl.item, count = tpl.count, reward = reward,
        seeds = seedReward, text = tpl.text
    }
    return true, tpl.text
end

function NPC.completeQuest(n)
    local M = NPC.M
    local q = n.quest
    if not q then return false, "Нет поручения" end
    if M.invCount(q.item) < q.count then
        local it = M.ITEMS[q.item]
        return false, "Нужно: " .. (it and it.name or q.item) .. " ×" .. q.count
    end
    M.invRemove(q.item, q.count)
    M.state.money = M.state.money + q.reward
    M.state.stats.moneyPeak = max(M.state.stats.moneyPeak or 0, M.state.money)
    M.bump("earned", q.reward)
    M.bump("questsPersonal")
    local bonus = ""
    if q.seeds then
        M.invAdd(q.seeds.id, q.seeds.count)
        local it = M.ITEMS[q.seeds.id]
        bonus = " и " .. (it and it.name or q.seeds.id) .. " ×" .. q.seeds.count
    end
    n.hearts = min(10, n.hearts + 2)
    n.quest = nil
    n.qCooldown = M.state.day + 4
    NPC.recount()
    return true, n.name .. ": «Спасибо от всего сердца! Держите " .. q.reward .. " ¥" .. bonus .. "» (+2 ♥)"
end

function NPC.canMarry(n)
    local M = NPC.M
    if n.married then return false, "Вы уже венчаны" end
    if (M.state.stats.spouse or 0) ~= 0 then return false, "Ваше сердце уже отдано" end
    if n.hearts < 10 then return false, "Нужно 10 сердечек дружбы" end
    if M.state.houseLevel < 2 then return false, "Сначала расширьте дом у «Кэндзи»" end
    if M.state.money < 5000 then return false, "Свадьба стоит 5000 ¥" end
    return true
end

function NPC.marry(n)
    local ok, err = NPC.canMarry(n)
    if not ok then return false, err end
    local M = NPC.M
    M.state.money = M.state.money - 5000
    M.bump("spent", 5000)
    M.bump("married")
    n.married = true
    n.hearts = 10
    NPC.recount()
    return true, "Свадьба! " .. n.name .. " теперь ваша вторая половинка. Лепестки сакуры кружат над храмом!"
end

return NPC
