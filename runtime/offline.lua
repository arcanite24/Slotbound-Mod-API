local original, name = ...
local service = original(select(3, ...))
local function unavailable() return false, "Local Slotbound mod session" end
if name == "src/leaderboard.lua" then
    for _, method in ipairs({ "enabled", "submit", "update", "askSeason",
        "askSeasonSoon", "seasonUpdate", "shutdown" }) do
        service[method] = unavailable
    end
else
    for _, method in ipairs({ "present", "start", "available", "poll", "busy",
        "webTicket", "credential", "cancelTicket", "_startHttp", "_drainHttp",
        "get", "post", "findLeaderboard", "downloadEntries", "downloadEntriesForUsers",
        "statsReady", "setAchievement", "storeStats", "shutdown" }) do
        if service[method] then service[method] = unavailable end
    end
    if service.reason then
        service.reason = function() return "Local Slotbound mod session" end
    end
    service.steamId = function() return "0" end
    service.personaName = function() return "Local Player" end
end
return service
