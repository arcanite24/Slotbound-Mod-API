local files, rendered = {}, {}
local function noop() end
local fs = {
    read = function(path) return files[path] end,
    write = function(path, value) files[path] = value; return true end,
    getInfo = function(path) return files[path] and {} end,
    remove = function(path) files[path] = nil; return true end,
    getSaveDirectory = function() return "" end,
    createDirectory = noop,
    getDirectoryItems = function()
        local names = {}
        for path in pairs(files) do
            local name = path:match("^mods/(.+)$")
            if name then table.insert(names, name) end
        end
        return names
    end,
}
os.rename = function(source, target)
    files[target:sub(2)] = assert(files[source:sub(2)])
    return fs.remove(source:sub(2))
end
local graphics = setmetatable({
    newFont = function() return { getWidth = function(_, text) return #text * 8 end } end,
    getDimensions = function() return 800, 596 end,
    print = function(text) rendered[text] = true end,
}, { __index = function() return noop end })
love = { filesystem = fs, graphics = graphics, keyboard = { isDown = function() return false end } }
package.loaded["src.game.combat"] = { battle_speed = { steps = function() return 1 end } }
package.loaded["src.game.slot"] = { new = function() return { update = function(self) self.calls = self.calls + 1 end,
    calls = 0, reels = {}, spin = {active = true} } end }
local function start()
    local function original()
        love.load, love.update, love.draw = noop, noop, noop
        phase = "menu"
    end
    assert(loadfile("runtime/main.lua"))(original, assert(loadfile("runtime/api.lua")),
        assert(loadfile("runtime/speed.lua")), assert(loadfile("runtime/panel.lua")), assert(loadfile("runtime/core.lua")))
    love.load()
    return SlotboundModAPI
end
local cursorX, cursorY, down, visible = 0, 0, false, false
love.mouse = {
    getPosition = function() return cursorX, cursorY end,
    isVisible = function() return visible end,
    setVisible = function(value) visible = value end,
    isDown = function() return down end,
}
files["mod-settings/core-speed.ini"] = "battle=5\nslot=3\n"
files["mods/a.lua"] = [[return {id='observer',api=1,requires={'provider'},setup=function(mod)
    mod.subscribe('provider','pulse',function(value) pulse=value end)
    mod.on('waveStarted',function(id) started=id end)
    mod.on('waveEnded',function(id) ended=id end)
    mod.on('spinStarted',function() spins=(spins or 0)+1 end)
    mod.on('spinEnded',function() stopped=true end)
    mod.on('update',function() failures=(failures or 0)+1; error('listener') end)
end}]]
files["mods/z.lua"] = [[return {id='provider',api=1,setup=function(mod)
    mod.on('ready',function() mod.publish('pulse',42) end)
end}]]
files["mods/bad.lua"] = "error('bad file')"
files["mods/cycle.lua"] = "return {id='loop',api=1,requires={'loop'}}"
files["mods/missing.lua"] = "return {id='missing',api=1,requires={'absent'}}"
files["mods/fail.lua"] = "return {id='fail',api=1,setup=function(mod) mod.on('ready',function() leaked=true end); error('setup') end}"
local api = start()
assert(#api.list() == 5 and pulse == 42 and not leaked)
assert(api.get('core-speed','battle') == 5 and api.get('core-speed','slot') == 3)
assert(not api.configure('core-speed',{battle=12,slot=11}))
assert(api.get('core-speed','battle') == 5)
local write = fs.write
fs.write = function() return false, 'disk full' end
assert(not api.invoke('core-speed','turbo') and api.get('core-speed','battle') == 5)
fs.write = write
assert(api.invoke('core-speed','turbo'))
local machine = require('src.game.slot').new()
machine:update(.01)
assert(machine.calls == 10)
machine.reels[1] = {spinning=true,manualStop=true}
machine:update(.01)
assert(machine.calls == 11)
assert(not api.invoke('cheats','coins'))
phase, coins, jungsu, coreFreeRerollsRemaining, freeSpinCredits = 'spin', 50, 2, 0, 0
battlefield = {wave={id=1,active=false},baseHP=5,allies={{hp=2,maxhp=5},{dying=true,hp=1,maxhp=3}}}
slot = machine
love.update(.1)
love.keypressed('f7')
love.draw()
assert(rendered['20×'] and rendered['10×'])
love.update(.1)
assert(api.state().seconds == .1)
assert(visible)
cursorX, cursorY, down = 430, 110, true
love.mousepressed(0,0,1)
love.mousereleased(0,0,1)
cursorX, cursorY = 130, 165
love.update(.1)
love.mousepressed(0,0,1)
love.update(.1)
love.keypressed('return',nil,true)
assert(coins == 50)
love.mousereleased(0,0,1)
love.mousepressed(0,0,1)
down = false
love.mousereleased(0,0,1)
assert(coins == 150 and displayCoins == 150)
love.gamepadpressed({},'b')
assert(not visible)
for _, name in ipairs({'essence','free','rerolls','hearts','regen','supply'}) do assert(api.invoke('cheats',name)) end
assert(jungsu == 12 and freeSpinCredits == 5 and coreFreeRerollsRemaining == 3 and battlefield.baseHP == 8)
machine.spin.active, freeSpinCredits = false, 0
love.update(.1)
assert(stopped and spins == 1 and freeSpinCredits == 1)
phase, battlefield.wave.active, battlefield.mode = 'battle', true, 'battle'
assert(require('src.game.combat').battle_speed.steps(battlefield,.1) == 20)
love.update(.1)
assert(started == 1 and battlefield.allies[1].hp == 5 and battlefield.allies[2].hp == 1)
phase = 'menu'
love.update(.1)
assert(ended == 1 and failures == 1)
freeSpinCredits, phase = 0, 'spin'
love.update(.1)
assert(freeSpinCredits == 0)
assert(api.reset('core-speed') and files['mod-settings/core-speed.ini'] == 'battle=0\nslot=1\n')
files['mod-settings/safe-mode'] = '1'
love = { filesystem = fs, graphics = graphics }
assert(#start().list() == 3)
print('Runtime checks passed')
