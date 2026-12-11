local runtime, position = ...
local held, previousVisibility, lastX, lastY
local api, graphics = SlotboundModAPI, love.graphics
local pages, fonts = {}, {}
local open, page, selected, offset = false, 1, 1, 0
local pending, notice
local width, height, visible = 760, 556, 8
local gold, mint, cream, muted = {1,.77,.38}, {.47,1,.78}, {1,.95,.84}, {.76,.71,.81}

local function geometry()
    local screenW, screenH = graphics.getDimensions()
    local scale = math.min(screenW / 800, screenH / 596, math.max(1, screenH / 760))
    return (screenW - width * scale) / 2, (screenH - height * scale) / 2, scale, screenW, screenH
end

local function buildPages()
    pages = {}
    for _, mod in ipairs(runtime.mods) do
        local rows = {}
        for key, spec in pairs(mod.schema) do
            rows[#rows + 1] = { key = key, spec = spec, title = spec.label, order = spec.order }
        end
        for key, action in pairs(mod.actions) do
            rows[#rows + 1] = { key = key, title = action.label, order = 100000 + action.index }
        end
        table.sort(rows, function(left, right)
            if left.order == right.order then return left.key < right.key end
            return left.order < right.order
        end)
        if next(mod.schema) then rows[#rows + 1] = { title = "Restore page defaults", reset = true } end
        if #rows > 0 then pages[#pages + 1] = { name = mod.name, id = mod.id, rows = rows } end
    end
    local addons = { name = "Add-ons", rows = {} }
    for _, addon in ipairs(runtime.addons) do
        local version = addon.loaded and ("   ·   " .. addon.version) or ""
        addons.rows[#addons.rows + 1] = { title = addon.name .. version, addon = addon }
    end
    pages[#pages + 1] = addons
    if #runtime.issues > 0 then
        local issues = { name = "Errors", rows = {} }
        for _, issue in ipairs(runtime.issues) do issues.rows[#issues.rows + 1] = { title = issue, issue = true } end
        pages[#pages + 1] = issues
    end
end

local function selectRow(index)
    local total = #pages[page].rows
    selected = total > 0 and ((index - 1) % total + 1) or 1
    offset = math.max(0, math.min(selected - 1, math.max(offset, selected - visible)))
    pending, notice = nil, nil
end

local function switch(index)
    page = (index - 1) % #pages + 1
    selectRow(1)
end

local function toggle()
    open = not open
    if love.mouse then
        if open then
            previousVisibility = love.mouse.isVisible()
            held = love.mouse.isDown(1)
            lastX, lastY = position()
            love.mouse.setVisible(true)
        else
            love.mouse.setVisible(previousVisibility)
        end
    end
    if open then buildPages(); switch(page) end
end

local function activate(direction)
    local current = pages[page]
    local row = current.rows[selected]
    if not row or row.issue or (direction and not row.spec) then return end
    local ok, message
    if row.spec then
        local value = api.get(current.id, row.key) + (direction or 1)
        if not direction and value > row.spec.max then value = row.spec.min end
        ok, message = api.set(current.id, row.key, math.min(row.spec.max, math.max(row.spec.min, value)))
    elseif row.addon then
        ok, message = runtime.toggle(row.addon)
    elseif (row.reset or current.id == "cheats") and pending ~= row then
        pending, notice = row, "Press again to confirm   ·   Esc cancels"
        return
    elseif row.reset then
        ok, message = api.reset(current.id)
    else
        ok, message = api.invoke(current.id, row.key)
    end
    pending, notice = nil, message or (ok and "Saved" or "Could not save")
end

local function keypressed(key, _, repeated)
    if key == "f7" then
        if not repeated then toggle() end
        return true
    end
    if not open then return false end
    if key == "escape" then
        if pending then selectRow(selected) else toggle() end
    elseif key == "tab" then switch(page + (love.keyboard.isDown("lshift", "rshift") and -1 or 1))
    elseif key == "pageup" then switch(page - 1)
    elseif key == "pagedown" then switch(page + 1)
    elseif key == "up" then selectRow(selected - 1)
    elseif key == "down" then selectRow(selected + 1)
    elseif key == "left" then activate(-1)
    elseif key == "right" then activate(1)
    elseif not repeated and (key == "return" or key == "space" or key == "kpenter") then activate() end
    return true
end

local function mousepressed(screenX, screenY, button, touch)
    if not open then return false end
    if button ~= 1 then return true end
    if position and not touch then
        if held then return true end
        held = true
        screenX, screenY = position()
    end
    local left, top, scale = geometry()
    local x, y = (screenX - left) / scale, (screenY - top) / scale
    if x < 0 or x >= width or y < 0 or y >= height then return true end
    if y >= 16 and y < 56 and x >= 660 then toggle()
    elseif y >= 74 and y < 114 then
        if x < 64 then switch(page - 1)
        elseif x >= 696 then switch(page + 1)
        else
            local index = math.floor((x - 64) / 158) + 1 + math.floor((page - 1) / 4) * 4
            if pages[index] then switch(index) end
        end
    elseif y >= 128 and y < 128 + visible * 43 and x >= 20 and x < 740 then
        local index = offset + math.floor((y - 128) / 43) + 1
        local row = pages[page].rows[index]
        if row then
            if selected ~= index then selectRow(index) end
            if not row.spec then activate()
            elseif x < 508 or (x >= 555 and x < 686) then activate()
            elseif x >= 508 and x < 555 then activate(-1)
            elseif x >= 686 then activate(1) end
        end
    end
    return true
end

local function moved()
    if not open or not position then return open end
    local screenX, screenY = position()
    if screenX == lastX and screenY == lastY then return true end
    lastX, lastY = screenX, screenY
    local left, top, scale = geometry()
    local x, y = (screenX - left) / scale, (screenY - top) / scale
    local index = offset + math.floor((y - 128) / 43) + 1
    if x >= 20 and x < 740 and index > offset and index <= offset + visible
        and index ~= selected and pages[page].rows[index] then selectRow(index) end
    return true
end

local function poll()
    if not open or not position then return end
    moved()
    if love.mouse.isDown(1) then
        if not held then mousepressed(lastX, lastY, 1) end
    else
        held = false
    end
end

local function release(_, _, button)
    local consumed = held
    if button == 1 then held = false end
    return open or consumed
end

local function box(x, y, w, h, color)
    graphics.setColor(color)
    graphics.rectangle("fill", x, y, w, h, 6)
end

local function text(value, x, y, size, color, space, align)
    local density = math.ceil(select(3, geometry()))
    local pixels = size * density
    fonts[pixels] = fonts[pixels] or graphics.newFont(pixels)
    local font = fonts[pixels]
    graphics.setFont(font)
    graphics.setColor(color)
    local ok, length = pcall(font.getWidth, font, value)
    if not ok then value, length = "Invalid text", 100 end
    length = length / density
    local scale = math.min(1, space / math.max(1, length))
    if align == "center" then x = x + (space - length * scale) / 2 end
    graphics.print(value, x, y + size * (1 - scale) / 2, 0, scale / density, scale / density)
end

local function draw()
    if not open then return end
    if love.mouse and not love.mouse.isVisible() then love.mouse.setVisible(true) end
    local left, top, scale, screenW, screenH = geometry()
    graphics.push("all")
    graphics.origin()
    graphics.setShader()
    graphics.setScissor()
    graphics.setBlendMode("alpha")
    box(0, 0, screenW, screenH, {.03,.02,.06,.68})
    graphics.translate(left, top)
    graphics.scale(scale)
    box(0, 0, width, height, {.12,.085,.16})
    text("Slotbound Mods", 24, 18, 27, gold, 255)
    local state = api.state()
    local status = state.active and ("Coins %s     Hearts %s     Credits %s"):format(state.coins or 0, state.hearts or 0, state.credits or 0)
        or ("API " .. api.release .. "    ·    " .. #runtime.issues .. " errors")
    text(status, 283, 26, 15, muted, 363)
    box(660, 16, 80, 40, {.25,.18,.28})
    text("Close", 660, 25, 17, cream, 80, "center")
    text("‹", 14, 73, 30, gold, 50, "center")
    text("›", 696, 73, 30, gold, 50, "center")
    for index = 0, 3 do
        local number = math.floor((page - 1) / 4) * 4 + index + 1
        local x = 64 + index * 158
        if pages[number] then
            if page == number then box(x, 74, 156, 40, {.27,.20,.29}) end
            text(pages[number].name, x + 6, 82, 18, page == number and mint or muted, 144, "center")
        end
    end
    local current = pages[page]
    if #current.rows == 0 then text("Add trusted Lua files to slotbound_mods/mods and restart.", 32, 210, 19, muted, 695) end
    for index = offset + 1, math.min(#current.rows, offset + visible) do
        local row = current.rows[index]
        local y = 128 + (index - offset - 1) * 43
        if index == selected then
            box(20, y, 720, 40, {.24,.18,.29})
            box(20, y + 6, 4, 28, mint)
        end
        text(row.title, 38, y + 8, 18, row.reset and muted or cream, row.issue and 682 or 460)
        local value = "Apply"
        if row.spec then
            local number = api.get(current.id, row.key)
            value = row.spec.labels[number] or tostring(number) .. (current.id == "core-speed" and "×" or "")
            text("−", 508, y + 4, 24, gold, 47, "center")
            text("+", 686, y + 4, 24, gold, 47, "center")
        elseif row.addon then
            value = row.addon.disabled and "Disabled" or (row.addon.loaded and "Loaded" or "Inactive")
        elseif current.id == "cheats" then value = runtime.cheatStatus(row.key) or "Apply" end
        if not row.issue then text(pending == row and "Confirm" or value, 555, y + 9, 17, mint, 131, "center") end
    end
    local hint = "Tab   Change page      ↑ ↓   Select      ← →   Adjust      Enter   Apply"
    if current.id == "cheats" then hint = "Grants can autosave. Auto-heal and refill end with the run."
    elseif current.name == "Add-ons" then hint = "Select a file to enable or disable it on next launch."
    elseif current.name == "Errors" then hint = "See runtime.log for details." end
    text(notice or hint, 25, 482, 16, notice and gold or muted, 710)
    text("F7   Mods      •      PgUp / PgDn   Pages      •      Esc   Back", 25, 518, 15, muted, 545)
    text(("%d / %d     ·     %d rows"):format(page, #pages, #current.rows), 586, 518, 15, muted, 155)
    graphics.pop()
end

local buttons = { dpup = "up", dpdown = "down", dpleft = "left", dpright = "right", a = "return",
    b = "escape", leftshoulder = "pageup", rightshoulder = "pagedown" }
return { draw = draw, keypressed = keypressed, mousepressed = mousepressed,
    moved = moved, poll = poll, release = release,
    wheelmoved = function(_, delta)
        if open and delta ~= 0 then selectRow(selected + (delta > 0 and -1 or 1)) end
        return open
    end,
    gamepadpressed = function(pad, button)
        if button == "start" and pad:isGamepadDown("back") then return keypressed("f7") end
        if open then return keypressed(buttons[button]) end
        return false
    end,
    isOpen = function() return open end }
