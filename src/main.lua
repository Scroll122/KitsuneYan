-- src/main.lua
-- «Коморэби: Сад Тысячи Лепестков»
-- Главный файл: сцены MENU / SETTINGS / WORLD / HOUSE_INTERIOR / MINE /
-- SHOP_AND_TRADE / DIALOG_NPC / SLEEP_SUMMARY / SCROLL_MENU,
-- управление (WASD+Shift, ЛКМ/Пробел, E/Enter, 1-9/колесо, Tab/I, M, J, F5, Esc),
-- HUD, хотбар, трекер квестов, плашки достижений, частицы, погода, день/ночь,
-- рыбалка, камера с Frustum Culling, синтез звука и музыки через SoundData,
-- русский шрифт Arial из C:/Windows/Fonts, сохранения в SQLite (mechanics.lua).

local okT, T = pcall(require, "textures")
if not okT then T = require("src.textures") end
local okW, W = pcall(require, "world")
if not okW then W = require("src.world") end
local okM, M = pcall(require, "mechanics")
if not okM then M = require("src.mechanics") end
local okN, NPC = pcall(require, "npc")
if not okN then NPC = require("src.npc") end

local lg, lk, lm, la = love.graphics, love.keyboard, love.mouse, love.audio
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local sqrt, sin, cos, pi = math.sqrt, math.sin, math.cos, math.pi
local random = math.random

local VW, VH = 640, 360
local game_state = "MENU"
local returnState = "WORLD"
local runActive = false
local menuMode = "main"
local settings = nil
local U, OX, OY = 2, 0, 0
local fonts = {}
local fontData = nil
local worldCanvas = nil
local time = 0
local fade = 0
local fadeDir = 0
local fadeCb = nil
local player = { x = 0, y = 0, dir = 1, frame = 1, animT = 0, moving = false }
local cam = { x = 0, y = 0, w = VW, h = VH }
local toasts = {}
local achQueue = {}
local achShow = nil
local particles = {}
local fishing = nil
local waypoint = nil
local checkTimer = 0
local stepAcc = 0
local promptText = nil
local summary = nil
local summaryNote = nil
local msgBox = nil
local menuSel = 1
local setSel = 1
local scroll = { tab = 1, offset = 0, invSel = 1, npcDots = false }
local shop = { mode = "haru", tab = 1, offset = 0, lot = nil, giftNpc = nil }
local dialog = { npc = nil, text = "", page = "main", sel = 1, giftOffset = 0 }
local ui = { buttons = {}, nav = nil, areas = {} }
local audio = nil
local saveInfo = nil
local loadingLabel, loadingFrac = "Пробуждение сада", 0

local DIRV = { { 0, 1 }, { -1, 0 }, { 1, 0 }, { 0, -1 } }
local TOOL_HINT = {
    hoe = "Мотыга: вскопать грядку на поле", hoe_gold = "Золотая мотыга: область 3x3",
    can = "Лейка: полить грядку (колодец у дома)", can_jade = "Нефритовая лейка: ряд 3x1",
    sickle = "Серп/Рука: собрать урожай и находки", sickle_gold = "Золотой серп: сбор 3x3",
    axe = "Топор: рубить деревья и бамбук", axe_gold = "Золотой топор: дерево за 2 удара",
    pick = "Кирка: добывать руду и камни", pick_gold = "Золотая кирка: руда за 1 удар",
    rod = "Удочка: забросить в воду перед собой", rod_gold = "Золотая удочка: +25% к редкой рыбе"
}

-- ============================================================
-- ШРИФТ (Arial, кириллица) И ВИДЕОРЕЖИМ
-- ============================================================

local function loadFontData()
    local f = io.open("C:/Windows/Fonts/arial.ttf", "rb")
    if f then
        local data = f:read("*a")
        f:close()
        fontData = love.filesystem.newFileData(data, "arial.ttf")
    end
end

local function makeFont(size)
    if fontData then
        return lg.newFont(fontData, size)
    end
    return lg.newFont(size)
end

local function rebuildFonts()
    fonts.tiny = makeFont(max(8, floor(7 * U)))
    fonts.small = makeFont(max(9, floor(9 * U)))
    fonts.mid = makeFont(max(10, floor(11 * U)))
    fonts.big = makeFont(max(12, floor(15 * U)))
    fonts.title = makeFont(max(16, floor(24 * U)))
    fonts.huge = makeFont(max(20, floor(30 * U)))
end

local function computeScale()
    local w, h = lg.getDimensions()
    U = min(w / VW, h / VH)
    if U >= 1 then U = floor(U) end
    OX = floor((w - VW * U) / 2)
    OY = floor((h - VH * U) / 2)
end

local function applyVideo()
    love.window.setMode(VW * settings.scale, VH * settings.scale, {
        fullscreen = settings.fullscreen, fullscreentype = "desktop",
        vsync = settings.vsync, resizable = true, minwidth = VW, minheight = VH
    })
    computeScale()
    rebuildFonts()
end

-- ============================================================
-- ЗВУК И МУЗЫКА: СИНТЕЗ ЧЕРЕЗ SoundData
-- ============================================================

local Audio = {}
local SR = 22050

local function soundData(dur, fn)
    local n = floor(SR * dur)
    local sd = love.sound.newSoundData(n, SR, 16, 1)
    for i = 0, n - 1 do
        local t = i / SR
        local v = fn(t, i, n)
        if v > 1 then v = 1 elseif v < -1 then v = -1 end
        sd:setSample(i, v)
    end
    return sd
end

local function pluckData(freq, dur)
    local n = floor(SR * dur)
    local N = max(2, floor(SR / freq))
    local buf = {}
    for i = 1, N do buf[i] = math.random() * 2 - 1 end
    local sd = love.sound.newSoundData(n, SR, 16, 1)
    local idx = 1
    for i = 0, n - 1 do
        local cur = buf[idx]
        local nxt = buf[idx % N + 1]
        local v = (cur + nxt) * 0.5 * 0.996
        buf[idx] = v
        local env = min(1, i / 200) * (1 - i / n)
        sd:setSample(i, cur * env * 0.8)
        idx = idx % N + 1
    end
    return sd
end

local function noiseBurst(dur, vol, lp)
    local last = 0
    return soundData(dur, function(t, i, n)
        local w = math.random() * 2 - 1
        last = last + (w - last) * lp
        return last * vol * (1 - i / n) ^ 2
    end)
end

local function toneData(freq, dur, vol, kind, slide)
    return soundData(dur, function(t, i, n)
        local f = freq * (1 + (slide or 0) * t)
        local p = t * f * 2 * pi
        local v
        if kind == "square" then
            v = (sin(p) >= 0) and 1 or -1
        elseif kind == "tri" then
            v = 2 / pi * math.asin(sin(p))
        else
            v = sin(p) + 0.3 * sin(p * 2) + 0.12 * sin(p * 3)
        end
        local env = min(1, t / 0.008) * math.exp(-4 * t / dur)
        return v * vol * env
    end)
end

local SFX_DEFS = {
    click = function() return toneData(1150, 0.05, 0.25, "square") end,
    till = function() return noiseBurst(0.14, 0.5, 0.25) end,
    water = function() return noiseBurst(0.3, 0.35, 0.5) end,
    plant = function() return toneData(620, 0.09, 0.3, "tri", 3) end,
    harvest = function() return toneData(660, 0.1, 0.3, "tri", 1.5) end,
    chop = function() return noiseBurst(0.09, 0.6, 0.12) end,
    fell = function() return noiseBurst(0.4, 0.5, 0.15) end,
    pick = function() return toneData(1900, 0.06, 0.28, "square", -0.4) end,
    ore = function() return noiseBurst(0.2, 0.5, 0.3) end,
    coin = function() return toneData(1320, 0.16, 0.3, "sin", 0.35) end,
    talk = function() return pluckData(440, 0.5) end,
    gift = function() return toneData(880, 0.4, 0.3, "sin") end,
    quest = function() return toneData(660, 0.35, 0.3, "sin", 0.5) end,
    error = function() return toneData(120, 0.14, 0.3, "square") end,
    door = function() return noiseBurst(0.22, 0.3, 0.6) end,
    bite = function() return toneData(1000, 0.07, 0.35, "square") end,
    splash = function() return noiseBurst(0.25, 0.4, 0.55) end,
    catch = function() return toneData(523, 0.12, 0.3, "tri", 2) end,
    sleep = function() return toneData(220, 1.1, 0.22, "sin") end,
    step = function() return noiseBurst(0.03, 0.12, 0.4) end,
    pet = function() return toneData(740, 0.12, 0.25, "sin", 0.8) end,
    achieve = function()
        local notes = { 587.33, 659.25, 783.99, 880, 1174.66 }
        local dur = 1.4
        return soundData(dur, function(t)
            local v = 0
            for k = 1, 5 do
                local st = (k - 1) * 0.13
                if t >= st then
                    local lt = t - st
                    v = v + sin(lt * notes[k] * 2 * pi) * math.exp(-3.5 * lt) * 0.22
                end
            end
            return v
        end)
    end
}

local sfxCache = {}
local liveSources = {}

