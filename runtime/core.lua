local runtime = ...
local api = SlotboundModAPI
local elapsed, spins, waveTime = 0, 0, 0
local previous, lastBattle, lastSlot
local regen, credit, cheatBattle = false, false, nil

local function active()
    return (phase == "spin" or phase == "battle") and battlefield and battlefield.wave
        and not battlefield.gameOver and not battlefield.gameClear
        and not (battlefield.victoryPending and battlefield.victoryPending.active) or false
end

local function living(unit)
    return not unit.dying and not unit.dead and unit.alive ~= false and (unit.hp or 0) > 0
end

local function count(units)
    local total = 0
    for _, unit in ipairs(units or {}) do
        if living(unit) then total = total + 1 end
    end
    return total
end

function api.state()
    local battle = battlefield or {}
    local wave = battle.wave or {}
    return { phase = phase or "loading", stage = battle.currentStage or CurrentStage or 1,
        wave = wave.id or 0, battling = phase == "battle" and wave.active == true,
        spinning = phase == "spin" and slot and slot.spin and slot.spin.active or false,
        active = active(), coins = coins, cost = spinCost, credits = freeSpinCredits,
        rerolls = coreFreeRerollsRemaining, hearts = battle.baseHP, essence = jungsu,
        allies = count(battle.allies), enemies = count(battle.enemies),
        seconds = elapsed, waveSeconds = waveTime, spins = spins }
end

local function heal()
    local healed = 0
    for _, unit in ipairs(battlefield.allies or {}) do
        local maximum = unit.maxhp or unit.maxHp
        if living(unit) and maximum and unit.hp < maximum then
            unit.hp = maximum
            healed = healed + 1
        end
    end
    return true, "Healed " .. healed .. " allies"
end

local function observe(dt)
    if lastBattle ~= battlefield or phase == "menu" or (battlefield and (battlefield.gameOver or battlefield.gameClear)) then
        elapsed, spins, waveTime = 0, 0, 0
    end
    if cheatBattle ~= battlefield or phase == "menu" or (battlefield and (battlefield.gameOver or battlefield.gameClear)) then
        regen, credit = false, false
    end
    local current = api.state()
    local changed = previous and (lastBattle ~= battlefield or previous.wave ~= current.wave)
    if previous and previous.battling and (changed or not current.battling) then
        runtime.emit("waveEnded", previous.wave, previous.waveSeconds)
    end
    if previous and previous.spinning and (lastSlot ~= slot or not current.spinning) then
        runtime.emit("spinEnded", previous.spins)
    end
    if not previous or previous.phase ~= current.phase then
        runtime.emit("phaseChanged", current.phase, previous and previous.phase)
    end
    if current.battling and (changed or not previous or not previous.battling) then
        waveTime = 0
        runtime.emit("waveStarted", current.wave)
    end
    if current.spinning and (not previous or not previous.spinning or lastSlot ~= slot) then
        spins = spins + 1
        runtime.emit("spinStarted", spins)
    end
    if current.active then
        elapsed = elapsed + dt
        if current.battling then
            waveTime = waveTime + dt
            if regen then heal() end
        end
        if credit and phase == "spin" and freeSpinCredits == 0 then freeSpinCredits = 1 end
        if api.get("comfort", "motion") == 1 then
            battlefield.cameraShake = nil
            if spinShake then spinShake.amp = 0 end
        end
    end
    current.waveSeconds, current.spins = waveTime, spins
    previous, lastBattle, lastSlot = current, battlefield, slot
end

local choices = { [0] = "Off", "On" }
local preferences = {
    id = "comfort", name = "Comfort", api = 1, version = api.release,
    settings = {
        pause = { label = "Pause while menu is open", min = 0, max = 1, default = 1, labels = choices, order = 1 },
        motion = { label = "Reduce camera & reel shake", min = 0, max = 1, default = 0, labels = choices, order = 2 },
        hud = { label = "Run display", min = 0, max = 2, default = 0, order = 3,
            labels = { [0] = "Off", "Compact", "Detailed" } },
        corner = { label = "Display position", min = 1, max = 4, default = 1, order = 4,
            labels = { "Top left", "Top right", "Low left", "Low right" } },
        scale = { label = "Display size", min = 1, max = 3, default = 2, order = 5,
            labels = { "Small", "Medium", "Large" } },
        fps = { label = "Frame rate in display", min = 0, max = 1, default = 0, labels = choices, order = 6 },
    },
}

