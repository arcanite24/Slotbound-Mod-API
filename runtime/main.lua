local original, createAPI, createSpeed, createPanel, createCore = ...
original(select(6, ...))
local runtime = createAPI()
local core = createCore(runtime)
runtime.register(createSpeed())
runtime.register(core.preferences)
runtime.register(core.cheats)

local panel = createPanel(runtime)
local load, update, draw = love.load, love.update, love.draw
love.load = function(...)
    load(...)
    runtime.loadAddons()
    runtime.emit("ready")
end
love.update = function(dt)
    if panel.isOpen() and SlotboundModAPI.get("comfort", "pause") == 1 then return end
    runtime.emit("beforeUpdate", dt)
    update(dt)
    core.observe(dt)
    runtime.emit("update", dt)
end
love.draw = function()
    draw()
    love.graphics.push("all")
    core.draw()
    love.graphics.pop()
    runtime.emit("draw")
    panel.draw()
end

local function intercept(name, handler)
    local previous = love[name]
    love[name] = function(...)
        if handler(...) then return end
        if previous then return previous(...) end
    end
end
for _, name in ipairs({ "keypressed", "mousepressed", "wheelmoved", "gamepadpressed" }) do
    intercept(name, function(...)
        if panel[name](...) then return true end
        if name == "keypressed" or name == "mousepressed" then runtime.emit(name, ...) end
    end)
end
for _, name in ipairs({ "keyreleased", "textinput", "mousereleased", "touchpressed", "touchmoved",
    "touchreleased", "mousemoved", "gamepadreleased", "gamepadaxis" }) do
    intercept(name, panel.isOpen)
end
local quit = love.quit
love.quit = function(...)
    if quit and quit(...) then return true end
    runtime.emit("shutdown")
end
