local original, identity = ...
local fs = require("love.filesystem")
local setIdentity = fs.setIdentity
fs.setIdentity = function(_, ...) return setIdentity(identity, ...) end
setIdentity(identity, true)
assert(fs.getIdentity() == identity, "Could not isolate modded saves")
original(select(3, ...))
local configure = love.conf
love.conf = function(config)
    configure(config)
    config.identity = identity
end