function Audio.play(name)
    if not settings or settings.sfx <= 0 then return end
    local sd = sfxCache[name]
    if not sd then
        local def = SFX_DEFS[name]
        if not def then return end
        sd = def()
        sfxCache[name] = sd
    end
    local src = la.newSource(sd, "static")
    src:setVolume(settings.sfx)
    src:play()
    liveSources[#liveSources + 1] = src
    if #liveSources > 24 then
        for i = #liveSources, 1, -1 do
            if not liveSources[i]:isPlaying() then table.remove(liveSources, i) end
        end
    end
end

local YO = { 293.66, 329.63, 392.0, 440.0, 493.88, 587.33, 659.25, 783.99, 880.0, 987.77 }
local pluckCache = {}
local music = { t = 0, step = 0, idx = 4 }

local function musicNote(freq, vol, dur)
    local key = floor(freq)
    local sd = pluckCache[key]
    if not sd then
        sd = pluckData(freq, dur or 1.3)
        pluckCache[key] = sd
    end
    local src = la.newSource(sd, "static")
    src:setVolume(vol * settings.music)
    src:play()
    liveSources[#liveSources + 1] = src
end

local drumSd = nil
local function musicDrum(vol)
    if not drumSd then
        drumSd = soundData(0.32, function(t)
            local f = 82 - 40 * t / 0.32
            return (sin(t * f * 2 * pi) * 0.8 + (math.random() * 2 - 1) * 0.15) * math.exp(-9 * t)
        end)
    end
    local src = la.newSource(drumSd, "static")
    src:setVolume(vol * settings.music)
    src:play()
    liveSources[#liveSources + 1] = src
end

local fluteSd = {}
local function musicFlute(freq, vol)
    local key = floor(freq)
    local sd = fluteSd[key]
    if not sd then
        sd = soundData(1.9, function(t)
            local vib = 1 + 0.006 * sin(t * 5.2 * 2 * pi)
            local env = min(1, t / 0.25) * min(1, (1.9 - t) / 0.5)
            return (sin(t * freq * vib * 2 * pi) * 0.5 + (math.random() * 2 - 1) * 0.02) * env
        end)
        fluteSd[key] = sd
    end
    local src = la.newSource(sd, "static")
    src:setVolume(vol * settings.music)
    src:play()
    liveSources[#liveSources + 1] = src
end

function Audio.update(dt)
    if not settings or settings.music <= 0 then return end
    local night = runActive and (M.state.clock >= 20 * 60 or M.state.clock < 6 * 60)
    local beat = night and 0.62 or 0.44
    music.t = music.t + dt
    if music.t >= beat then
        music.t = music.t - beat
        music.step = music.step + 1
        if random() < 0.55 then
            music.idx = min(#YO, max(1, music.idx + random(-2, 2)))
            local f = YO[music.idx] * (night and 0.5 or 1)
            musicNote(f, 0.5 + random() * 0.2)
        end
        if music.step % 8 == 0 then musicDrum(0.35) end
        if music.step % 16 == 4 and random() < 0.6 then
            musicFlute(YO[random(1, 5)] * 0.5, 0.3)
        end
    end
    for i = #liveSources, 1, -1 do
        if not liveSources[i]:isPlaying() then
            liveSources[i]:release()
            table.remove(liveSources, i)
        end
    end
end

audio = Audio

-- ============================================================
-- МЕЛКИЕ ХЕЛПЕРЫ UI
-- ============================================================

local function vx(mx) return (mx - OX) / U end
local function vy(my) return (my - OY) / U end

local function uiReset()
    ui.buttons = {}
    ui.areas = {}
    ui.nav = nil
end

local function rect(x, y, w, h, r, g, b, a)
    lg.setColor(r, g, b, a or 1)
    lg.rectangle("fill", OX + x * U, OY + y * U, w * U, h * U)
    lg.setColor(1, 1, 1, 1)
end

local function frameRect(x, y, w, h, r, g, b, a)
    lg.setColor(r, g, b, a or 1)
    lg.setLineWidth(max(1, U))
    lg.rectangle("line", OX + x * U, OY + y * U, w * U, h * U)
    lg.setColor(1, 1, 1, 1)
end

local function img(image, x, y, s, r, g, b, a)
    lg.setColor(r or 1, g or 1, b or 1, a or 1)
    lg.draw(image, OX + x * U, OY + y * U, 0, U * (s or 1))
    lg.setColor(1, 1, 1, 1)
end

local function txt(str, x, y, font, r, g, b, a, align, width)
    lg.setFont(font or fonts.small)
    lg.setColor(r or 0.16, g or 0.14, b or 0.13, a or 1)
    if align and width then
        lg.printf(str, OX + x * U, OY + y * U, width * U, align)
    else
        lg.print(str, OX + x * U, OY + y * U)
    end
    lg.setColor(1, 1, 1, 1)
end

local function txtShadow(str, x, y, font, r, g, b, align, width)
    txt(str, x + 1, y + 1, font, 0, 0, 0, 0.5, align, width)
    txt(str, x, y, font, r, g, b, 1, align, width)
end

local function wrapLines(str, font, width)
    local w, lines = font:getWrap(str, width * U)
    return lines
end

local function paperPanel(x, y, w, h, title)
    rect(x + 2, y + 3, w, h, 0, 0, 0, 0.35)
    local p = T.ui.paper
    for py = 0, h - 1, 32 do
        for px = 0, w - 1, 32 do
            local dw, dh = min(32, w - px), min(32, h - py)
            lg.setColor(1, 1, 1, 1)
            lg.draw(p, OX + (x + px) * U, OY + (y + py) * U, 0, U, U,
                0, 0)
        end
    end
    rect(x, y, w, 3, 0.42, 0.26, 0.15)
    rect(x, y + h - 3, w, 3, 0.42, 0.26, 0.15)
    rect(x, y, 3, h, 0.42, 0.26, 0.15)
    rect(x + w - 3, y, 3, h, 0.42, 0.26, 0.15)
    frameRect(x + 3, y + 3, w - 6, h - 6, 0.66, 0.52, 0.24, 0.8)
    if title then
        rect(x + 10, y - 8, #title * 7 + 20, 16, 0.75, 0.22, 0.17)
        txt(title, x + 20, y - 6, fonts.mid, 0.96, 0.92, 0.82)
    end
end

local function button(x, y, w, h, label, cb, opts)
    opts = opts or {}
    local mx, my = vx(lm.getX()), vy(lm.getY())
    local hover = mx >= x and mx <= x + w and my >= y and my <= y + h
    local enabled = opts.enabled ~= false
    local sel = opts.selected
    if enabled and (hover or sel) then
        rect(x, y, w, h, 0.85, 0.71, 0.29, 0.95)
        frameRect(x, y, w, h, 0.66, 0.52, 0.18)
    else
        rect(x, y, w, h, 0.88, 0.83, 0.7, enabled and 0.9 or 0.5)
        frameRect(x, y, w, h, 0.55, 0.45, 0.3, 0.7)
    end
    local tr = enabled and 0.16 or 0.5
    txt(label, x, y + h / 2 - 6, opts.font or fonts.small, tr, tr * 0.9, tr * 0.85, 1, "center", w)
    if enabled and cb then
        ui.buttons[#ui.buttons + 1] = { x = x, y = y, w = w, h = h, cb = cb, right = opts.right }
    end
    return hover
end

local function bar(x, y, w, h, frac, r, g, b)
    rect(x, y, w, h, 0.2, 0.18, 0.16, 0.8)
    rect(x + 1, y + 1, (w - 2) * min(1, max(0, frac)), h - 2, r, g, b)
    frameRect(x, y, w, h, 0.1, 0.09, 0.08, 0.9)
end

local function heartsRow(x, y, hearts, scale)
    scale = scale or 1
    for i = 1, 10 do
        local im
        if hearts >= i then im = T.ui.heart
        elseif hearts >= i - 0.5 then im = T.ui.heart_half
        else im = T.ui.heart_empty end
        img(im, x + (i - 1) * 14 * scale, y, scale)
    end
end

local function itemIcon(id, x, y, s)
    img(T.getIcon(id), x, y, s or 1)
end

local function itemName(id)
    local it = M.ITEMS[id]
    return it and it.name or id
end

local function toast(text, kind)
    toasts[#toasts + 1] = { text = text, t = 0, kind = kind or "info" }
    if #toasts > 5 then table.remove(toasts, 1) end
    if kind == "bad" then Audio.play("error") end
end

local function bonusText(bonus)
    local names = {
        sell = "цены продажи", energy = "макс. энергия", cost = "экономия энергии",
        grow = "рост культур", fish = "редкая рыба", mine = "удача в шахте",
        gift = "сила подарков", speed = "скорость", water = "лейка", discount = "скидки"
    }
    local parts = {}
    for k, v in pairs(bonus) do
        if k == "energy" or k == "water" or k == "gift" then
            parts[#parts + 1] = "+" .. v .. " " .. (names[k] or k)
        else
            parts[#parts + 1] = "+" .. floor(v * 100) .. "% " .. (names[k] or k)
        end
    end
    return table.concat(parts, ", ")
end

local function pushAchievements(list)
    for _, a in ipairs(list) do
        achQueue[#achQueue + 1] = a
    end
end

local function scheduleCheck()
    checkTimer = 0.15
end

local function runChecks()
    local newM = M.checkMechanics()
    for _, m in ipairs(newM) do
        toast("Механика открыта: " .. m.name .. " (" .. (M.state.stats.mechUnlocked or 0) .. "/100)")
    end
    local newA = M.checkAchievements()
    if #newA > 0 then pushAchievements(newA) end
    local st = M.checkStory()
    if st then
        toast("Сюжет: «" .. st.name .. "» выполнен! +" .. st.reward .. " ¥", "good")
        Audio.play("quest")
    end
end

-- ============================================================
-- ЧАСТИЦЫ
-- ============================================================

local function spawnP(img2, x, y, vx2, vy2, life, opts)
    if #particles > 160 then return end
    opts = opts or {}
    particles[#particles + 1] = {
        img = img2, x = x, y = y, vx = vx2, vy = vy2, life = life, t = 0,
        rot = opts.rot or 0, vr = opts.vr or 0, g = opts.g or 0,
        fade = opts.fade ~= false, screen = opts.screen or false, add = opts.add or false
    }
end

local function burst(img2, x, y, n, speed, life)
    for i = 1, n do
        local a = random() * 2 * pi
        local sp = speed * (0.4 + random() * 0.6)
        spawnP(img2, x, y, cos(a) * sp, sin(a) * sp - 20, life, { vr = random() * 4 - 2, g = 60 })
    end
end

local function updateParticles(dt)
    for i = #particles, 1, -1 do
        local p = particles[i]
        p.t = p.t + dt
        p.vy = p.vy + p.g * dt
        p.x = p.x + p.vx * dt
        p.y = p.y + p.vy * dt
        p.rot = p.rot + p.vr * dt
        if p.t >= p.life then table.remove(particles, i) end
    end
end

local function drawParticles(screenSpace)
    for _, p in ipairs(particles) do
        if p.screen == screenSpace then
            local a = p.fade and (1 - p.t / p.life) or 1
            if p.add then lg.setBlendMode("add") end
            lg.setColor(1, 1, 1, a)
            if screenSpace then
                lg.draw(p.img, OX + p.x * U, OY + p.y * U, p.rot, U, U, p.img:getWidth() / 2, p.img:getHeight() / 2)
            else
                lg.draw(p.img, p.x, p.y, p.rot, 1, 1, p.img:getWidth() / 2, p.img:getHeight() / 2)
            end
            lg.setBlendMode("alpha")
            lg.setColor(1, 1, 1, 1)
        end
    end
end

local function ambientParticles(dt, mapName)
    if mapName ~= "world" then return end
    local s = M.state
    if s.season == 1 and random() < dt * 6 then
        spawnP(random() < 0.5 and T.particles.petal or T.particles.petal_small,
            cam.x + random() * VW, cam.y - 10, 12 + random() * 18, 22 + random() * 16,
            9, { vr = random() * 3 - 1.5, fade = false })
    end
    if s.season == 3 and random() < dt * 3 then
        spawnP(T.particles.leaf, cam.x + random() * VW, cam.y - 10,
            16 + random() * 20, 26 + random() * 14, 9, { vr = random() * 4 - 2, fade = false })
    end
    local hour = floor(s.clock / 60) % 24
    if s.season == 2 and (hour >= 20 or hour < 5) and random() < dt * 4 then
        spawnP(T.particles.firefly, cam.x + random() * VW, cam.y + random() * VH,
            random() * 16 - 8, random() * 10 - 5, 4, { add = true })
    end
    if random() < dt * 5 then
        spawnP(T.particles.steam, 55 * 32 + random() * 200, 110 * 32 + random() * 80,
            random() * 6 - 3, -14 - random() * 8, 3, { add = false })
    end
end

-- ============================================================
-- СЦЕНЫ: ПЕРЕХОДЫ, НОВАЯ ИГРА, ЗАГРУЗКА, СОХРАНЕНИЕ
-- ============================================================

local function setScene(s, cb)
    fadeDir = 1
    fadeCb = function()
        game_state = s
        if cb then cb() end
    end
end

local function placePlayer(tx, ty)
    player.x = (tx + 0.5) * 32
    player.y = (ty + 1) * 32 - 4
    player.dir = 1
    player.frame = 1
end

local function snapCamera(map)
    cam.x = min(max(0, player.x - VW / 2), map.w * 32 - VW)
    cam.y = min(max(0, player.y - VH / 2), map.h * 32 - VH)
    if map.w * 32 < VW then cam.x = (map.w * 32 - VW) / 2 end
    if map.h * 32 < VH then cam.y = (map.h * 32 - VH) / 2 end
end

local function newGame()
    M.state = M.newState()
    W.generate(os.time() % 1000000)
    NPC.init()
    M.init()
    placePlayer(W.spawn.x, W.spawn.y)
    snapCamera(W.map)
    runActive = true
    fishing = nil
    waypoint = nil
    particles = {}
    setScene("WORLD")
    toast("Добро пожаловать в Коморэби! 15 семян и 500 ¥ — начало пути.", "good")
    toast("Сюжет: «" .. M.STORY[1].name .. "». Поле — прямо за домом.")
end

local function canContinue()
    local db = M.SQLite.read(M.SAVE_FILE)
    if not db or not db.meta then return false end
    for _, r in ipairs(db.meta) do
        if r[1] == "parts" and tonumber(r[2]) and tonumber(r[2]) > 0 then return true end
    end
    return false
end

local function refreshSaveInfo()
    saveInfo = nil
    local db = M.SQLite.read(M.SAVE_FILE)
    if db and db.meta then
        local day, money, saved
        for _, r in ipairs(db.meta) do
            if r[1] == "day" then day = r[2] end
            if r[1] == "money" then money = r[2] end
            if r[1] == "saved" then saved = r[2] end
        end
        if day then saveInfo = { day = day, money = money, saved = saved } end
    end
end

local function continueGame()
    if not M.load() then
        toast("Сохранение не найдено или повреждено", "bad")
        return false
    end
    runActive = true
    fishing = nil
    waypoint = nil
    particles = {}
    local pos = M.state.playerPos
    if pos and pos.scene == "HOUSE_INTERIOR" then
        placePlayer(pos.tx, pos.ty)
        snapCamera(W.interior)
        setScene("HOUSE_INTERIOR")
    elseif pos and pos.scene == "MINE" then
        W.generateMine(M.state.mineLevel or 1, W.seed or 20260)
        placePlayer(W.mine.spawn.x, W.mine.spawn.y)
        snapCamera(W.mine)
        setScene("MINE")
    else
        if pos then placePlayer(pos.tx, pos.ty) else placePlayer(W.spawn.x, W.spawn.y) end
        snapCamera(W.map)
        setScene("WORLD")
    end
    toast("Сохранение загружено из SQLite. День " .. M.state.day .. ", " .. M.state.money .. " ¥", "good")
    return true
end

local function currentSceneName()
    if game_state == "HOUSE_INTERIOR" then return "HOUSE_INTERIOR" end
    if game_state == "MINE" then return "MINE" end
    return "WORLD"
end

local function saveGame(silent)
    if not runActive then return end
    M.state.playerPos = {
        scene = currentSceneName(),
        tx = floor(player.x / 32), ty = floor(player.y / 32)
    }
    if M.save() then
        if not silent then toast("Сохранено в SQLite ✓ (F5)", "good") Audio.play("coin") end
        refreshSaveInfo()
    else
        toast("Ошибка записи сохранения", "bad")
    end
end

-- ============================================================
-- ИНСТРУМЕНТЫ И ВЗАИМОДЕЙСТВИЕ
-- ============================================================

local function playerTile()
    return floor(player.x / 32), floor(player.y / 32)
end

local function facingTile()
    local tx, ty = playerTile()
    local d = DIRV[player.dir]
    return tx + d[1], ty + d[2]
end

local function objAt(m, x, y)
    local k = x + y * m.w
    if m.solidObj[k] then return m.solidObj[k] end
    local bk = floor(x / W.BUCKET) + floor(y / W.BUCKET) * 64
    local list = m.buckets[bk]
    if list then
        for _, o in ipairs(list) do
            if o.alive and x >= o.x and x < o.x + o.w and y >= o.y and y < o.y + o.h then
                return o
            end
        end
    end
    return nil
end

local function activeMap()
    if game_state == "HOUSE_INTERIOR" then return W.interior end
    if game_state == "MINE" then return W.mine end
    return W.map
end

local function toolId(slotItem)
    if slotItem == "hoe" then return M.state.tools.hoe >= 2 and "hoe_gold" or "hoe" end
    if slotItem == "can" then return M.state.tools.can >= 2 and "can_jade" or "can" end
    if slotItem == "sickle" then return M.state.tools.sickle >= 2 and "sickle_gold" or "sickle" end
    if slotItem == "axe" then return M.state.tools.axe >= 2 and "axe_gold" or "axe" end
    if slotItem == "pick" then return M.state.tools.pick >= 2 and "pick_gold" or "pick" end
    if slotItem == "rod" then return M.state.tools.rod >= 2 and "rod_gold" or "rod" end
    return slotItem
end

local function startFishing(tx, ty, zone)
    if not M.spendEnergy(4) then toast("Нет энергии для рыбалки", "bad") return end
    fishing = { x = tx, y = ty, zone = zone, phase = "wait", t = 1.2 + random() * 2.8 }
    Audio.play("splash")
    spawnP(T.animFrame("splash", 0), (tx + 0.5) * 32, (ty + 0.5) * 32, 0, 0, 0.5)
end

local function hookFish()
    if not fishing then return end
    if fishing.phase == "bite" then
        local fid = M.rollFish(fishing.zone)
        if fid then
            toast("Поймано: " .. M.FISH[fid].name .. "!", "good")
            Audio.play("catch")
            burst(T.particles.sparkle, player.x, player.y - 20, 6, 60, 0.7)
        else
            toast("Пустой крючок…")
        end
        fishing = nil
        scheduleCheck()
    else
        toast("Рано! Дождитесь поклёвки «!»")
        fishing = nil
    end
end

local function useTool()
    if fishing then hookFish() return end
    local slot = M.state.hotbar[M.state.sel]
    if not slot then toast("Пустой слот") return end
    local id = toolId(slot)
    local fx, fy = facingTile()
    local m = activeMap()
    if id == "hoe" or id == "hoe_gold" then
        if game_state ~= "WORLD" then toast("Грядки — на поле поместья") return end
        local n, err = 0, nil
        local r = (id == "hoe_gold") and 1 or 0
        for dy = -r, r do
            for dx = -r, r do
                local ok, e = M.till(fx + dx, fy + dy)
                if ok then n = n + 1 else err = e end
            end
        end
        if n > 0 then
            Audio.play("till")
            burst(T.particles.dust, (fx + 0.5) * 32, (fy + 0.5) * 32, 5, 40, 0.5)
            scheduleCheck()
        else
            toast(err or "Здесь нельзя копать", "bad")
        end
        return
    end
    if id == "can" or id == "can_jade" then
        local n, err = 0, nil
        local r = (id == "can_jade") and 1 or 0
        for dx = -r, r do
            local ok, e = M.waterTile(fx + dx, fy)
            if ok then n = n + 1 else err = e end
        end
        if n > 0 then
            Audio.play("water")
            burst(T.particles.drop, (fx + 0.5) * 32, (fy + 0.5) * 32, 6, 50, 0.5)
            scheduleCheck()
        else
            toast(err or "Нечего поливать", "bad")
        end
        return
    end
    if id == "sickle" or id == "sickle_gold" then
        local n = 0
        local r = (id == "sickle_gold") and 1 or 0
        for dy = -r, r do
            for dx = -r, r do
                local ok = M.harvest(fx + dx, fy + dy)
                if ok then n = n + 1 end
            end
        end
        if n > 0 then
            Audio.play("harvest")
            burst(T.particles.sparkle, (fx + 0.5) * 32, (fy + 0.5) * 32, 5, 50, 0.6)
            toast("Собрано культур: " .. n, "good")
            scheduleCheck()
            return
        end
        local o = objAt(m, fx, fy)
        if o then
            local kind = W.OBJ[o.type].kind
            if kind == "lotus" or kind == "shiitake" or kind == "herb" then
                local ok, what = M.collectPickup(o)
                if ok then
                    Audio.play("harvest")
                    toast("Собрано: " .. itemName(what), "good")
                    scheduleCheck()
                    return
                end
            elseif kind == "tree" or kind == "bamboo" then
                toast("Нужен топор (слот 4)") return
            elseif kind == "ore" or kind == "rock" then
                toast("Нужна кирка (слот 5)") return
            end
        end
        toast("Здесь нечего собирать")
        return
    end
    if id == "axe" or id == "axe_gold" then
        local o = objAt(m, fx, fy)
        if o and W.OBJ[o.type].kind and (W.OBJ[o.type].kind == "tree" or W.OBJ[o.type].kind == "bamboo") then
            local ok, res = M.chop(o)
            if ok then
                if res == "fell" then
                    Audio.play("fell")
                    burst(T.particles.leaf, (fx + 0.5) * 32, (fy + 0.5) * 32, 8, 60, 0.8)
                    toast(o.type == "bamboo" and "Бамбук ×2" or "Древесина ×4", "good")
                    scheduleCheck()
                else
                    Audio.play("chop")
                    burst(T.particles.dust, (fx + 0.5) * 32, (fy + 0.5) * 32, 3, 30, 0.4)
                end
            else
                toast(res or "Нет энергии", "bad")
            end
        else
            toast("Перед вами нет дерева или бамбука")
        end
        return
    end
    if id == "pick" or id == "pick_gold" then
        local o = objAt(m, fx, fy)
        if o and W.OBJ[o.type].kind and (W.OBJ[o.type].kind == "ore" or W.OBJ[o.type].kind == "rock") then
            local ok, res, amount = M.mineNode(o)
            if ok then
                if res == "hit" then
                    Audio.play("pick")
                    burst(T.particles.dust, (fx + 0.5) * 32, (fy + 0.5) * 32, 3, 30, 0.4)
                else
                    Audio.play("ore")
                    burst(T.particles.sparkle, (fx + 0.5) * 32, (fy + 0.5) * 32, 4, 40, 0.5)
                    toast(itemName(res) .. " ×" .. amount, "good")
                    scheduleCheck()
                end
            else
                toast(res or "Нет энергии", "bad")
            end
        else
            toast("Перед вами нет руды или камня")
        end
        return
    end
    if id == "rod" or id == "rod_gold" then
        if game_state ~= "WORLD" then toast("Рыбалка — на реке, в море или пруду") return end
        local zone = M.fishZoneAt(fx, fy)
        if zone then
            startFishing(fx, fy, zone)
        else
            toast("Перед вами нет воды (река/море/пруд)")
        end
        return
    end
    if id:sub(1, 5) == "seed_" then
        if game_state ~= "WORLD" then toast("Сажать можно на поле поместья") return end
        local ok, err = M.plant(fx, fy, id)
        if ok then
            Audio.play("plant")
            scheduleCheck()
        else
            toast(err, "bad")
        end
        return
    end
    if id == "fertilizer" then
        local ok = M.fertilize(fx, fy)
        if ok then toast("Грядка удобрена (+50% роста)", "good") scheduleCheck()
        else toast("Нет удобрения или грядка уже удобрена", "bad") end
        return
    end
    local it = M.ITEMS[id]
    if it and it.energy > 0 then
        local ok, gain = M.eat(id)
        if ok then
            toast("Съедено: " .. it.name .. " (+" .. gain .. " энергии)", "good")
            Audio.play("harvest")
        else
            toast("Нет предмета", "bad")
        end
        return
    end
    toast("Предмет «" .. itemName(id) .. "»: подарки — через диалог (E), продажа — в лавках")
end

local function nearestAnimal(maxDist)
    local best, bestD = nil, maxDist
    for _, a in ipairs(W.animals) do
        if a.kind ~= "fish_shadow" and a.kind ~= "koi" and a.kind ~= "butterfly" then
            local d = sqrt((a.x - player.x) ^ 2 + (a.y - player.y) ^ 2)
            if d < bestD then bestD = d best = a end
        end
    end
    return best
end

local function openDialog(n)
    dialog.npc = n
    dialog.page = "main"
    dialog.sel = 1
    dialog.giftOffset = 0
    local line = NPC.talk(n)
    dialog.text = n.name .. ": «" .. line .. "»"
    Audio.play("talk")
    returnState = game_state
    game_state = "DIALOG_NPC"
    scheduleCheck()
end

local function openShop(mode, lot)
    shop.mode = mode
    shop.tab = 1
    shop.offset = 0
    shop.lot = lot
    returnState = game_state
    game_state = "SHOP_AND_TRADE"
    Audio.play("click")
end

local function doSleep(note)
    Audio.play("sleep")
    summary = M.sleep()
    summaryNote = note
    runChecks()
    game_state = "SLEEP_SUMMARY"
    placePlayer(3, 6)
    snapCamera(W.interior)
end

local function interact()
    if fishing then hookFish() return end
    local m = activeMap()
    local fx, fy = facingTile()
    local ptx, pty = playerTile()
    if game_state == "WORLD" then
        local n = NPC.nearest(player.x, player.y, 46)
        if n then openDialog(n) return end
        local a = nearestAnimal(42)
        if a then
            M.petAnimal(a.kind)
            Audio.play("pet")
            burst(T.ui.heart, player.x, player.y - 24, 3, 40, 0.8)
            local names = { kitsune = "Кицунэ мурлычет от удовольствия", tanuki = "Тануки хлопает по животу", cow = "Корова вагю довольна", chicken = "Курочка кудахчет" }
            toast(names[a.kind] or "Поглажено!", "good")
            scheduleCheck()
            return
        end
    end
    local it = W.interactAt(m, fx, fy) or W.interactAt(m, ptx, pty)
    if not it and game_state == "WORLD" then
        if W.tileAt(m, fx, fy) == W.ID.water_onsen then
            M.bath()
            Audio.play("water")
            burst(T.particles.steam, player.x, player.y - 16, 8, 30, 1.2)
            toast("Онсэн: энергия полностью восстановлена!", "good")
            scheduleCheck()
            return
        end
    end
    if not it then
        toast("Здесь не с чем взаимодействовать")
        return
    end
    local k = it.kind
    if k == "player_home" then
        Audio.play("door")
        setScene("HOUSE_INTERIOR", function()
            placePlayer(W.interiorSpawn.x, W.interiorSpawn.y)
            snapCamera(W.interior)
        end)
    elseif k == "exit_house" then
        Audio.play("door")
        setScene("WORLD", function()
            placePlayer(120, 120)
            snapCamera(W.map)
        end)
    elseif k == "futon" then
        doSleep(nil)
    elseif k == "chest" then
        openShop("chest")
    elseif k == "stove" or k == "table" then
        openShop("cook")
    elseif k == "well" then
        M.refillCan()
        Audio.play("water")
        toast("Лейка наполнена: " .. M.state.water .. "/" .. M.waterCap(), "good")
    elseif k == "bin" then
        openShop("bin")
    elseif k == "board" then
        openShop("board")
    elseif k == "shop" then
        openShop(it.shop)
    elseif k == "mine" then
        Audio.play("door")
        setScene("MINE", function()
            W.generateMine(M.state.mineLevel or 1, W.seed or 20260)
            placePlayer(W.mine.spawn.x, W.mine.spawn.y)
            snapCamera(W.mine)
            M.state.stats.mineDepth = max(M.state.stats.mineDepth or 0, M.state.mineLevel or 1)
        end)
    elseif k == "mine_up" then
        Audio.play("door")
        local lvl = W.mine.level or 1
        if lvl <= 1 then
            setScene("WORLD", function()
                placePlayer(134, 37)
                snapCamera(W.map)
                M.state.mineLevel = 1
            end)
        else
            M.state.mineLevel = lvl - 1
            W.generateMine(lvl - 1, W.seed or 20260)
            placePlayer(W.mine.down.x, W.mine.down.y + 1)
            snapCamera(W.mine)
            toast("Шахта: уровень " .. (lvl - 1))
        end
    elseif k == "mine_down" then
        Audio.play("door")
        local lvl = (W.mine.level or 1) + 1
        M.state.mineLevel = lvl
        M.state.stats.mineDepth = max(M.state.stats.mineDepth or 0, lvl)
        W.generateMine(lvl, W.seed or 20260)
        placePlayer(W.mine.spawn.x, W.mine.spawn.y)
        snapCamera(W.mine)
        toast("Шахта: уровень " .. lvl .. ". Чем глубже — тем богаче руда.")
        scheduleCheck()
    elseif k == "sign" or k == "lot" then
        if k == "lot" and it.lot then
            openShop("kenji", it.lot)
        else
            msgBox = { text = it.text or "Указатель", title = "Деревянный указатель" }
            Audio.play("click")
        end
    elseif k == "shrine" or k == "torii" then
        if M.state.stats.prayedDay == M.state.day then
            toast("Вы уже молились сегодня. Боги услышат вас завтра.")
        else
            local ok = M.pray()
            if ok then
                M.state.stats.prayedDay = M.state.day
                Audio.play("gift")
                burst(T.particles.sparkle, player.x, player.y - 24, 8, 50, 1)
                toast("Молитва услышана: удача +15% на сегодня, +1 репутация", "good")
                scheduleCheck()
            else
                toast("Нет сил даже на молитву…", "bad")
            end
        end
    elseif k == "coop" then
        local ok, err = M.feedAnimals()
        if ok then
            toast("Животные накормлены! Утром будут яйца и молоко.", "good")
            Audio.play("pet")
            scheduleCheck()
        else
            toast(err, "bad")
        end
    else
        toast("Здесь пока нечего делать")
    end
end

local function computePrompt()
    promptText = nil
    if fishing then
        promptText = fishing.phase == "bite" and "!!! КЛЮЁТ — Пробел/ЛКМ/E !!!" or "Рыбалка: ждите поклёвку…"
        return
    end
    local m = activeMap()
    local fx, fy = facingTile()
    local ptx, pty = playerTile()
    if game_state == "WORLD" then
        local n = NPC.nearest(player.x, player.y, 46)
        if n then promptText = "E: Поговорить — " .. n.name .. " (" .. n.prof .. ")" return end
        local a = nearestAnimal(42)
        if a then promptText = "E: Погладить (" .. a.kind .. ")" return end
    end
    local it = W.interactAt(m, fx, fy) or W.interactAt(m, ptx, pty)
    if it then
        local labels = {
            player_home = "E: Войти в дом", exit_house = "E: Выйти на улицу",
            futon = "E: Спать (итоги дня + автосохранение)", chest = "E: Сундук",
            stove = "E: Кухня — готовить", table = "E: Кухня — готовить",
            well = "E: Наполнить лейку", bin = "E: Ящик отгрузки",
            board = "E: Доска объявлений", mine = "E: Войти в шахту",
            mine_up = "E: Подняться / выйти", mine_down = "E: Спуститься глубже",
            sign = "E: Прочитать указатель", lot = "E: Участок — бюро «Кэндзи»",
            shrine = "E: Помолиться", torii = "E: Помолиться", coop = "E: Покормить животных"
        }
        if it.kind == "shop" then
            local shopNames = { haru = "Лавка «Хару»", tetsu = "Кузница «Тэцу»", itiban = "Суши-бар «Итибан»", kenji = "Бюро «Кэндзи»" }
            promptText = "E: " .. (shopNames[it.shop] or "Лавка")
        else
            promptText = labels[it.kind]
        end
        return
    end
    if game_state == "WORLD" and W.tileAt(m, fx, fy) == W.ID.water_onsen then
        promptText = "E: Искупаться в онсэне (энергия)"
    end
end

-- ============================================================
-- ОБНОВЛЕНИЕ ИГРОВОГО ПРОЦЕССА
-- ============================================================

local function collideMove(m, nx, ny)
    local function blocked(px, py)
        return W.isSolid(m, floor((px - 7) / 32), floor((py - 3) / 32))
            or W.isSolid(m, floor((px + 7) / 32), floor((py - 3) / 32))
            or W.isSolid(m, floor((px - 7) / 32), floor((py - 12) / 32))
            or W.isSolid(m, floor((px + 7) / 32), floor((py - 12) / 32))
    end
    local moved = false
    if not blocked(nx, player.y) then player.x = nx moved = true end
    if not blocked(player.x, ny) then player.y = ny moved = true end
    return moved
end

local function updatePlay(dt)
    local m = activeMap()
    local dx, dy = 0, 0
    if lk.isDown("w", "up") then dy = -1 end
    if lk.isDown("s", "down") then dy = 1 end
    if lk.isDown("a", "left") then dx = -1 end
    if lk.isDown("d", "right") then dx = 1 end
    local run = lk.isDown("lshift", "rshift")
    local speed = (run and 150 or 90) * (1 + (M.state.bonuses.speed or 0))
    player.moving = (dx ~= 0 or dy ~= 0)
    if player.moving then
        if fishing then fishing = nil toast("Рыбалка прервана движением") end
        local len = sqrt(dx * dx + dy * dy)
        local nx = player.x + dx / len * speed * dt
        local ny = player.y + dy / len * speed * dt
        collideMove(m, nx, ny)
        if abs(dx) > abs(dy) then
            player.dir = dx > 0 and 3 or 2
        else
            player.dir = dy > 0 and 1 or 4
        end
        player.animT = player.animT + dt * (run and 11 or 7)
        player.frame = floor(player.animT) % 4 + 1
        stepAcc = stepAcc + speed * dt
        if stepAcc >= 32 then
            M.bump("steps", floor(stepAcc / 32))
            stepAcc = stepAcc % 32
            Audio.play("step")
        end
    else
        player.frame = 1
    end
    -- камера
    local tx = min(max(0, player.x - VW / 2), max(0, m.w * 32 - VW))
    local ty = min(max(0, player.y - VH / 2), max(0, m.h * 32 - VH))
    if m.w * 32 < VW then tx = (m.w * 32 - VW) / 2 end
    if m.h * 32 < VH then ty = (m.h * 32 - VH) / 2 end
    cam.x = cam.x + (tx - cam.x) * min(1, dt * 8)
    cam.y = cam.y + (ty - cam.y) * min(1, dt * 8)
    -- время
    local res = M.tick(dt)
    if res == "collapse" then
        doSleep("Вы уснули от усталости прямо на ногах…")
        return
    end
    if game_state == "WORLD" then
        NPC.update(dt, M.state.clock, player.x, player.y)
        W.update(dt, time)
        ambientParticles(dt, "world")
        if waypoint then
            local d = sqrt((waypoint.x * 32 - player.x) ^ 2 + (waypoint.y * 32 - player.y) ^ 2)
            if d < 48 then
                toast("Вы прибыли: " .. (waypoint.name or "цель"), "good")
                waypoint = nil
            end
        end
    end
    -- рыбалка
    if fishing then
        fishing.t = fishing.t - dt
        if fishing.phase == "wait" and fishing.t <= 0 then
            fishing.phase = "bite"
            fishing.t = 0.9
            Audio.play("bite")
        elseif fishing.phase == "bite" and fishing.t <= 0 then
            toast("Рыба сорвалась…", "bad")
            fishing = nil
        end
    end
    computePrompt()
    checkTimer = checkTimer - dt
    if checkTimer <= 0 then
        checkTimer = 0.8
        runChecks()
    end
    M.state.stats.moneyPeak = max(M.state.stats.moneyPeak or 0, M.state.money)
end

-- ============================================================
-- ОТРИСОВКА МИРА (В CANVAS 640x360, FRUSTUM CULLING)
-- ============================================================

local function nightAlpha()
    local c = M.state.clock
    local h = c / 60
    if h >= 6 and h < 17 then return 0, 0 end
    if h >= 17 and h < 20 then return (h - 17) / 3 * 0.35, 1 end
    if h >= 20 and h < 24 then return 0.35 + (h - 20) / 4 * 0.25, 2 end
    return 0.6, 2
end

local function drawWorldScene(m, kind)
    lg.setCanvas(worldCanvas)
    lg.clear(0.07, 0.08, 0.1, 1)
    lg.push()
    lg.translate(-floor(cam.x), -floor(cam.y))
    local x0, y0, x1, y1 = W.drawTiles(m, cam, time)
    -- грядки с культурами
    if kind == "world" then
        for k, c in pairs(M.state.crops) do
            local cx2, cy2 = k:match("(%d+):(%d+)")
            cx2, cy2 = tonumber(cx2), tonumber(cy2)
            if cx2 >= x0 and cx2 <= x1 and cy2 >= y0 and cy2 <= y1 then
                local im = T.cropStage(c.id, c.stage)
                if im then lg.draw(im, cx2 * 32, cy2 * 32) end
                if c.fert then
                    lg.setColor(0.85, 0.7, 0.3, 0.5)
                    lg.rectangle("fill", cx2 * 32 + 2, cy2 * 32 + 28, 4, 2)
                    lg.setColor(1, 1, 1, 1)
                end
            end
        end
        -- курсор цели
        local fx, fy = facingTile()
        local cursorOk = true
        local slot = M.state.hotbar[M.state.sel]
        if slot == "hoe" and W.tileAt(m, fx, fy) ~= W.ID.field then cursorOk = false end
        lg.draw(cursorOk and T.ui.tile_cursor or T.ui.tile_cursor_bad, fx * 32, fy * 32)
    end
    -- объекты + персонажи, сортировка по Y
    local list = W.collectVisible(m, cam, time, {})
    if kind == "world" then
        NPC.collect(cam, list)
    end
    list[#list + 1] = { img = T.particles.shadow, x = player.x - 12, y = player.y - 6, sy = player.y - 0.4 }
    list[#list + 1] = {
        img = T.player.sheet,
        quad = T.player.quads[player.dir][player.frame],
        x = player.x - 16, y = player.y - 28, sy = player.y
    }
    W.drawCollected(list)
    -- маркеры квестов NPC
    if kind == "world" then
        for _, n in ipairs(NPC.list) do
            if n.visible and n.x > cam.x - 32 and n.x < cam.x + cam.w + 32
                and n.y > cam.y - 32 and n.y < cam.y + cam.h + 32 then
                local mark = NPC.markerFor(n)
                if mark == "!" then
                    lg.draw(T.ui.quest_mark, n.x - 6, n.y - 46 + sin(time * 4 + n.id) * 2)
                elseif mark == "?" then
                    lg.setColor(0.4, 0.75, 0.35, 1)
                    lg.draw(T.ui.quest_mark, n.x - 6, n.y - 46 + sin(time * 4 + n.id) * 2)
                    lg.setColor(1, 1, 1, 1)
                end
                if n.married then
                    lg.draw(T.ui.heart, n.x - 6, n.y - 38)
                end
            end
        end
        -- поплавок
        if fishing then
            local bx = (fishing.x + 0.5) * 32
            local by = (fishing.y + 0.5) * 32 + sin(time * 3) * 2
            lg.draw(T.ui.bobber, bx - 4, by - 10)
            local rip = T.animFrame("splash", time)
            lg.setColor(1, 1, 1, 0.5)
            lg.draw(rip, bx - 12, by - 4)
            lg.setColor(1, 1, 1, 1)
            if fishing.phase == "bite" then
                lg.draw(T.ui.quest_mark, bx - 6, by - 30)
            end
        end
    end
    drawParticles(false)
    -- освещение и время суток
    if kind == "world" then
        local a, phase = nightAlpha()
        if a > 0 then
            if phase == 1 then
                lg.setColor(0.9, 0.5, 0.25, a * 0.6)
            else
                lg.setColor(0.08, 0.1, 0.25, a)
            end
            lg.rectangle("fill", cam.x, cam.y, VW, VH)
            lg.setColor(1, 1, 1, 1)
            if phase == 2 then
                lg.setBlendMode("add")
                lg.setColor(1, 1, 1, 0.5)
                lg.draw(T.particles.glow_warm, player.x - 96, player.y - 110, 0, 6, 6)
                lg.setColor(1, 1, 1, 1)
                lg.setBlendMode("alpha")
            end
        end
        -- погода
        local wth = M.state.weather
        if wth == "rain" or wth == "storm" then
            lg.setColor(0.55, 0.65, 0.85, wth == "storm" and 0.55 or 0.35)
            for i = 1, (wth == "storm" and 90 or 55) do
                local rx = cam.x + ((i * 97 + floor(time * 300)) % VW)
                local ry = cam.y + ((i * 61 + floor(time * 520)) % VH)
                lg.line(rx, ry, rx - 2, ry + 8)
            end
            lg.setColor(0.1, 0.15, 0.3, 0.15)
            lg.rectangle("fill", cam.x, cam.y, VW, VH)
            lg.setColor(1, 1, 1, 1)
        elseif wth == "snow" then
            lg.setColor(1, 1, 1, 0.8)
            for i = 1, 60 do
                local rx = cam.x + ((i * 83 + floor(time * 22 + sin(time + i) * 12)) % VW)
                local ry = cam.y + ((i * 47 + floor(time * 42)) % VH)
                lg.rectangle("fill", rx, ry, 2, 2)
            end
            lg.setColor(1, 1, 1, 1)
        end
    elseif kind == "mine" then
        lg.setColor(0.02, 0.02, 0.05, 0.68)
        lg.rectangle("fill", cam.x, cam.y, VW, VH)
        lg.setColor(1, 1, 1, 1)
        lg.setBlendMode("add")
        lg.setColor(1, 1, 1, 0.65)
        lg.draw(T.particles.glow_warm, player.x - 112, player.y - 128, 0, 7, 7)
        for _, o in ipairs(m.objs) do
            if o.type == "torch" and o.x * 32 > cam.x - 96 and o.x * 32 < cam.x + VW + 96
                and o.y * 32 > cam.y - 96 and o.y * 32 < cam.y + VH + 96 then
                lg.draw(T.particles.glow_warm, o.x * 32 - 80, o.y * 32 - 90, 0, 5.5, 5.5)
            end
        end
        lg.setColor(1, 1, 1, 1)
        lg.setBlendMode("alpha")
    elseif kind == "house" then
        lg.setColor(0.95, 0.75, 0.4, 0.08)
        lg.rectangle("fill", cam.x, cam.y, VW, VH)
        lg.setColor(1, 1, 1, 1)
        lg.setBlendMode("add")
        lg.setColor(1, 1, 1, 0.35)
        lg.draw(T.particles.glow_warm, 2 * 32 - 60, 5 * 32 - 70, 0, 5, 5)
        lg.setColor(1, 1, 1, 1)
        lg.setBlendMode("alpha")
    end
    lg.pop()
    lg.setCanvas()
    lg.setColor(1, 1, 1, 1)
    lg.draw(worldCanvas, OX, OY, 0, U, U)
end

-- ============================================================
-- HUD, ХОТБАР, ТРЕКЕР
-- ============================================================

local function drawHUD()
    local s = M.state
    -- левая панель: дата/время/погода/зона
    rect(6, 6, 168, 52, 0.96, 0.92, 0.82, 0.92)
    frameRect(6, 6, 168, 52, 0.42, 0.26, 0.15)
    txt("День " .. s.day .. " • " .. M.SEASONS[s.season] .. ", год " .. s.year, 12, 10, fonts.small)
    txt(M.timeString(), 12, 24, fonts.big, 0.75, 0.22, 0.17)
    local wnames = { sun = "Ясно", rain = "Дождь", storm = "Ливень", snow = "Снег" }
    txt(wnames[s.weather] or "Ясно", 70, 28, fonts.small)
    local ptx, pty = playerTile()
    local zone = game_state == "MINE" and ("Шахта, уровень " .. (W.mine and W.mine.level or 1))
        or game_state == "HOUSE_INTERIOR" and "Дом игрока"
        or W.zoneAt(ptx, pty)
    txt(zone, 12, 44, fonts.tiny, 0.4, 0.34, 0.26)
    -- правая панель: деньги/репутация/энергия/вода
    local rx = VW - 176
    rect(rx, 6, 170, 64, 0.96, 0.92, 0.82, 0.92)
    frameRect(rx, 6, 170, 64, 0.42, 0.26, 0.15)
    img(T.ui.coin, rx + 6, 10, 1)
    txt(s.money .. " ¥", rx + 24, 10, fonts.mid, 0.66, 0.5, 0.1)
    img(T.ui.star, rx + 100, 11, 1)
    txt("Реп. " .. s.rep, rx + 116, 10, fonts.small)
    img(T.ui.energy, rx + 7, 28, 1)
    local maxE = M.maxEnergy()
    local ef = s.energy / maxE
    bar(rx + 24, 30, 100, 8, ef, ef < 0.25 and 0.8 or 0.45, ef < 0.25 and 0.25 or 0.75, 0.3)
    txt(floor(s.energy) .. "/" .. maxE, rx + 128, 27, fonts.tiny)
    txt("Вода", rx + 6, 44, fonts.tiny)
    bar(rx + 34, 46, 90, 6, s.water / M.waterCap(), 0.35, 0.6, 0.85)
    txt(s.water .. "/" .. M.waterCap(), rx + 128, 42, fonts.tiny)
    -- трекер квестов
    local ty2 = 76
    local lines = {}
    local st = M.STORY[s.storyStage]
    if st then
        lines[#lines + 1] = { "Сюжет " .. s.storyStage .. "/15: " .. st.name, 0.75, 0.22, 0.17 }
    else
        lines[#lines + 1] = { "Сюжет завершён! Коморэби процветает.", 0.3, 0.55, 0.25 }
    end
    local taken, done = 0, 0
    for _, q in ipairs(s.daily) do
        if q.taken then taken = taken + 1 if q.done then done = done + 1 end end
    end
    lines[#lines + 1] = { "Доска: заказы " .. done .. "/" .. taken .. " (всего 3)", 0.3, 0.3, 0.3 }
    local personal = 0
    for _, n in ipairs(NPC.list) do if n.quest then personal = personal + 1 end end
    if personal > 0 then
        lines[#lines + 1] = { "Личные поручения: " .. personal .. " (J — журнал)", 0.3, 0.3, 0.3 }
    end
    rect(rx, ty2, 170, 8 + #lines * 12, 0.96, 0.92, 0.82, 0.85)
    frameRect(rx, ty2, 170, 8 + #lines * 12, 0.42, 0.26, 0.15)
    for i, l in ipairs(lines) do
        txt(l[1], rx + 5, ty2 + 4 + (i - 1) * 12, fonts.tiny, l[2], l[3], l[4])
    end
    -- стрелка к цели
    if waypoint and game_state == "WORLD" then
        local wx, wy = (waypoint.x + 0.5) * 32, (waypoint.y + 0.5) * 32
        local dx2, dy2 = wx - player.x, wy - player.y
        local d = sqrt(dx2 * dx2 + dy2 * dy2)
        local ang = math.atan2(dy2, dx2)
        local ex = min(VW - 30, max(30, VW / 2 + cos(ang) * (VW / 2 - 30)))
        local ey = min(VH - 60, max(70, VH / 2 + sin(ang) * (VH / 2 - 60)))
        lg.setColor(0.85, 0.71, 0.29, 0.95)
        lg.draw(T.ui.arrow_right, OX + ex * U, OY + ey * U, ang, U, U, 8, 8)
        lg.setColor(1, 1, 1, 1)
        txt((waypoint.name or "Цель") .. " " .. floor(d / 32) .. " кл.", ex - 40, ey + 10, fonts.tiny, 0.9, 0.85, 0.6)
    end
    -- подсказка взаимодействия
    if promptText then
        local w = fonts.small:getWidth(promptText) / U + 16
        rect(VW / 2 - w / 2, VH - 78, w, 16, 0.12, 0.1, 0.09, 0.8)
        txt(promptText, VW / 2, VH - 76, fonts.small, 0.96, 0.92, 0.8, 1, "center", w)
    end
end

local function drawHotbar()
    local s = M.state
    local x0 = VW / 2 - 9 * 44 / 2
    local y0 = VH - 52
    for i = 1, 9 do
        local x = x0 + (i - 1) * 44
        img(i == s.sel and T.ui.slot_sel or T.ui.slot, x, y0, 1)
        local id = s.hotbar[i]
        if id then
            local icon = toolId(id)
            itemIcon(icon, x + 8, y0 + 8, 1)
            local count = M.invCount(id)
            if id:sub(1, 5) == "seed_" or M.ITEMS[id] then
                if count > 0 then
                    txt(tostring(count), x + 26, y0 + 26, fonts.tiny, 0.16, 0.14, 0.13)
                elseif id:sub(1, 5) == "seed_" or (M.ITEMS[id] and not TOOL_HINT[id]) then
                    txt("0", x + 28, y0 + 26, fonts.tiny, 0.75, 0.25, 0.2)
                end
            end
        end
        txt(tostring(i), x + 3, y0 + 2, fonts.tiny, 0.45, 0.38, 0.28)
        ui.buttons[#ui.buttons + 1] = {
            x = x, y = y0, w = 40, h = 40,
            cb = function() s.sel = i Audio.play("click") end
        }
    end
    local selId = s.hotbar[s.sel]
    if selId then
        local tid = toolId(selId)
        local hint = TOOL_HINT[tid] or (itemName(selId) .. " — Пробел: использовать/съесть")
        txt(hint, VW / 2, y0 - 14, fonts.tiny, 0.96, 0.92, 0.8, 1, "center", VW)
    end
end

local function drawHints()
    if settings.showHints then
        txt(M.CONTROLS, 6, VH - 10, fonts.tiny, 0.9, 0.87, 0.75, 0.85)
    end
end

-- ============================================================
-- МЕНЮ И НАСТРОЙКИ
-- ============================================================

local function menuOptions()
    local opts = {}
    if menuMode == "pause" then
        opts[#opts + 1] = { "Продолжить", function() setScene(returnState ~= "WORLD" and returnState or "WORLD") end }
        opts[#opts + 1] = { "Сохранить (F5)", function() saveGame() end }
        opts[#opts + 1] = { "Настройки", function() setSel = 1 game_state = "SETTINGS" end }
        opts[#opts + 1] = { "В главное меню", function()
            saveGame(true)
            runActive = false
            menuMode = "main"
            menuSel = 1
            refreshSaveInfo()
        end }
        opts[#opts + 1] = { "Выход из игры", function() saveGame(true) love.event.quit() end }
    else
        opts[#opts + 1] = { "Новая игра", function()
            if canContinue() then
                msgBox = {
                    text = "Начать заново? Текущее сохранение SQLite будет перезаписано при первом сне/F5.",
                    title = "Новая игра", yes = function() newGame() end
                }
            else
                newGame()
            end
        end }
        if canContinue() then
            opts[#opts + 1] = { "Продолжить", function() continueGame() end }
        end
        opts[#opts + 1] = { "Настройки", function() setSel = 1 game_state = "SETTINGS" end }
        opts[#opts + 1] = { "Выход", function() love.event.quit() end }
    end
    return opts
end

local function drawMenu()
    img(T.backdrop, 0, 0, VW / 480)
    rect(0, 0, VW, VH, 0.05, 0.05, 0.12, 0.25)
    if random() < 0.15 then
        spawnP(T.particles.petal, random() * VW, -10, 14 + random() * 20, 26 + random() * 18, 12,
            { vr = 2, screen = true, fade = false })
    end
    drawParticles(true)
    txtShadow("Коморэби", VW / 2, 42, fonts.huge, 0.96, 0.87, 0.6, "center", VW)
    txtShadow("Сад Тысячи Лепестков", VW / 2, 82, fonts.big, 0.95, 0.75, 0.78, "center", VW)
    txtShadow("木漏れ日 — свет сквозь листву", VW / 2, 104, fonts.small, 0.9, 0.85, 0.75, "center", VW)
    local opts = menuOptions()
    ui.nav = { sel = menuSel, n = #opts }
    for i, o in ipairs(opts) do
        button(VW / 2 - 90, 138 + (i - 1) * 30, 180, 24, o[1], o[2], { selected = (menuSel == i), font = fonts.mid })
    end
    if saveInfo then
        txt("Сохранение SQLite: день " .. saveInfo.day .. ", " .. saveInfo.money .. " ¥ (" .. (saveInfo.saved or "") .. ")",
            VW / 2, 300, fonts.tiny, 0.9, 0.87, 0.75, 1, "center", VW)
    end
    txt("LÖVE 11.5 • вся графика и звук синтезируются в коде • сохранения: komorebi.sqlite",
        VW / 2, 316, fonts.tiny, 0.85, 0.8, 0.7, 1, "center", VW)
    txt("↑↓/мышь — выбор, Enter — подтвердить", VW / 2, 332, fonts.tiny, 0.85, 0.8, 0.7, 1, "center", VW)
end

local function drawSettings()
    img(T.backdrop, 0, 0, VW / 480)
    rect(0, 0, VW, VH, 0.05, 0.05, 0.12, 0.45)
    paperPanel(VW / 2 - 170, 40, 340, 264, "Настройки")
    local rows = {
        { label = "Громкость звуков", get = function() return floor(settings.sfx * 10) .. "/10" end,
          dec = function() settings.sfx = max(0, settings.sfx - 0.1) end,
          inc = function() settings.sfx = min(1, settings.sfx + 0.1) end },
        { label = "Громкость музыки", get = function() return floor(settings.music * 10) .. "/10" end,
          dec = function() settings.music = max(0, settings.music - 0.1) end,
          inc = function() settings.music = min(1, settings.music + 0.1) end },
        { label = "Масштаб экрана", get = function() return settings.scale .. "x (" .. VW * settings.scale .. "×" .. VH * settings.scale .. ")" end,
          dec = function() settings.scale = max(1, settings.scale - 1) applyVideo() end,
          inc = function() settings.scale = min(4, settings.scale + 1) applyVideo() end },
        { label = "Полный экран", get = function() return settings.fullscreen and "Вкл" or "Выкл" end,
          dec = function() settings.fullscreen = not settings.fullscreen applyVideo() end,
          inc = function() settings.fullscreen = not settings.fullscreen applyVideo() end },
        { label = "Вертикальная синхронизация", get = function() return settings.vsync and "Вкл" or "Выкл" end,
          dec = function() settings.vsync = not settings.vsync applyVideo() end,
          inc = function() settings.vsync = not settings.vsync applyVideo() end },
        { label = "Строка подсказок кнопок", get = function() return settings.showHints and "Вкл" or "Выкл" end,
          dec = function() settings.showHints = not settings.showHints end,
          inc = function() settings.showHints = not settings.showHints end }
    }
    ui.nav = { sel = setSel, n = #rows + 1 }
    for i, r in ipairs(rows) do
        local y = 62 + (i - 1) * 34
        if setSel == i then frameRect(VW / 2 - 160, y - 3, 320, 30, 0.66, 0.52, 0.18) end
        txt(r.label, VW / 2 - 152, y, fonts.small)
        button(VW / 2 + 20, y - 2, 20, 20, "−", function() r.dec() Audio.play("click") M.saveSettings(settings) end)
        txt(r.get(), VW / 2 + 44, y + 2, fonts.small, 0.75, 0.22, 0.17)
        button(VW / 2 + 128, y - 2, 20, 20, "+", function() r.inc() Audio.play("click") M.saveSettings(settings) end)
    end
    button(VW / 2 - 60, 272, 120, 22, "Назад (Esc)", function()
        M.saveSettings(settings)
        game_state = "MENU"
    end, { selected = setSel == #rows + 1 })
    ui.settingsRows = rows
end

-- ============================================================
-- СВИТОК (Tab): ИНВЕНТАРЬ, КАРТА, 100 NPC, КВЕСТЫ, ДОСТИЖЕНИЯ, 100 МЕХАНИК
-- ============================================================

local SCROLL_TABS = { "Инвентарь", "Карта", "Жители 100", "Квесты", "Достижения", "Механики" }

local function openScroll(tab)
    returnState = game_state
    scroll.tab = tab or 1
    scroll.offset = 0
    game_state = "SCROLL_MENU"
    Audio.play("click")
end

local function invItems()
    local list = {}
    for id, n in pairs(M.state.inv) do
        if n > 0 then list[#list + 1] = { id = id, count = n } end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

local function sellableItems()
    local list = {}
    for _, e in ipairs(invItems()) do
        local it = M.ITEMS[e.id]
        if it and it.sell > 0 and e.id:sub(1, 5) ~= "seed_" then
            list[#list + 1] = e
        end
    end
    return list
end

local function giftableItems()
    local list = {}
    for _, e in ipairs(invItems()) do
        local it = M.ITEMS[e.id]
        if it and (it.cat == "gift" or it.cat == "crop" or it.cat == "fish" or it.cat == "dish" or it.cat == "food") then
            list[#list + 1] = e
        end
    end
    return list
end

local function edibleItems()
    local list = {}
    for _, e in ipairs(invItems()) do
        local it = M.ITEMS[e.id]
        if it and it.energy > 0 then list[#list + 1] = e end
    end
    return list
end

local function drawScrollInventory(x, y, w, h)
    local s = M.state
    txt("Кошелёк: " .. s.money .. " ¥   Энергия: " .. floor(s.energy) .. "/" .. M.maxEnergy() ..
        "   Вода: " .. s.water .. "/" .. M.waterCap() .. "   Дом: ур. " .. s.houseLevel, x, y, fonts.small)
    txt("Инструменты: мотыга " .. (s.tools.hoe >= 2 and "★" or "1") .. " • лейка " .. (s.tools.can >= 2 and "★" or "1") ..
        " • серп " .. (s.tools.sickle >= 2 and "★" or "1") .. " • топор " .. (s.tools.axe >= 2 and "★" or "1") ..
        " • кирка " .. (s.tools.pick >= 2 and "★" or "1") .. " • удочка " .. (s.tools.rod >= 2 and "★" or "1"),
        x, y + 14, fonts.tiny, 0.4, 0.34, 0.26)
    txt("ЛКМ по предмету — в слот " .. s.sel .. " хотбара • ПКМ — съесть • цифры 1–9 — выбрать слот", x, y + 28, fonts.tiny, 0.55, 0.3, 0.2)
    local items = invItems()
    local cols = 12
    local cell = 46
    local gy = y + 44
    local rowsVisible = floor((h - 90) / cell)
    local totalRows = math.ceil(#items / cols)
    scroll.offset = min(max(0, totalRows - rowsVisible), max(0, scroll.offset))
    ui.areas[#ui.areas + 1] = { x = x, y = gy, w = w, h = h - 90, id = "scroll" }
    for i = 1, #items do
        local row = floor((i - 1) / cols) - scroll.offset
        if row >= 0 and row < rowsVisible then
            local cx2 = x + ((i - 1) % cols) * cell
            local cy2 = gy + row * cell
            img(T.ui.slot, cx2, cy2, 1)
            itemIcon(items[i].id, cx2 + 8, cy2 + 6, 1)
            txt(tostring(items[i].count), cx2 + 24, cy2 + 26, fonts.tiny)
            local e = items[i]
            ui.buttons[#ui.buttons + 1] = {
                x = cx2, y = cy2, w = 40, h = 40,
                cb = function()
                    s.hotbar[s.sel] = e.id
                    toast(itemName(e.id) .. " → слот " .. s.sel, "good")
                    Audio.play("click")
                end,
                right = function()
                    local it = M.ITEMS[e.id]
                    if it and it.energy > 0 then
                        local ok, gain = M.eat(e.id)
                        if ok then toast("+" .. gain .. " энергии (" .. it.name .. ")", "good") Audio.play("harvest") end
                    end
                end
            }
            local mx2, my2 = vx(lm.getX()), vy(lm.getY())
            if mx2 >= cx2 and mx2 <= cx2 + 40 and my2 >= cy2 and my2 <= cy2 + 40 then
                local it = M.ITEMS[e.id]
                local tip = itemName(e.id) .. (it and (" • продажа " .. M.sellPrice(e.id) .. " ¥") or "")
                rect(x, y + h - 44, w, 16, 0.12, 0.1, 0.09, 0.85)
                txt(tip .. (it and it.desc ~= "" and (" — " .. it.desc) or ""), x + 4, y + h - 42, fonts.tiny, 0.95, 0.9, 0.78)
            end
        end
    end
    -- превью хотбара
    local hy = y + h - 24
    txt("Хотбар:", x, hy + 4, fonts.tiny)
    for i = 1, 9 do
        local hx = x + 44 + (i - 1) * 30
        img(i == s.sel and T.ui.slot_sel or T.ui.slot, hx, hy - 4, 0.6)
        if s.hotbar[i] then itemIcon(toolId(s.hotbar[i]), hx + 4, hy, 0.6) end
        ui.buttons[#ui.buttons + 1] = { x = hx, y = hy - 4, w = 24, h = 24, cb = function() s.sel = i end }
    end
end

local function drawScrollMap(x, y, w, h)
    W.refreshMinimap()
    local size = 268
    local scale = size / 256
    local mx2, my2 = x + 8, y + 8
    rect(mx2 - 2, my2 - 2, size + 4, size + 4, 0.42, 0.26, 0.15)
    lg.setColor(1, 1, 1, 1)
    lg.draw(W.minimapImg, OX + mx2 * U, OY + my2 * U, 0, U * scale, U * scale)
    -- зоны подписями
    local labels = {
        { "Поместье", 128, 128 }, { "Деревня", 168, 122 }, { "Река/Море", 133, 185 },
        { "Роща/Шахта", 134, 55 }, { "Луга/Онсэн", 70, 128 }
    }
    for _, l in ipairs(labels) do
        txt(l[1], mx2 + l[2] * scale - 20, my2 + l[3] * scale, fonts.tiny, 1, 1, 1, 0.9)
    end
    for _, mk in ipairs(W.markers) do
        local im = T.ui["marker_" .. mk.icon]
        if im then img(im, mx2 + mk.x * scale - 5, my2 + mk.y * scale - 5, 1) end
    end
    if scroll.npcDots then
        for _, n in ipairs(NPC.list) do
            if n.visible then
                rect(mx2 + n.x / 32 * scale - 1, my2 + n.y / 32 * scale - 1, 2, 2, 0.36, 0.6, 0.84)
            end
        end
    end
    local ptx, pty = player.x / 32, player.y / 32
    local pulse = 2 + sin(time * 5) * 1
    rect(mx2 + ptx * scale - pulse / 2, my2 + pty * scale - pulse / 2, pulse, pulse, 1, 1, 1)
    frameRect(mx2 + ptx * scale - 3, my2 + pty * scale - 3, 6, 6, 1, 0.9, 0.4)
    if waypoint then
        frameRect(mx2 + waypoint.x * scale - 4, my2 + waypoint.y * scale - 4, 8, 8, 0.9, 0.3, 0.2)
    end
    -- клик по карте = путевая точка
    ui.buttons[#ui.buttons + 1] = {
        x = mx2, y = my2, w = size, h = size,
        cb = function()
            local cx2 = floor((vx(lm.getX()) - mx2) / scale)
            local cy2 = floor((vy(lm.getY()) - my2) / scale)
            waypoint = { x = cx2, y = cy2, name = W.zoneAt(cx2, cy2) }
            toast("Цель отмечена: " .. waypoint.name .. " (" .. cx2 .. "," .. cy2 .. ")")
            Audio.play("click")
        end,
        right = function() waypoint = nil toast("Цель снята") end
    }
    -- легенда справа
    local lx = x + size + 24
    txt("Метки (ЛКМ — идти туда):", lx, y + 4, fonts.small)
    for i, mk in ipairs(W.markers) do
        local ly = y + 20 + (i - 1) * 19
        local im = T.ui["marker_" .. mk.icon]
        if im then img(im, lx, ly, 1) end
        button(lx + 14, ly - 3, 120, 16, mk.name .. " (" .. mk.x .. "," .. mk.y .. ")", function()
            waypoint = { x = mk.x, y = mk.y, name = mk.name }
            toast("Цель: " .. mk.name .. ". Стрелка укажет путь.", "good")
        end, { font = fonts.tiny })
    end
    button(lx, y + 20 + #W.markers * 19 + 4, 150, 18,
        "Жители на карте: " .. (scroll.npcDots and "Вкл" or "Выкл"),
        function() scroll.npcDots = not scroll.npcDots end, { font = fonts.tiny })
    txt("ПКМ по карте — снять цель", lx, y + 20 + #W.markers * 19 + 28, fonts.tiny, 0.4, 0.34, 0.26)
end

local function drawScrollNPC(x, y, w, h)
    txt("100 жителей Коморэби • ♥ — дружба (5♥ = друг) • «Метка» — показать дом на карте", x, y, fonts.tiny, 0.4, 0.34, 0.26)
    local rowH = 24
    local visible = floor((h - 20) / rowH)
    scroll.offset = min(max(0, 100 - visible), max(0, scroll.offset))
    ui.areas[#ui.areas + 1] = { x = x, y = y + 14, w = w, h = h - 14, id = "scroll" }
    for i = 1, 100 do
        local row = i - 1 - scroll.offset
        if row >= 0 and row < visible then
            local n = NPC.list[i]
            local ry = y + 16 + row * rowH
            if i % 2 == 0 then rect(x, ry - 2, w, rowH, 0.88, 0.83, 0.7, 0.5) end
            img(n.sheet.sheet, 0, 0, 0)
            lg.setColor(1, 1, 1, 1)
            lg.draw(n.sheet.sheet, n.sheet.quads[1][1], OX + x * U, OY + (ry - 4) * U, 0, U * 0.7, U * 0.7)
            txt(n.name .. (n.married and " ♥" or ""), x + 26, ry, fonts.small, 0.16, 0.14, 0.13)
            txt(n.prof, x + 110, ry, fonts.tiny, 0.4, 0.34, 0.26)
            heartsRow(x + 190, ry + 1, n.hearts, 0.7)
            txt("дом " .. n.door[1] .. "," .. n.door[2], x + 300, ry, fonts.tiny, 0.4, 0.34, 0.26)
            local mark = NPC.markerFor(n)
            if mark then txt(mark == "!" and "поручение!" or "сдать!", x + 372, ry, fonts.tiny, 0.75, 0.22, 0.17) end
            button(x + w - 70, ry - 3, 64, 17, "Метка", function()
                waypoint = { x = n.door[1], y = n.door[2], name = "Дом: " .. n.name }
                toast("Дом " .. n.name .. " отмечен на карте", "good")
            end, { font = fonts.tiny })
        end
    end
end

local function drawScrollQuests(x, y, w, h)
    local s = M.state
    txt("Сюжетная цепочка развития фермы (15 этапов)", x, y, fonts.mid, 0.75, 0.22, 0.17)
    local rowH = 15
    local visible = floor((h - 130) / rowH)
    scroll.offset = min(max(0, 15 - visible), max(0, scroll.offset))
    ui.areas[#ui.areas + 1] = { x = x, y = y + 16, w = w, h = h - 130, id = "scroll" }
    for i = 1, 15 do
        local row = i - 1 - scroll.offset
        if row >= 0 and row < visible then
            local ry = y + 18 + row * rowH
            local st = M.STORY[i]
            local done = i < s.storyStage
            local current = i == s.storyStage
            local col = done and { 0.3, 0.55, 0.25 } or current and { 0.75, 0.22, 0.17 } or { 0.5, 0.45, 0.38 }
            txt((done and "✓ " or current and "► " or "• ") .. i .. ". " .. st.name .. "  (+" .. st.reward .. " ¥)",
                x + 4, ry, fonts.small, col[1], col[2], col[3])
        end
    end
    local by = y + h - 108
    txt("Ежедневные заказы Доски Объявлений (обновляются утром):", x, by, fonts.small, 0.75, 0.22, 0.17)
    for i, q in ipairs(s.daily) do
        local ry = by + 14 + (i - 1) * 14
        local status = q.done and "✓ выполнен" or q.taken and "взят" or "свободен (у доски)"
        txt(i .. ". " .. itemName(q.item) .. " ×" .. q.count .. " → " .. q.reward .. " ¥, +" .. q.rep .. " реп. — " .. status,
            x + 4, ry, fonts.tiny, 0.3, 0.3, 0.3)
    end
    local py = by + 62
    txt("Личные поручения жителей:", x, py, fonts.small, 0.75, 0.22, 0.17)
    local count = 0
    for _, n in ipairs(NPC.list) do
        if n.quest and count < 3 then
            count = count + 1
            local ready = M.invCount(n.quest.item) >= n.quest.count
            txt(n.name .. ": " .. itemName(n.quest.item) .. " ×" .. n.quest.count ..
                (ready and " — ГОТОВО, отдайте жителю!" or " (в наличии " .. M.invCount(n.quest.item) .. ")"),
                x + 4, py + 12 + (count - 1) * 12, fonts.tiny, ready and 0.3 or 0.4, ready and 0.55 or 0.35, 0.25)
        end
    end
    if count == 0 then
        txt("Пока нет. Ищите «!» над головами жителей и говорите с ними (E).", x + 4, py + 14, fonts.tiny, 0.4, 0.35, 0.28)
    end
end

local function drawScrollAchievements(x, y, w, h)
    local unlocked = 0
    for _, a in ipairs(M.ACHIEVEMENTS) do
        if M.state.achs[a.id] then unlocked = unlocked + 1 end
    end
    txt("Достижения (" .. unlocked .. " / 50) — каждое даёт постоянный бонус", x, y, fonts.mid, 0.75, 0.22, 0.17)
    local rowH = 34
    local visible = floor((h - 22) / rowH)
    scroll.offset = min(max(0, 50 - visible), max(0, scroll.offset))
    ui.areas[#ui.areas + 1] = { x = x, y = y + 18, w = w, h = h - 22, id = "scroll" }
    for i, a in ipairs(M.ACHIEVEMENTS) do
        local row = i - 1 - scroll.offset
        if row >= 0 and row < visible then
            local ry = y + 20 + row * rowH
            local got = M.state.achs[a.id]
            if got then rect(x, ry - 2, w, rowH - 2, 0.9, 0.85, 0.65, 0.6) end
            img(got and T.ui.seal or T.ui.seal_locked, x + 2, ry, 1)
            txt(a.name, x + 34, ry, fonts.small, got and 0.66 or 0.35, got and 0.5 or 0.32, got and 0.1 or 0.28)
            txt(a.hint, x + 34, ry + 13, fonts.tiny, 0.4, 0.35, 0.28)
            txt("Бонус: " .. bonusText(a.bonus), x + 330, ry + 4, fonts.tiny, got and 0.3 or 0.5, got and 0.55 or 0.45, 0.25)
        end
    end
end

local function drawScrollMechanics(x, y, w, h)
    local unlocked = M.state.stats.mechUnlocked or 0
    txt("Механики (" .. unlocked .. " / 100) — трекер прогресса всех систем игры", x, y, fonts.mid, 0.75, 0.22, 0.17)
    local rowH = 26
    local visible = floor((h - 22) / rowH)
    scroll.offset = min(max(0, 100 - visible), max(0, scroll.offset))
    ui.areas[#ui.areas + 1] = { x = x, y = y + 18, w = w, h = h - 22, id = "scroll" }
    for i, m in ipairs(M.MECHANICS) do
        local row = i - 1 - scroll.offset
        if row >= 0 and row < visible then
            local ry = y + 20 + row * rowH
            local got = M.state.mechs[m.id]
            local frac = got and 1 or m.check(M.state)
            if got then rect(x, ry - 2, w, rowH - 2, 0.85, 0.9, 0.75, 0.5) end
            txt((got and "✓ " or "") .. i .. ". " .. m.name, x + 4, ry, fonts.small, 0.16, 0.14, 0.13)
            txt(m.desc, x + 200, ry, fonts.tiny, 0.4, 0.35, 0.28)
            bar(x + w - 110, ry + 2, 90, 8, frac, 0.45, 0.75, 0.3)
            txt(floor(frac * 100) .. "%", x + w - 16, ry, fonts.tiny, 0.3, 0.4, 0.25)
        end
    end
end

local function drawScroll()
    drawWorldScene(activeMap(), game_state == "MINE" and "mine" or game_state == "HOUSE_INTERIOR" and "house" or "world")
    rect(0, 0, VW, VH, 0.05, 0.04, 0.08, 0.55)
    local x, y, w, h = 16, 24, VW - 32, VH - 44
    paperPanel(x, y, w, h, nil)
    rect(x - 6, y - 6, w + 12, 8, 0.42, 0.26, 0.15)
    rect(x - 6, y + h - 2, w + 12, 8, 0.42, 0.26, 0.15)
    img(T.ui.seal, x + w - 34, y + 6, 1)
    local tabW = (w - 20) / #SCROLL_TABS
    for i, name in ipairs(SCROLL_TABS) do
        local label = name
        if i == 5 then label = "Достижения" end
        if i == 6 then label = "Механики" end
        button(x + 10 + (i - 1) * tabW, y + 8, tabW - 4, 20, label, function()
            scroll.tab = i
            scroll.offset = 0
            Audio.play("click")
        end, { selected = scroll.tab == i, font = fonts.tiny })
    end
    local cx2, cy2, cw, ch = x + 12, y + 38, w - 24, h - 50
    if scroll.tab == 1 then drawScrollInventory(cx2, cy2, cw, ch)
    elseif scroll.tab == 2 then drawScrollMap(cx2, cy2, cw, ch)
    elseif scroll.tab == 3 then drawScrollNPC(cx2, cy2, cw, ch)
    elseif scroll.tab == 4 then drawScrollQuests(cx2, cy2, cw, ch)
    elseif scroll.tab == 5 then drawScrollAchievements(cx2, cy2, cw, ch)
    else drawScrollMechanics(cx2, cy2, cw, ch) end
    txt("Tab/I/Esc — закрыть • колесо — прокрутка • M — карта • J — квесты", x + 12, y + h - 14, fonts.tiny, 0.4, 0.34, 0.26)
end

-- ============================================================
-- ТОРГОВЛЯ И ОКНА-МАСТЕРСКИЕ (SHOP_AND_TRADE)
-- ============================================================

local function shopTitle()
    local titles = {
        haru = "Лавка Семян и Саженцев «Хару»", tetsu = "Кузница и Мастерская «Тэцу»",
        itiban = "Трактир и Суши-бар «Итибан»", kenji = "Бюро Недвижимости и Плотник «Кэндзи»",
        bin = "Деревянный ящик отгрузки", chest = "Домашний сундук",
        cook = "Кухня: рецепты Коморэби", board = "Доска Объявлений Деревни"
    }
    return titles[shop.mode] or "Лавка"
end

local function shopTabs()
    if shop.mode == "haru" then return { "Купить", "Продать" } end
    if shop.mode == "tetsu" then return { "Улучшения", "Материалы", "Продать руду" } end
    if shop.mode == "itiban" then return { "Рецепты", "Еда и подарки", "Продать" } end
    if shop.mode == "kenji" then return { "Стройка и участки" } end
    return { "" }
end

local function buildShopRows()
    local rows = {}
    local s = M.state
    local mode, tab = shop.mode, shop.tab
    if mode == "haru" and tab == 1 then
        for _, cid in ipairs(M.CROP_ORDER) do
            local c = M.CROPS[cid]
            local id = "seed_" .. cid
            local inSeason = false
            for _, sn in ipairs(c.season) do if sn == s.season then inSeason = true end end
            local seasons = {}
            for _, sn in ipairs(c.season) do seasons[#seasons + 1] = M.SEASONS[sn] end
            rows[#rows + 1] = {
                icon = id, label = c.name .. " (семена)",
                sub = table.concat(seasons, "/") .. " • рост " .. c.days .. " дн." .. (c.regrow > 0 and " • повторный" or "") .. (inSeason and " • СЕЙЧАС СЕЗОН" or ""),
                price = M.buyPrice(id), count = M.invCount(id),
                act = function()
                    local ok, res = M.buy(id, 1)
                    if ok then toast("Куплено: " .. c.name .. " (семена)", "good") Audio.play("coin") scheduleCheck()
                    else toast(res, "bad") end
                end,
                act5 = function()
                    local ok, res = M.buy(id, 5)
                    if ok then toast("Куплено ×5: " .. c.name, "good") Audio.play("coin") scheduleCheck()
                    else toast(res, "bad") end
                end
            }
        end
        rows[#rows + 1] = {
            icon = "fertilizer", label = "Удобрение", sub = "+50% к росту на грядке",
            price = M.buyPrice("fertilizer"), count = M.invCount("fertilizer"),
            act = function()
                local ok, res = M.buy("fertilizer", 1)
                if ok then toast("Куплено удобрение", "good") Audio.play("coin") else toast(res, "bad") end
            end
        }
    elseif mode == "haru" and tab == 2 then
        for _, e in ipairs(sellableItems()) do
            rows[#rows + 1] = {
                icon = e.id, label = itemName(e.id), sub = "в наличии " .. e.count,
                price = M.sellPrice(e.id), sell = true, count = e.count,
                act = function()
                    local ok, gain = M.sell(e.id, 1)
                    if ok then toast("+" .. gain .. " ¥", "good") Audio.play("coin") scheduleCheck() end
                end,
                act5 = function()
                    local ok, gain = M.sell(e.id, 5)
                    if ok then toast("+" .. gain .. " ¥ (×5)", "good") Audio.play("coin") scheduleCheck() end
                end
            }
        end
    elseif mode == "tetsu" and tab == 1 then
        for uid, u in pairs(M.UPGRADES) do
            local owned = s.tools[u.tool] >= 2
            rows[#rows + 1] = {
                icon = uid, label = u.name, sub = u.desc .. (owned and " • КУПЛЕНО ★" or ""),
                price = u.price, count = 0, enabled = not owned,
                act = function()
                    local ok, err = M.buyUpgrade(uid)
                    if ok then toast(u.name .. " — куплено! Панель 1–6 обновлена.", "good") Audio.play("achieve") scheduleCheck()
                    else toast(err, "bad") end
                end
            }
        end
        table.sort(rows, function(a, b) return a.label < b.label end)
    elseif mode == "tetsu" and tab == 2 then
        for _, id in ipairs({ "wood", "bamboo", "stone" }) do
            local bp = M.buyPrice(id)
            rows[#rows + 1] = {
                icon = id, label = itemName(id), sub = "строительный материал",
                price = bp > 0 and bp or 15, count = M.invCount(id),
                act = function()
                    if id == "stone" then
                        if s.money >= 15 then
                            s.money = s.money - 15 M.invAdd("stone", 1) M.bump("spent", 15)
                            toast("Куплен камень", "good") Audio.play("coin")
                        else toast("Не хватает ¥", "bad") end
                    else
                        local ok, res = M.buy(id, 1)
                        if ok then toast("Куплено: " .. itemName(id), "good") Audio.play("coin") else toast(res, "bad") end
                    end
                end
            }
        end
    elseif mode == "tetsu" and tab == 3 then
        for _, e in ipairs(invItems()) do
            local it = M.ITEMS[e.id]
            if it and it.cat == "ore" then
                rows[#rows + 1] = {
                    icon = e.id, label = it.name, sub = "в наличии " .. e.count,
                    price = M.sellPrice(e.id), sell = true, count = e.count,
                    act = function()
                        local ok, gain = M.sell(e.id, 1)
                        if ok then toast("+" .. gain .. " ¥", "good") Audio.play("coin") scheduleCheck() end
                    end,
                    act5 = function()
                        local ok, gain = M.sell(e.id, 5)
                        if ok then toast("+" .. gain .. " ¥ (×5)", "good") Audio.play("coin") scheduleCheck() end
                    end
                }
            end
        end
    elseif mode == "itiban" and tab == 1 then
        for did, r in pairs(M.RECIPES) do
            local known = s.recipes[did]
            local ings = {}
            for ing, n in pairs(r.ing) do ings[#ings + 1] = itemName(ing) .. "×" .. n end
            rows[#rows + 1] = {
                icon = did, label = "Рецепт: " .. itemName(did),
                sub = table.concat(ings, ", ") .. (known and " • ИЗУЧЕН" or ""),
                price = r.price, enabled = not known,
                act = function()
                    local ok, err = M.buyRecipe(did)
                    if ok then toast("Рецепт изучен: " .. itemName(did), "good") Audio.play("quest") scheduleCheck()
                    else toast(err, "bad") end
                end
            }
        end
        table.sort(rows, function(a, b) return a.label < b.label end)
    elseif mode == "itiban" and tab == 2 then
        for _, id in ipairs({ "onigiri", "miso", "sushi", "sashimi", "ramen", "tempura", "mochi", "dango", "bento", "tea_cup", "matcha", "fan" }) do
            rows[#rows + 1] = {
                icon = id, label = itemName(id),
                sub = (M.ITEMS[id].energy > 0 and ("+" .. M.ITEMS[id].energy .. " энергии") or "подарок") .. " • в наличии " .. M.invCount(id),
                price = M.buyPrice(id), count = M.invCount(id),
                act = function()
                    local ok, res = M.buy(id, 1)
                    if ok then toast("Куплено: " .. itemName(id), "good") Audio.play("coin") else toast(res, "bad") end
                end
            }
        end
    elseif mode == "itiban" and tab == 3 then
        for _, e in ipairs(invItems()) do
            local it = M.ITEMS[e.id]
            if it and (it.cat == "fish" or it.cat == "dish" or it.cat == "food") then
                rows[#rows + 1] = {
                    icon = e.id, label = it.name, sub = "в наличии " .. e.count,
                    price = M.sellPrice(e.id), sell = true, count = e.count,
                    act = function()
                        local ok, gain = M.sell(e.id, 1)
                        if ok then toast("+" .. gain .. " ¥", "good") Audio.play("coin") scheduleCheck() end
                    end,
                    act5 = function()
                        local ok, gain = M.sell(e.id, 5)
                        if ok then toast("+" .. gain .. " ¥ (×5)", "good") Audio.play("coin") scheduleCheck() end
                    end
                }
            end
        end
    elseif mode == "kenji" then
        rows[#rows + 1] = {
            icon = "crate", label = M.BLUEPRINTS.house_expand.name .. " (ур. " .. s.houseLevel .. " → " .. (s.houseLevel + 1) .. ")",
            sub = "+15 макс. энергии; нужно для свадьбы" .. (s.houseLevel >= 3 and " • МАКСИМУМ" or ""),
            price = M.BLUEPRINTS.house_expand.price * s.houseLevel, enabled = s.houseLevel < 3,
            act = function()
                local ok, err = M.expandHouse()
                if ok then toast("Дом расширен! Уровень " .. s.houseLevel, "good") Audio.play("achieve") scheduleCheck()
                else toast(err, "bad") end
            end
        }
        for i = 1, 15 do
            local lot = W.lots[i]
            local label = "Участок №" .. i .. " (" .. lot.x .. "," .. lot.y .. ")"
            local sub, price, act, enabled
            if not lot.owned then
                sub = "свободен — выкуп"
                price = M.BLUEPRINTS.lot.price
                act = function()
                    local ok, err = M.buyLot(i)
                    if ok then toast("Участок №" .. i .. " ваш!", "good") Audio.play("coin") scheduleCheck()
                    else toast(err, "bad") end
                end
                enabled = true
            elseif not lot.built then
                sub = "ваш — построить дом (нужно: дерево×30, камень×20)"
                price = M.BLUEPRINTS.house_build.price
                act = function()
                    local ok, err = M.buildHouse(i)
                    if ok then toast("Дом построен на участке №" .. i .. "!", "good") Audio.play("achieve") scheduleCheck()
                    else toast(err, "bad") end
                end
                enabled = true
            elseif not lot.sold then
                sub = "дом построен — продать жителю"
                price = floor(15000 * (1 + (s.bonuses.sell or 0)) + s.rep * 50)
                act = function()
                    local ok, gain = M.sellHouse(i)
                    if ok then toast("Дом продан! +" .. gain .. " ¥, +8 репутации", "good") Audio.play("coin") scheduleCheck()
                    else toast("Не удалось продать", "bad") end
                end
                enabled = true
            else
                sub = "продан жителю ✓"
                price = 0
                enabled = false
                act = function() end
            end
            rows[#rows + 1] = {
                icon = lot.sold and "crate" or (lot.built and "wood" or "stone"),
                label = label, sub = sub, price = price, sell = lot.built and not lot.sold,
                act = act, enabled = enabled, highlight = shop.lot == i
            }
        end
        for i, slot in ipairs(W.westSlots) do
            local bp = M.BLUEPRINTS[slot.kind]
            rows[#rows + 1] = {
                icon = slot.kind == "coop" and "egg" or slot.kind == "pond" and "fish_koi" or "milk",
                label = bp.name .. " (западный луг)",
                sub = bp.desc .. " • нужно: " .. (slot.kind == "coop" and "дерево×20" or slot.kind == "pond" and "камень×15" or "дерево×25") .. (slot.built and " • ПОСТРОЕНО ✓" or ""),
                price = bp.price, enabled = not slot.built,
                act = function()
                    local ok, err = M.buildWest(i)
                    if ok then toast(bp.name .. " построен(о) на лугу!", "good") Audio.play("achieve") scheduleCheck()
                    else toast(err, "bad") end
                end
            }
        end
        rows[#rows + 1] = {
            icon = "wood", label = "Пугало", sub = "поставить перед собой на поместье (дерево×5)",
            price = 500,
            act = function()
                local fx, fy = facingTile()
                if s.money < 500 then toast("Не хватает ¥", "bad") return end
                if M.invCount("wood") < 5 then toast("Нужно дерево ×5", "bad") return end
                if W.tileAt(W.map, fx, fy) ~= W.ID.field and W.tileAt(W.map, fx, fy) ~= W.ID.tilled then
                    toast("Пугало ставится на поле поместья", "bad") return
                end
                s.money = s.money - 500
                M.invRemove("wood", 5)
                M.bump("spent", 500)
                W.addObject(W.map, "scarecrow", fx, fy)
                toast("Пугало установлено!", "good")
                Audio.play("achieve")
            end
        }
    elseif mode == "bin" then
        for _, e in ipairs(sellableItems()) do
            rows[#rows + 1] = {
                icon = e.id, label = itemName(e.id), sub = "в наличии " .. e.count .. " • ночью по курсу дня",
                price = M.sellPrice(e.id), sell = true, count = e.count,
                act = function()
                    local ok, n = M.ship(e.id, 1)
                    if ok then toast("В ящик: " .. itemName(e.id) .. " ×1 (продажа ночью)", "good") Audio.play("click") scheduleCheck() end
                end,
                act5 = function()
                    local ok, n = M.ship(e.id, e.count)
                    if ok then toast("В ящик: " .. itemName(e.id) .. " ×" .. n, "good") Audio.play("click") scheduleCheck() end
                end
            }
        end
    elseif mode == "chest" then
        for _, e in ipairs(invItems()) do
            rows[#rows + 1] = {
                icon = e.id, label = itemName(e.id) .. " ×" .. e.count, sub = "ЛКМ: 1 в сундук • ПКМ: всё в сундук",
                price = 0, noPrice = true,
                act = function()
                    if M.invRemove(e.id, 1) then
                        M.state.chest[e.id] = (M.state.chest[e.id] or 0) + 1
                        Audio.play("click")
                    end
                end,
                act5 = function()
                    local n = M.invCount(e.id)
                    if M.invRemove(e.id, n) then
                        M.state.chest[e.id] = (M.state.chest[e.id] or 0) + n
                        Audio.play("click")
                    end
                end
            }
        end
    elseif mode == "cook" then
        for did, r in pairs(M.RECIPES) do
            local known = s.recipes[did]
            local ings, canCook = {}, known
            for ing, n in pairs(r.ing) do
                local have = M.invCount(ing)
                ings[#ings + 1] = itemName(ing) .. " " .. have .. "/" .. n
                if have < n then canCook = false end
            end
            rows[#rows + 1] = {
                icon = did, label = itemName(did) .. (known and "" or " (рецепт не куплен)"),
                sub = table.concat(ings, ", ") .. " • +" .. M.ITEMS[did].energy .. " энергии",
                price = 0, noPrice = true, enabled = canCook,
                act = function()
                    local ok, err = M.cook(did)
                    if ok then toast("Приготовлено: " .. itemName(did) .. "!", "good") Audio.play("harvest") scheduleCheck()
                    else toast(err, "bad") end
                end
            }
        end
        table.sort(rows, function(a, b) return a.label < b.label end)
    elseif mode == "board" then
        for i, q in ipairs(s.daily) do
            local status = q.done and "ВЫПОЛНЕН ✓" or q.taken and ("взят — нужно " .. itemName(q.item) .. " ×" .. q.count .. " (есть " .. M.invCount(q.item) .. ")") or "свободен"
            rows[#rows + 1] = {
                icon = q.item, label = "Заказ " .. i .. ": " .. itemName(q.item) .. " ×" .. q.count,
                sub = status .. " • награда " .. q.reward .. " ¥ и +" .. q.rep .. " репутации",
                price = 0, noPrice = true, enabled = not q.done,
                act = function()
                    if not q.taken then
                        M.acceptDaily(i)
                        toast("Заказ взят! Принесите " .. itemName(q.item) .. " ×" .. q.count, "good")
                        Audio.play("quest")
                    else
                        local ok = M.completeDaily(i)
                        if ok then toast("Заказ выполнен! +" .. q.reward .. " ¥", "good") Audio.play("coin") scheduleCheck()
                        else toast("Не хватает: " .. itemName(q.item) .. " ×" .. q.count, "bad") end
                    end
                end
            }
        end
    end
    return rows
end

local function drawShop()
    drawWorldScene(activeMap(), returnState == "MINE" and "mine" or returnState == "HOUSE_INTERIOR" and "house" or "world")
    rect(0, 0, VW, VH, 0.05, 0.04, 0.08, 0.55)
    local x, y, w, h = 30, 26, VW - 60, VH - 50
    paperPanel(x, y, w, h, shopTitle())
    local tabs = shopTabs()
    if #tabs > 1 or tabs[1] ~= "" then
        local tw = (w - 24) / #tabs
        for i, t in ipairs(tabs) do
            button(x + 12 + (i - 1) * tw, y + 10, tw - 4, 18, t, function()
                shop.tab = i shop.offset = 0 Audio.play("click")
            end, { selected = shop.tab == i, font = fonts.tiny })
        end
    end
    local rows = buildShopRows()
    local ly = y + 36
    local rowH = 30
    local visible = floor((h - 78) / rowH)
    shop.offset = min(max(0, #rows - visible), max(0, shop.offset))
    ui.areas[#ui.areas + 1] = { x = x, y = ly, w = w, h = h - 78, id = "shop" }
    if #rows == 0 then
        txt("Пусто. Загляните позже с товаром!", x + 16, ly + 10, fonts.small, 0.4, 0.35, 0.28)
    end
    for i = 1, #rows do
        local row = i - 1 - shop.offset
        if row >= 0 and row < visible then
            local r = rows[i]
            local ry = ly + row * rowH
            if r.highlight then rect(x + 8, ry - 2, w - 16, rowH - 2, 0.85, 0.71, 0.29, 0.4) end
            if i % 2 == 0 then rect(x + 8, ry - 2, w - 16, rowH - 2, 0.88, 0.83, 0.7, 0.4) end
            itemIcon(r.icon, x + 12, ry, 1)
            local enabled = r.enabled ~= false
            txt(r.label, x + 42, ry, fonts.small, enabled and 0.16 or 0.5, enabled and 0.14 or 0.47, enabled and 0.13 or 0.42)
            txt(r.sub or "", x + 42, ry + 13, fonts.tiny, 0.4, 0.35, 0.28)
            if not r.noPrice and r.price and r.price > 0 then
                img(T.ui.coin, x + w - 170, ry + 4, 1)
                txt(r.price .. " ¥", x + w - 152, ry + 4, fonts.small, r.sell and 0.3 or 0.66, r.sell and 0.55 or 0.5, 0.1)
            end
            local btnLabel = r.noPrice and "Действие" or (r.sell and "Продать" or "Купить")
            if shop.mode == "board" then btnLabel = "Взять/Сдать" end
            if shop.mode == "bin" then btnLabel = "В ящик" end
            button(x + w - 92, ry + 1, 80, 20, btnLabel, r.act, { enabled = enabled, font = fonts.tiny, right = r.act5 })
        end
    end
    -- низ: деньги / содержимое ящика / сундук
    local fy2 = y + h - 36
    img(T.ui.coin, x + 12, fy2 + 4, 1)
    txt(M.state.money .. " ¥", x + 30, fy2 + 4, fonts.mid, 0.66, 0.5, 0.1)
    if shop.mode == "bin" then
        local total, count = 0, 0
        for _, b in ipairs(M.state.bin) do
            total = total + M.sellPrice(b.id) * b.count
            count = count + b.count
        end
        txt("В ящике: " .. count .. " тов. ≈ " .. total .. " ¥ (продажа во сне)", x + 120, fy2 + 6, fonts.tiny, 0.3, 0.4, 0.25)
    elseif shop.mode == "chest" then
        local chestList = {}
        for id, n in pairs(M.state.chest) do
            if n > 0 then chestList[#chestList + 1] = id .. "×" .. n end end
        txt("Сундук: " .. (#chestList > 0 and table.concat(chestList, ", ") or "пуст") ..
            "  (ПКМ по строке сверху — всё; клик по предмету сундука ниже — забрать)",
            x + 120, fy2 + 2, fonts.tiny, 0.35, 0.32, 0.26)
        local cx3 = x + 120
        local ci = 0
        for id, n in pairs(M.state.chest) do
            if n > 0 and ci < 14 then
                ci = ci + 1
                local ix = cx3 + (ci - 1) * 30
                img(T.ui.slot, ix, fy2 + 12, 0.55)
                itemIcon(id, ix + 3, fy2 + 14, 0.55)
                ui.buttons[#ui.buttons + 1] = {
                    x = ix, y = fy2 + 12, w = 22, h = 22,
                    cb = function()
                        M.state.chest[id] = M.state.chest[id] - 1
                        if M.state.chest[id] <= 0 then M.state.chest[id] = nil end
                        M.invAdd(id, 1)
                        Audio.play("click")
                    end,
                    right = function()
                        local n2 = M.state.chest[id]
                        M.state.chest[id] = nil
                        M.invAdd(id, n2)
                        Audio.play("click")
                    end
                }
            end
        end
    end
    txt("ЛКМ ×1 • ПКМ ×5/всё • колесо — прокрутка • Esc/E — закрыть", x + 12, y + h - 14, fonts.tiny, 0.4, 0.34, 0.26)
    button(x + w - 90, y + h - 24, 78, 18, "Закрыть", function()
        game_state = returnState
        Audio.play("click")
    end, { font = fonts.tiny })
end

-- ============================================================
-- ДИАЛОГ С NPC
-- ============================================================

local function dialogOptions()
    local n = dialog.npc
    local opts = {}
    if dialog.page == "gift" then
        return opts
    end
    opts[#opts + 1] = { "Поговорить", function()
        local line, first = NPC.talk(n)
        dialog.text = n.name .. ": «" .. line .. "»" .. (first and " (+♥)" or "")
        Audio.play("talk")
        scheduleCheck()
    end }
    opts[#opts + 1] = { "Подарить…", function()
        dialog.page = "gift"
        dialog.giftOffset = 0
        Audio.play("click")
    end }
    if n.quest then
        local ready = M.invCount(n.quest.item) >= n.quest.count
        opts[#opts + 1] = { ready and "Сдать поручение ✓" or "Поручение: " .. itemName(n.quest.item) .. " ×" .. n.quest.count, function()
            local ok, msg = NPC.completeQuest(n)
            dialog.text = msg
            if ok then Audio.play("quest") else Audio.play("error") end
            scheduleCheck()
        end }
    else
        local day = M.state.day
        if day >= n.qCooldown then
            opts[#opts + 1] = { "Взять личное поручение (!)", function()
                local ok, msg = NPC.offerQuest(n)
                dialog.text = n.name .. ": «" .. msg .. "»"
                if ok then Audio.play("quest") end
                scheduleCheck()
            end }
        else
            opts[#opts + 1] = { "Поручение (будет через " .. (n.qCooldown - day) .. " дн.)", function()
                dialog.text = n.name .. ": «Дайте мне немного времени, друг.»"
            end }
        end
    end
    if n.hearts >= 10 or n.married then
        opts[#opts + 1] = { n.married and "Обнять супруга ♥" or "Предложить сердце (свадьба, 5000 ¥)", function()
            if n.married then
                dialog.text = n.name .. ": «" .. NPC.greeting(n) .. "»"
                burst(T.ui.heart, player.x, player.y - 24, 5, 40, 1)
                Audio.play("gift")
            else
                local ok, msg = NPC.marry(n)
                dialog.text = msg
                if ok then Audio.play("achieve") burst(T.particles.petal, player.x, player.y - 30, 14, 60, 1.6)
                else Audio.play("error") end
            end
            scheduleCheck()
        end }
    end
    opts[#opts + 1] = { "Уйти (Esc)", function()
        game_state = returnState
        Audio.play("click")
    end }
    return opts
end

local function drawDialog()
    drawWorldScene(W.map, "world")
    rect(0, 0, VW, VH, 0.05, 0.04, 0.08, 0.4)
    local n = dialog.npc
    local x, y, w, h = 20, VH - 170, VW - 40, 150
    paperPanel(x, y, w, h, n.name .. " — " .. n.prof)
    -- портрет
    rect(x + 10, y + 12, 72, 72, 0.88, 0.83, 0.7, 0.8)
    frameRect(x + 10, y + 12, 72, 72, 0.42, 0.26, 0.15)
    lg.setColor(1, 1, 1, 1)
    lg.draw(n.sheet.sheet, n.sheet.quads[1][1], OX + (x + 20) * U, OY + (y + 16) * U, 0, U * 1.6, U * 1.6)
    heartsRow(x + 10, y + 90, n.hearts, 0.55)
    txt("Любит: " .. itemName(n.fav), x + 10, y + 102, fonts.tiny, 0.55, 0.3, 0.2)
    if n.married then txt("Супруг(а) ♥", x + 10, y + 114, fonts.tiny, 0.75, 0.22, 0.17) end
    -- текст
    local tx2, tw = x + 94, w - 260
    local lines = wrapLines(dialog.text, fonts.small, tw)
    for i = 1, min(6, #lines) do
        txt(lines[i], tx2, y + 14 + (i - 1) * 13, fonts.small)
    end
    if dialog.page == "gift" then
        local gifts = giftableItems()
        txt("Выберите подарок (ЛКМ), Esc — назад:", tx2, y + 92, fonts.tiny, 0.55, 0.3, 0.2)
        local visible = 4
        dialog.giftOffset = min(max(0, #gifts - visible), max(0, dialog.giftOffset))
        ui.areas[#ui.areas + 1] = { x = tx2, y = y + 100, w = tw, h = 44, id = "gift" }
        if #gifts == 0 then
            txt("Нет подарков. Купите матча/веер в «Итибан» или соберите урожай.", tx2, y + 106, fonts.tiny, 0.4, 0.35, 0.28)
        end
        for i = 1, #gifts do
            local row = i - 1 - dialog.giftOffset
            if row >= 0 and row < visible then
                local g = gifts[i]
                local gy = y + 104 + row * 11
                itemIcon(g.id, tx2, gy - 2, 0.45)
                local fav = g.id == n.fav and "  ♥ ЛЮБИМОЕ" or ""
                button(tx2 + 14, gy - 2, tw - 20, 11, itemName(g.id) .. " ×" .. g.count .. fav, function()
                    local ok, msg = NPC.gift(n, g.id)
                    dialog.text = msg
                    dialog.page = "main"
                    if ok then
                        Audio.play("gift")
                        burst(T.ui.heart, player.x, player.y - 24, 3, 40, 0.9)
                    else
                        Audio.play("error")
                    end
                    scheduleCheck()
                end, { font = fonts.tiny })
            end
        end
        button(x + w - 150, y + h - 26, 130, 18, "Назад к разговору", function()
            dialog.page = "main"
        end, { font = fonts.tiny })
    else
        local opts = dialogOptions()
        ui.nav = { sel = dialog.sel, n = #opts }
        for i, o in ipairs(opts) do
            button(x + w - 158, y + 12 + (i - 1) * 24, 146, 20, o[1], o[2], { selected = dialog.sel == i, font = fonts.tiny })
        end
    end
end

-- ============================================================
-- ИТОГИ ДНЯ (SLEEP_SUMMARY)
-- ============================================================

local function drawSummary()
    img(T.backdrop, 0, 0, VW / 480)
    rect(0, 0, VW, VH, 0.04, 0.04, 0.12, 0.6)
    local x, y, w, h = VW / 2 - 200, 24, 400, VH - 48
    paperPanel(x, y, w, h, "Итоги дня — новое утро")
    local s = M.state
    local yy = y + 16
    if summaryNote then
        txt(summaryNote, x + 14, yy, fonts.small, 0.75, 0.22, 0.17)
        yy = yy + 16
    end
    txt("Наступил день " .. s.day .. " • " .. M.SEASONS[s.season] .. ", год " .. s.year, x + 14, yy, fonts.mid, 0.66, 0.5, 0.1)
    yy = yy + 20
    local wnames = { sun = "Ясно", rain = "Дождь (грядки политы!)", storm = "Ливень (грядки политы!)", snow = "Снег" }
    txt("Погода: " .. (wnames[s.weather] or "Ясно"), x + 14, yy, fonts.small)
    yy = yy + 18
    txt("Ящик отгрузки — продано за ночь:", x + 14, yy, fonts.small, 0.75, 0.22, 0.17)
    yy = yy + 14
    if summary and #summary.sold > 0 then
        for i = 1, min(7, #summary.sold) do
            local b = summary.sold[i]
            itemIcon(b.id, x + 18, yy - 2, 0.5)
            txt(itemName(b.id) .. " ×" .. b.count .. "  →  " .. b.gain .. " ¥", x + 34, yy, fonts.tiny)
            yy = yy + 13
        end
        if #summary.sold > 7 then
            txt("…и ещё " .. (#summary.sold - 7) .. " позиций", x + 18, yy, fonts.tiny, 0.4, 0.35, 0.28)
            yy = yy + 13
        end
    else
        txt("Ящик был пуст. Кладите урожай в ящик у двери днём!", x + 18, yy, fonts.tiny, 0.4, 0.35, 0.28)
        yy = yy + 13
    end
    img(T.ui.coin, x + 14, yy, 1)
    txt("Выручка: +" .. (summary and summary.earned or 0) .. " ¥   Баланс: " .. s.money .. " ¥", x + 32, yy, fonts.small, 0.3, 0.5, 0.2)
    yy = yy + 18
    txt("Созревших грядок: " .. (summary and summary.grown or 0), x + 14, yy, fonts.tiny)
    yy = yy + 12
    if summary and summary.eggs then
        txt("Животные: яйца ×" .. summary.eggs .. ", молоко ×" .. (summary.milk or 0), x + 14, yy, fonts.tiny)
        yy = yy + 12
    end
    txt("Энергия восстановлена: " .. floor(s.energy) .. "/" .. M.maxEnergy(), x + 14, yy, fonts.tiny)
    yy = yy + 12
    txt("Новые заказы на Доске Объявлений (3 шт.)", x + 14, yy, fonts.tiny)
    yy = yy + 12
    txt("Автосохранение: komorebi.sqlite ✓", x + 14, yy, fonts.tiny, 0.3, 0.5, 0.25)
    button(x + w / 2 - 80, y + h - 30, 160, 22, "Встать с футона (Enter)", function()
        game_state = "HOUSE_INTERIOR"
        placePlayer(3, 6)
        snapCamera(W.interior)
        Audio.play("click")
    end, { selected = true })
    ui.nav = { sel = 1, n = 1, enter = function()
        game_state = "HOUSE_INTERIOR"
        placePlayer(3, 6)
        snapCamera(W.interior)
    end }
end

-- ============================================================
-- ПЛАШКИ, ТОСТЫ, СООБЩЕНИЯ, ЗАТЕМНЕНИЕ
-- ============================================================

local function drawToasts(dt)
    local y = VH - 96
    for i = #toasts, 1, -1 do
        local t = toasts[i]
        local a = min(1, 4 - t.t)
        if a <= 0 then table.remove(toasts, i) end
    end
    for i = #toasts, 1, -1 do
        local t = toasts[i]
        local a = min(1, 4 - t.t)
        local w = min(360, fonts.tiny:getWidth(t.text) / U + 14)
        local col = t.kind == "bad" and { 0.75, 0.25, 0.2 } or t.kind == "good" and { 0.3, 0.55, 0.25 } or { 0.35, 0.32, 0.26 }
        rect(6, y, w, 14, 0.96, 0.92, 0.82, 0.9 * a)
        frameRect(6, y, w, 14, col[1], col[2], col[3], a)
        txt(t.text, 12, y + 2, fonts.tiny, col[1], col[2], col[3], a)
        y = y - 17
    end
end

local function updateAch(dt)
    if not achShow and #achQueue > 0 then
        achShow = { a = table.remove(achQueue, 1), t = 0 }
        Audio.play("achieve")
    end
    if achShow then
        achShow.t = achShow.t + dt
        if achShow.t > 4.2 then achShow = nil end
    end
end

local function drawAch()
    if not achShow then return end
    local t = achShow.t
    local slide
    if t < 0.5 then
        slide = (t / 0.5) ^ 0.5
    elseif t > 3.7 then
        slide = max(0, 1 - (t - 3.7) / 0.5)
    else
        slide = 1
    end
    local w, h = 336, 64
    local x = VW / 2 - w / 2
    local y = -h + slide * (h + 10)
    img(T.ui.toast, x, y, w / 240)
    img(T.ui.seal, x + 12, y + 18, 1.1)
    txt("ДОСТИЖЕНИЕ ОТКРЫТО", x + 50, y + 8, fonts.tiny, 0.66, 0.5, 0.1)
    txt(achShow.a.name, x + 50, y + 20, fonts.mid, 0.75, 0.22, 0.17)
    txt("Бонус: " .. bonusText(achShow.a.bonus), x + 50, y + 40, fonts.tiny, 0.3, 0.45, 0.25)
    if random() < 0.3 then
        spawnP(T.particles.sparkle, x + random() * w, y + random() * h, random() * 20 - 10, -20, 0.6, { screen = true, add = true })
    end
end

local function drawMsgBox()
    if not msgBox then return end
    rect(0, 0, VW, VH, 0, 0, 0, 0.5)
    local w, h = 340, 120
    local x, y = VW / 2 - w / 2, VH / 2 - h / 2
    paperPanel(x, y, w, h, msgBox.title or "Сообщение")
    local lines = wrapLines(msgBox.text, fonts.small, w - 28)
    for i = 1, min(4, #lines) do
        txt(lines[i], x + 14, y + 16 + (i - 1) * 13, fonts.small)
    end
    if msgBox.yes then
        button(x + w / 2 - 110, y + h - 28, 100, 20, "Да", function()
            local cb = msgBox.yes
            msgBox = nil
            cb()
        end, { selected = true })
        button(x + w / 2 + 10, y + h - 28, 100, 20, "Нет", function() msgBox = nil end)
    else
        button(x + w / 2 - 50, y + h - 28, 100, 20, "Ясно (E)", function() msgBox = nil end, { selected = true })
    end
end

local function drawFade()
    if fade > 0 then
        rect(0, 0, VW, VH, 0, 0, 0, fade)
    end
end

-- ============================================================
-- LOVE CALLBACKS
-- ============================================================

function love.load()
    love.graphics.setDefaultFilter("nearest", "nearest")
    loadFontData()
    computeScale()
    rebuildFonts()
    worldCanvas = lg.newCanvas(VW, VH)
    worldCanvas:setFilter("nearest", "nearest")
    math.randomseed(os.time())
    -- экран загрузки с прогрессом генерации текстур
    local function progress(label, frac)
        loadingLabel, loadingFrac = label, frac
        love.event.pump()
        lg.origin()
        lg.clear(0.09, 0.08, 0.12, 1)
        lg.setFont(fonts.big)
        lg.setColor(0.96, 0.87, 0.6, 1)
        lg.printf("Коморэби: Сад Тысячи Лепестков", 0, OY + 130 * U, lg.getWidth(), "center")
        lg.setFont(fonts.small)
        lg.setColor(0.9, 0.85, 0.75, 1)
        lg.printf(label .. "… " .. floor(frac * 100) .. "%", 0, OY + 170 * U, lg.getWidth(), "center")
        local bw = 300 * U
        local bx = (lg.getWidth() - bw) / 2
        lg.setColor(0.3, 0.25, 0.2, 1)
        lg.rectangle("fill", bx, OY + 200 * U, bw, 10 * U)
        lg.setColor(0.85, 0.71, 0.29, 1)
        lg.rectangle("fill", bx, OY + 200 * U, bw * frac, 10 * U)
        lg.setColor(1, 1, 1, 1)
        lg.present()
    end
    T.load(progress)
    love.window.setIcon(T.windowIcon)
    settings = M.loadSettings()
    applyVideo()
    NPC.register(M)
    refreshSaveInfo()
    game_state = "MENU"
    menuMode = "main"
end

function love.update(dt)
    dt = min(dt, 0.05)
    time = time + dt
    Audio.update(dt)
    updateParticles(dt)
    updateAch(dt)
    for _, t in ipairs(toasts) do t.t = t.t + dt end
    if fadeDir == 1 then
        fade = fade + dt * 4
        if fade >= 1 then
            fade = 1
            fadeDir = -1
            if fadeCb then local cb = fadeCb fadeCb = nil cb() end
        end
    elseif fadeDir == -1 then
        fade = fade - dt * 4
        if fade <= 0 then fade = 0 fadeDir = 0 end
    end
    if game_state == "WORLD" or game_state == "MINE" or game_state == "HOUSE_INTERIOR" then
        if not msgBox and fadeDir == 0 then
            updatePlay(dt)
        end
    end
end

function love.draw()
    computeScale()
    uiReset()
    lg.clear(0, 0, 0, 1)
    if game_state == "MENU" then
        drawMenu()
    elseif game_state == "SETTINGS" then
        drawSettings()
    elseif game_state == "WORLD" then
        drawWorldScene(W.map, "world")
        drawHUD()
        drawHotbar()
        drawHints()
    elseif game_state == "HOUSE_INTERIOR" then
        drawWorldScene(W.interior, "house")
        drawHUD()
        drawHotbar()
        drawHints()
    elseif game_state == "MINE" then
        drawWorldScene(W.mine, "mine")
        drawHUD()
        drawHotbar()
        drawHints()
    elseif game_state == "SCROLL_MENU" then
        drawScroll()
    elseif game_state == "SHOP_AND_TRADE" then
        drawShop()
    elseif game_state == "DIALOG_NPC" then
        drawDialog()
    elseif game_state == "SLEEP_SUMMARY" then
        drawSummary()
    end
    drawToasts()
    drawAch()
    drawMsgBox()
    drawFade()
end

local function closeToPlay()
    if game_state == "SCROLL_MENU" or game_state == "SHOP_AND_TRADE" then
        game_state = returnState
        Audio.play("click")
        return true
    end
    if game_state == "DIALOG_NPC" then
        if dialog.page == "gift" then
            dialog.page = "main"
        else
            game_state = returnState
        end
        Audio.play("click")
        return true
    end
    return false
end

function love.keypressed(key)
    if msgBox then
        if key == "escape" or key == "e" or key == "return" or key == "space" then
            if msgBox.yes then
                if key == "return" or key == "e" then
                    local cb = msgBox.yes
                    msgBox = nil
                    cb()
                else
                    msgBox = nil
                end
            else
                msgBox = nil
            end
        end
        return
    end
    if key == "f5" and runActive then
        saveGame()
        return
    end
    if game_state == "MENU" then
        local opts = menuOptions()
        if key == "up" then menuSel = max(1, menuSel - 1) Audio.play("click") end
        if key == "down" then menuSel = min(#opts, menuSel + 1) Audio.play("click") end
        if key == "return" or key == "space" then
            menuSel = min(menuSel, #opts)
            opts[menuSel][2]()
        end
        if key == "escape" and menuMode == "pause" then
            setScene("WORLD")
        end
        return
    end
    if game_state == "SETTINGS" then
        local rows = ui.settingsRows
        if rows then
            if key == "up" then setSel = max(1, setSel - 1) end
            if key == "down" then setSel = min(#rows + 1, setSel + 1) end
            if key == "left" and setSel <= #rows then rows[setSel].dec() M.saveSettings(settings) end
            if key == "right" and setSel <= #rows then rows[setSel].inc() M.saveSettings(settings) end
            if key == "return" and setSel <= #rows then rows[setSel].inc() M.saveSettings(settings) end
        end
        if key == "escape" then
            M.saveSettings(settings)
            game_state = "MENU"
        end
        return
    end
    if game_state == "SLEEP_SUMMARY" then
        if key == "return" or key == "space" or key == "e" or key == "escape" then
            game_state = "HOUSE_INTERIOR"
            placePlayer(3, 6)
            snapCamera(W.interior)
        end
        return
    end
    if game_state == "SCROLL_MENU" then
        if key == "escape" or key == "tab" or key == "i" then closeToPlay() return end
        if key == "m" then scroll.tab = 2 scroll.offset = 0 return end
        if key == "j" then scroll.tab = 4 scroll.offset = 0 return end
        if key == "left" then scroll.tab = max(1, scroll.tab - 1) scroll.offset = 0 end
        if key == "right" then scroll.tab = min(6, scroll.tab + 1) scroll.offset = 0 end
        if key >= "1" and key <= "9" and scroll.tab == 1 then
            M.state.sel = tonumber(key)
        end
        return
    end
    if game_state == "SHOP_AND_TRADE" then
        if key == "escape" or key == "e" then closeToPlay() return end
        if key == "left" then shop.tab = max(1, shop.tab - 1) shop.offset = 0 end
        if key == "right" then shop.tab = min(#shopTabs(), shop.tab + 1) shop.offset = 0 end
        return
    end
    if game_state == "DIALOG_NPC" then
        if key == "escape" then closeToPlay() return end
        if dialog.page == "main" then
            local opts = dialogOptions()
            if key == "up" then dialog.sel = max(1, dialog.sel - 1) end
            if key == "down" then dialog.sel = min(#opts, dialog.sel + 1) end
            if key == "return" or key == "e" then
                dialog.sel = min(dialog.sel, #opts)
                opts[dialog.sel][2]()
            end
        end
        return
    end
    -- WORLD / MINE / HOUSE_INTERIOR
    if key == "escape" then
        returnState = game_state
        menuMode = "pause"
        menuSel = 1
        game_state = "MENU"
        return
    end
    if key == "space" then useTool() return end
    if key == "e" or key == "return" then interact() return end
    if key == "tab" or key == "i" then openScroll(1) return end
    if key == "m" then openScroll(2) return end
    if key == "j" then openScroll(4) return end
    if key >= "1" and key <= "9" then
        M.state.sel = tonumber(key)
        Audio.play("click")
        return
    end
end

function love.mousepressed(mx, my, btn)
    local x, y = vx(mx), vy(my)
    for i = #ui.buttons, 1, -1 do
        local b = ui.buttons[i]
        if x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h then
            if btn == 1 and b.cb then b.cb() return end
            if btn == 2 and b.right then b.right() return end
            if btn == 2 and not b.right then return end
        end
    end
    if msgBox then return end
    if btn == 1 and (game_state == "WORLD" or game_state == "MINE" or game_state == "HOUSE_INTERIOR") then
        useTool()
    end
    if btn == 2 and game_state == "WORLD" then
        waypoint = nil
    end
end

function love.wheelmoved(wx, wy2)
    local dir = wy2 > 0 and -1 or 1
    if game_state == "WORLD" or game_state == "MINE" or game_state == "HOUSE_INTERIOR" then
        local s = M.state
        s.sel = ((s.sel - 1 + dir) % 9) + 1
        Audio.play("click")
        return
    end
    if game_state == "SCROLL_MENU" then
        scroll.offset = max(0, scroll.offset + dir * 2)
        return
    end
    if game_state == "SHOP_AND_TRADE" then
        shop.offset = max(0, shop.offset + dir * 2)
        return
    end
    if game_state == "DIALOG_NPC" and dialog.page == "gift" then
        dialog.giftOffset = max(0, dialog.giftOffset + dir)
        return
    end
end

function love.resize()
    computeScale()
    rebuildFonts()
end

function love.quit()
    if runActive then
        saveGame(true)
    end
    if settings then
        M.saveSettings(settings)
    end
end
