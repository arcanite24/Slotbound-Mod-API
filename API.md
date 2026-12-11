# Lua API v1

Copy [wave-clock.lua](examples/wave-clock.lua) to `~/Library/Application Support/slotbound_mods/mods` and restart. It times waves, publishes results and adds a settings page. Each file is trusted LuaJIT source with an ASCII filename made of letters, digits, underscores and hyphens plus `.lua`.

```lua
return {
    id = "quick-battles",
    api = 1,
    name = "Quick battles",
    version = "1.0",
    requires = { "core-speed" },
    settings = {
        speed = { label = "Preferred speed", min = 1, max = 20, default = 12 },
    },
    setup = function(mod)
        mod.action("apply", "Use preferred speed", function()
            return SlotboundModAPI.set("core-speed", "battle", mod.get("speed"))
        end)
        mod.on("ready", function() mod.log("Ready") end)
    end,
}
```

## Registration

Files return descriptors in sorted filename order. Keep top-level code declarative. `setup(mod)` runs after required IDs register. Duplicate IDs, missing dependencies, cycles and setup failures are reported. Registration precedes `ready`. IDs start with a lowercase letter and may contain lowercase letters, digits, `_` and `-`. Setting and action keys use the same rule except for hyphens. Only `id` and `api = 1` are required.

Settings are inclusive integers with `min`, `max` and `default`. `label`, numeric `order` and `labels` are optional. Use `labels = { [0] = "Off", [1] = "On" }` for switches. The panel generates controls, a reset action and named action buttons. Settings persist in `mod-settings/<id>.ini`.

| Context method | Behavior |
| --- | --- |
| `mod.get(key)` | Read a value. Unknown entries return nil. |
| `mod.set(key, value)` / `mod.configure(changes)` | Validate and save one or multiple settings together. Return `true` or `nil, message`. |
| `mod.action(key, title, callback)` | Register a panel button. Return `true, message` for success or `false, message` for failure from the callback. |
| `mod.on(event, callback)` | Subscribe and receive an unsubscribe function. A throwing listener is disabled. Draw callbacks get a graphics state push/pop. |
| `mod.publish(topic, ...)` / `mod.subscribe(ownerId, topic, callback)` | Send synchronous add-on events scoped by publisher ID. Subscribe returns an unsubscribe function. |
| `mod.log(message)` | Write to the runtime log with this mod's ID. |
| `mod.state()` | Read a new snapshot of the current game. |

## Events

| Event | Arguments and timing |
| --- | --- |
| `ready`, `shutdown` | After setup and on accepted quit respectively. |
| `beforeUpdate`, `update` | `dt` in seconds before and after the outer game update. Both stop during panel pause. |
| `draw` | After the game and core HUD, before the panel. |
| `keypressed`, `mousepressed` | Original LÖVE arguments outside the panel. Observational callbacks run before game input. |
| `settingChanged` | `modId, key, value` after persistence. All values in a batch are visible. |
| `phaseChanged` | `newPhase, oldPhase` including the first observation with nil old phase. |
| `waveStarted`, `waveEnded` | `waveId` at start and `waveId, seconds` at exit. Exit includes interruption and defeat. |
| `spinStarted`, `spinEnded` | Observed spin sequence number within the current session's run. |

Phase, wave and spin events compare state at outer update boundaries. Transitions entirely within one frame can be missed. Avoid treating them as a ledger of rewards.

## Global interface

`SlotboundModAPI.version` is the API integer. `release` is the loader version string. `list()` returns registered `{id, name, version}` records in setup order. `get(id, key)`, `set(id, key, value)`, `configure(id, changes)`, `reset(id)` and `invoke(id, action, ...)` address any loaded mod. Programmatic invocations run directly. The confirmation step belongs to the panel.

`state()` returns `phase`, `stage`, `wave` (raw game ID), `active`, `battling`, `spinning`, `coins`, `cost`, `credits`, `rerolls`, `hearts`, `essence`, `allies`, `enemies`, `seconds`, `waveSeconds` and `spins`. Resource fields may be nil outside a run. Mutating the snapshot has no effect on play.

| Built-in ID | Settings | Actions |
| --- | --- | --- |
| `core-speed` | `battle` (0 for native, 1–20), `slot` (1–10) | `brisk`, `fast`, `rush`, `turbo` |
| `comfort` | `pause`, `motion`, `fps` (0–1), `hud` (0–2), `corner` (1–4), `scale` (1–3) | — |
| `cheats` | — | `coins`, `essence`, `free`, `rerolls`, `hearts`, `heal`, `regen`, `supply` |
