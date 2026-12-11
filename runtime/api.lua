local fs = love.filesystem
local api = { version = 1, release = "1.1.0" }
local mods, order, issues, addons = {}, {}, {}, {}
local events = { ready = {}, update = {}, draw = {}, settingChanged = {}, beforeUpdate = {},
    phaseChanged = {}, waveStarted = {}, waveEnded = {}, spinStarted = {}, spinEnded = {},
    keypressed = {}, mousepressed = {}, shutdown = {} }
local folder = "mod-settings"

local function report(id, message)
    print("[Slotbound Mod API] " .. id .. ": " .. tostring(message))
end

local function failure(id, message)
    report(id, message)
    issues[#issues + 1] = id .. " · " .. tostring(message):match("[^\r\n]*")
    if #issues > 30 then table.remove(issues, 1) end
end

local function emit(event, ...)
    local list = events[event]
    for index = 1, #list do
        local listener = list[index]
        if listener.active then
            if event == "draw" then love.graphics.push("all") end
            local ok, message = pcall(listener.callback, ...)
            if event == "draw" then love.graphics.pop() end
            if not ok then
                listener.active = false
                failure(listener.id .. "/" .. event, message)
            end
        end
    end
end

local function integer(value)
    return type(value) == "number" and value > -math.huge
        and value < math.huge and value == math.floor(value)
end

local function validate(key, value, schema)
    return integer(value) and value >= schema[key].min and value <= schema[key].max
end

local function save(mod, values)
    local keys, lines = {}, {}
    for key in pairs(values) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        lines[#lines + 1] = key .. "=" .. values[key] .. "\n"
    end
    local path = folder .. "/" .. mod.id .. ".ini"
    local temporary = path .. ".tmp"
    local ok, message = fs.write(temporary, table.concat(lines))
    if not ok then return nil, message end
    local root = fs.getSaveDirectory() .. "/"
    ok, message = os.rename(root .. temporary, root .. path)
    if not ok and love.system and love.system.getOS() == "Windows" and fs.getInfo(path, "file") then
        local backup = path .. ".previous"
        fs.remove(backup)
        ok, message = os.rename(root .. path, root .. backup)
        if ok then
            ok, message = os.rename(root .. temporary, root .. path)
            if ok then fs.remove(backup) else os.rename(root .. backup, root .. path) end
        end
    end
    if not ok then fs.remove(temporary) end
    return ok, message
end

function api.get(id, key)
    local mod = mods[id]
    return mod and mod.values[key]
end

function api.configure(id, changes)
    local mod = mods[id]
    if not mod or type(changes) ~= "table" then return nil, "Unknown mod or invalid settings" end
    local values, changed = {}, {}
    for key, value in pairs(mod.values) do values[key] = value end
    for key, value in pairs(changes) do
        if not mod.schema[key] then return nil, "Unknown setting" end
        if not validate(key, value, mod.schema) then return nil, "Value outside allowed range" end
        if value ~= values[key] then
            values[key] = value
            changed[#changed + 1] = key
        end
    end
    if #changed == 0 then return true end
    local ok, message = save(mod, values)
    if not ok then return nil, message end
    mod.values = values
    table.sort(changed)
    for _, key in ipairs(changed) do
        if mod.values[key] == values[key] then emit("settingChanged", id, key, values[key]) end
    end
    return true
end

function api.set(id, key, value)
    if type(key) ~= "string" or value == nil then return nil, "Invalid setting" end
    return api.configure(id, { [key] = value })
end

function api.reset(id)
    if not mods[id] then return nil, "Unknown mod" end
    local defaults = {}
    for key, spec in pairs(mods[id].schema) do defaults[key] = spec.default end
    return api.configure(id, defaults)
end

function api.list()
    local result = {}
    for index, mod in ipairs(order) do
        result[index] = { id = mod.id, name = mod.name, version = mod.version }
    end
    return result
end

function api.invoke(id, key, ...)
    local action = mods[id] and mods[id].actions[key]
    if not action then return nil, "Unknown action" end
    local ok, result, message = pcall(action.callback, ...)
    if not ok then failure(id .. "/" .. key, result); return nil, "Action failed" end
    if result == false or (result == nil and message) then return nil, tostring(message or "Unavailable") end
    return true, tostring(message or "Done")
end

local function label(value)
    assert(type(value) == "string" and #value > 0 and #value <= 80 and not value:find("%c"), "Invalid label")
    return value
end

local function register(descriptor)
    assert(type(descriptor) == "table" and descriptor.api == api.version, "Unsupported mod API version")
    local id = descriptor.id
    assert(type(id) == "string" and id:match("^[a-z][a-z0-9_-]*$"), "Invalid mod ID")
    assert(not mods[id], "Duplicate mod ID " .. id)
    local schema, values, actions = {}, {}, {}
    local mod = { id = id, name = label(descriptor.name or id), version = label(descriptor.version or "dev"),
        schema = schema, values = values, actions = actions }
    for key, spec in pairs(descriptor.settings or {}) do
        assert(type(key) == "string" and key:match("^[a-z][a-z0-9_]*$"), "Invalid setting name")
        assert(type(spec) == "table" and integer(spec.min) and integer(spec.max), "Invalid bounds for " .. key)
        schema[key] = { min = spec.min, max = spec.max, default = spec.default, label = label(spec.label or key),
            order = tonumber(spec.order) or 100, labels = {} }
        for number, text in pairs(spec.labels or {}) do
            assert(validate(key, number, schema), "Invalid choice")
            schema[key].labels[number] = label(text)
        end
        assert(validate(key, spec.default, schema), "Invalid default for " .. key)
        values[key] = spec.default
    end
    local path = folder .. "/" .. id .. ".ini"
    local stored = fs.read(path) or fs.read(path .. ".previous")
    if stored then
        for line in stored:gmatch("[^\r\n]+") do
            local key, digits = line:match("^([a-z][a-z0-9_]*)=(%-?%d+)$")
            local value = tonumber(digits)
            if schema[key] and validate(key, value, schema) then values[key] = value end
        end
    end

    local listeners, actionCount = {}, 0
    local committed = false
    local function listen(event, callback)
        assert(events[event] and type(callback) == "function", "Unknown event or invalid callback")
        local listener = { id = id, callback = callback, active = true }
        if committed then
            table.insert(events[event], listener)
        else
            listeners[#listeners + 1] = { event, listener }
        end
        return function() listener.active = false end
    end
    local context = {
        get = function(key) return api.get(id, key) end,
        set = function(key, value) return api.set(id, key, value) end,
        configure = function(changes) return api.configure(id, changes) end,
        log = function(message) report(id, message) end,
        state = api.state,
        action = function(key, title, callback)
            assert(type(key) == "string" and key:match("^[a-z][a-z0-9_]*$") and not actions[key], "Invalid action ID")
            assert(type(callback) == "function", "Expected action callback")
            actionCount = actionCount + 1
            actions[key] = { label = label(title), callback = callback, index = actionCount }
        end,
        on = listen,
        publish = function(topic, ...)
            local name = id .. ":" .. label(topic)
            if events[name] then emit(name, ...) end
        end,
        subscribe = function(owner, topic, callback)
            local name = label(owner) .. ":" .. label(topic)
            events[name] = events[name] or {}
            return listen(name, callback)
        end,
    }
    mods[id] = mod
    local ok, message = pcall(assert(descriptor.setup or function() end), context)
    if not ok then mods[id] = nil; error(message, 0) end
    for _, entry in ipairs(listeners) do
        local list = events[entry[1]]
        list[#list + 1] = entry[2]
    end
    committed = true
    order[#order + 1] = mod
    report(id, "loaded")
end

local function toggle(addon)
    local ok, message
    if addon.disabled then
        ok = fs.remove(addon.marker)
    else
        ok, message = fs.write(addon.marker, "disabled\n")
    end
    if not ok then return nil, message or "Could not update add-on" end
    addon.disabled = not addon.disabled
    return true, "Restart to apply"
end

local function loadAddons()
    fs.createDirectory("mods")
    local files = fs.getDirectoryItems("mods")
    local pending, byId = {}, {}
    local safe = fs.getInfo(folder .. "/safe-mode", "file") or (love.keyboard and love.keyboard.isDown("lshift", "rshift"))
    table.sort(files)
    for _, name in ipairs(files) do
        if name:match("^[a-zA-Z0-9_-]+%.lua$") and fs.getInfo("mods/" .. name, "file") then
            local marker = folder .. "/" .. name .. ".disabled"
            local addon = { name = name, marker = marker, disabled = not not fs.getInfo(marker, "file") }
            addons[#addons + 1] = addon
            local ok, message = pcall(function()
                if safe or addon.disabled then return end
                local source = assert(fs.read("mods/" .. name))
                assert(source:byte(1) ~= 27, "Expected Lua source")
                local chunk = assert(loadstring(source, "@mods/" .. name))
                local descriptor = chunk()
                assert(type(descriptor) == "table" and type(descriptor.id) == "string", "Expected descriptor with id")
                assert(not byId[descriptor.id] and not mods[descriptor.id], "Duplicate mod ID")
                assert(type(descriptor.requires or {}) == "table", "Invalid dependencies")
                addon.descriptor = descriptor
                byId[descriptor.id] = addon
                pending[#pending + 1] = addon
            end)
            if not ok then failure(name, message) end
        end
    end
    local function resolve(addon)
        if addon.done then return end
        if addon.loading then error("Dependency cycle at " .. addon.name) end
        addon.loading = true
        local descriptor = addon.descriptor
        local ok, message = pcall(function()
            for _, id in ipairs(descriptor.requires or {}) do
                if byId[id] then resolve(byId[id]) end
                assert(mods[id], "Missing dependency " .. tostring(id))
            end
            register(descriptor)
            addon.version = mods[descriptor.id].version
            addon.loaded = true
        end)
        addon.done = true
        if not ok then failure(addon.name, message) end
    end
    for _, addon in ipairs(pending) do resolve(addon) end
    if safe then report("loader", "Safe mode enabled") end
end

fs.createDirectory(folder)
_G.SlotboundModAPI = api
return { register = register, loadAddons = loadAddons, emit = emit, mods = order,
    addons = addons, toggle = toggle, issues = issues }
