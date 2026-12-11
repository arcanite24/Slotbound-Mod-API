return {
    id = "wave-clock",
    name = "Wave clock",
    version = "1.0",
    api = 1,
    requires = { "comfort" },
    settings = {
        duration = { label = "Show result for (seconds)", min = 1, max = 15, default = 4 },
    },
    setup = function(mod)
        local best, result, remaining = nil, "", 0
        mod.on("waveEnded", function(wave, seconds)
            best = math.min(best or seconds, seconds)
            result = ("Wave %d   %.1fs    •    Fastest %.1fs"):format(wave, seconds, best)
            remaining = mod.get("duration")
            mod.publish("time", wave, seconds)
        end)
        mod.on("update", function(dt) remaining = remaining - dt end)
        mod.on("draw", function()
            if remaining <= 0 or not mod.state().active then return end
            local graphics = love.graphics
            graphics.origin()
            graphics.setColor(1, .85, .45)
            graphics.printf(result, 0, graphics.getHeight() - 42, graphics.getWidth(), "center")
        end)
        mod.action("clear", "Clear fastest time", function()
            best, remaining = nil, 0
            return true, "Clock cleared"
        end)
    end,
}
