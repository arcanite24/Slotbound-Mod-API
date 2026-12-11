local speed = { battle = 0, slot = 1 }

local function installCombatHook(battleSpeed)
    local steps, multiplier = battleSpeed.steps, battleSpeed.multiplier
    local function active(battle)
        return speed.battle > 0 and battle.mode == "battle" and not battle.gameOver
            and not battle.gameClear and not (battle.victoryPending and battle.victoryPending.active)
            and battle.wave and battle.wave.active == true
    end
    battleSpeed.steps = function(battle, dt, ...)
        if battle and not battle._speedSubStep and dt > 0 and active(battle) then
            return speed.battle
        end
        return steps(battle, dt, ...)
    end
    battleSpeed.multiplier = function(battle, ...)
        if battle and active(battle) then return 1 end
        return multiplier(battle, ...)
    end
end

local function slotSteps(machine)
    for _, reel in ipairs(machine.reels) do
        if reel.spinning and reel.manualStop and not reel.manualStopRequested then
            return 1
        end
    end
    if machine.spin.active or machine:isNudging() or machine._cellIconMorph
        or machine._cellIconMorphImpactDelay
        or (machine._doubleLedgerCascade and machine._doubleLedgerCascade.active) then
        return speed.slot
    end
    return 1
end

local function installSlotHook(slot)
    local new = slot.new
    slot.new = function(...)
        local machine = new(...)
        local update = machine.update
        machine.update = function(self, dt, ...)
            if speed.slot == 1 or dt <= 0 then return update(self, dt, ...) end
            local count = slotSteps(self)
            update(self, dt, ...)
            for step = 2, count do
                if slotSteps(self) == 1 then break end
                update(self, dt, ...)
            end
        end
        return machine
    end
end

return {
    id = "core-speed",
    name = "Speed",
    version = SlotboundModAPI and SlotboundModAPI.release,
    api = 1,
    settings = {
        battle = { min = 0, max = 20, default = 0, label = "Battle speed", labels = { [0] = "In-game" } },
        slot = { min = 1, max = 10, default = 1, label = "Reel animations" },
    },
    setup = function(context)
        speed.battle = context.get("battle")
        speed.slot = context.get("slot")
        context.on("settingChanged", function(id, name, value)
            if id == "core-speed" then speed[name] = value end
        end)
        installCombatHook(require("src.game.combat").battle_speed)
        installSlotHook(require("src.game.slot"))
        if context.action then
            local function preset(key, title, battle, slot)
                context.action(key, title, function()
                    return context.configure({ battle = battle, slot = slot })
                end)
            end
            preset("brisk", "Brisk     3× battle  /  2× reels", 3, 2)
            preset("fast", "Fast     5× battle  /  3× reels", 5, 3)
            preset("rush", "Rush     10× battle  /  5× reels", 10, 5)
            preset("turbo", "Turbo     20× battle  /  10× reels", 20, 10)
        end
    end,
}