local cheats = { id = "cheats", name = "Cheats", api = 1, version = api.release }
function cheats.setup(mod)
    local function action(key, title, callback)
        mod.action(key, title, function()
            if not active() then return false, "Enter a live run first" end
            cheatBattle = battlefield
            return callback()
        end)
    end
    local function grant(key, title, target, amount)
        action(key, title, function()
            local before = _G[target]
            if type(before) ~= "number" or before < 0 or before + amount > 999999 then
                return false, "Unavailable or at limit"
            end
            _G[target] = before + amount
            if target == "coins" then displayCoins = coins end
            if target == "jungsu" then
                displayJungsu = jungsu
                if ui then ui.jungsuBalanceTarget = jungsu end
            end
            return true, title .. "   ·   Total " .. _G[target]
        end)
    end
    grant("coins", "+100 coins", "coins", 100)
    grant("essence", "+10 essence", "jungsu", 10)
    grant("free", "+5 free spins", "freeSpinCredits", 5)
    grant("rerolls", "+3 free rerolls", "coreFreeRerollsRemaining", 3)
    action("hearts", "+3 base hearts", function()
        local health = battlefield.baseHP
        if type(health) ~= "number" or health <= 0 or health > 996 then return false, "Base unavailable or at limit" end
        battlefield.baseHP, battlefield._prevBaseHP = health + 3, health + 3
        return true, "Base hearts   ·   " .. battlefield.baseHP
    end)
    action("heal", "Heal living allies", heal)
    action("regen", "Auto-heal allies", function() regen = not regen end)
    action("supply", "Refill free spins", function() credit = not credit end)
    mod.on("ready", function() observe(0) end)
end

local font
local function draw()
    local mode = api.get("comfort", "hud")
    if not active() or (mode == 0 and not regen and not credit) then return end
    local graphics = love.graphics
    font = font or graphics.newFont(15)
    local state = api.state()
    local lines = {}
    if mode > 0 then
        local wave = state.wave + (phase == "spin" and 1 or 0)
        lines[1] = ("Stage %s   •   Wave %s   •   %02d:%02d"):format(state.stage, wave, elapsed / 60, elapsed % 60)
        if api.get("comfort", "fps") == 1 then lines[1] = lines[1] .. "   •   " .. love.timer.getFPS() .. " fps" end
        if mode == 2 then
            lines[2] = ("%d spins   •   %d credits   •   %d rerolls"):format(spins, state.credits or 0, state.rerolls or 0)
            if state.battling then
                lines[3] = ("%d allies   •   %d enemies   •   %.1fs"):format(state.allies, state.enemies, waveTime)
            elseif state.cost and state.cost > 0 and state.coins then
                lines[3] = ("%d spins at current cost (%d)"):format(math.floor(state.coins / state.cost), state.cost)
            end
        end
    end
    if regen or credit then lines[#lines + 1] = "CHEATS   " .. (regen and "Heal  " or "") .. (credit and "Free spins" or "") end
    local width, height = 0, #lines * 21 + 12
    for _, line in ipairs(lines) do width = math.max(width, font:getWidth(line) + 24) end
    local corner = api.get("comfort", "corner")
    local screenW, screenH = graphics.getDimensions()
    local scale = math.min((screenW - 20) / width, (0.6 + api.get("comfort", "scale") * .2) * math.max(1, screenH / 900))
    graphics.origin()
    graphics.setShader()
    graphics.setScissor()
    graphics.translate(corner % 2 == 0 and screenW - width * scale - 10 or 10, corner > 2 and screenH - height * scale - 10 or 10)
    graphics.scale(scale)
    graphics.setColor(.08, .05, .12, .86)
    graphics.rectangle("fill", 0, 0, width, height, 6)
    graphics.setFont(font)
    graphics.setColor(1, .88, .64)
    graphics.print(table.concat(lines, "\n"), 12, 7)
end

runtime.cheatStatus = function(key)
    if key == "regen" then return regen and "On" or "Off" end
    if key == "supply" then return credit and "On" or "Off" end
end
return { preferences = preferences, cheats = cheats, draw = draw, observe = observe }
