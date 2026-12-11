local original, createAPI, createSpeed, createPanel, createCore = ...
local position = love.mouse and love.mouse.getPosition
original(select(6, ...))
local runtime = createAPI()
local core = createCore(runtime)
runtime.register(createSpeed())
runtime.register(core.preferences)
runtime.register(core.cheats)

local panel = createPanel(runtime, position)
local installPointer
local load, update, draw = love.load, love.update, love.draw
love.load = function(...)
    load(...)
    installPointer()
    runtime.loadAddons()
    runtime.emit("ready")
end
love.update = function(dt)
    panel.poll()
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
installPointer = function()
    intercept("mousepressed", function(...)
        if panel.mousepressed(...) then return true end
        runtime.emit("mousepressed", ...)
    end)
    intercept("mousereleased", panel.release)
    intercept("mousemoved", panel.moved)
    intercept("wheelmoved", panel.wheelmoved)
end
for _, name in ipairs({ "keypressed", "gamepadpressed" }) do
    intercept(name, function(...)
        if panel[name](...) then return true end
        if name == "keypressed" then runtime.emit(name, ...) end
    end)
end
for _, name in ipairs({ "keyreleased", "textinput", "touchpressed", "touchmoved",
    "touchreleased", "gamepadreleased", "gamepadaxis" }) do
    intercept(name, panel.isOpen)
end
local quit = love.quit
love.quit = function(...)
    if quit and quit(...) then return true end
    runtime.emit("shutdown")
end
