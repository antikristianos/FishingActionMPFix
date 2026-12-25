if not isServer() then return end
require "Fishing/FishingRod"
require "Fishing/Fish"
require "Fishing/Bobber"
require "Fishing/FishingUtils"
require "Fishing/FishingZones"

local bridge = FishingActionMPFix and FishingActionMPFix.FishingCastSync
if not bridge then
    print("[FishingActionMPFix] Cast synchronization bridge unavailable.")
    return
end

local function finite(n)
    return type(n) == "number" and n == n and math.abs(n) < 1000000
end

-- The accepted tile fixes the first point. Reeling follows a segment towards
-- the player. A server-observed bite can pull the float sideways off that line.
local function allowed(player, rod, x, y, landing)
    if not finite(x) or not finite(y) then return false end
    if landing then
        if math.floor(x) ~= rod.mpAimX or math.floor(y) ~= rod.mpAimY then return false end
    else
        local px, py = player:getX(), player:getY()
        local dx, dy = x - px, y - py
        if dx * dx + dy * dy > 23 * 23 then return false end
        if not rod.fampFishPull then
            local ax = (rod.fampAnchorX or rod.mpAimX + 0.5) - px
            local ay = (rod.fampAnchorY or rod.mpAimY + 0.5) - py
            local lengthSq = ax * ax + ay * ay
            local along = math.max(0, math.min(1, (ax * dx + ay * dy) / math.max(0.001, lengthSq)))
            local sx, sy = dx - along * ax, dy - along * ay
            if sx * sx + sy * sy > 3 * 3 then return false end
        end
    end
    return Fishing.Utils.isWaterCoords(x, y) and not Fishing.isNoFishZone(x, y)
end

local function apply(player, rod, data)
    local n = data.n
    local position = data.x ~= nil or data.y ~= nil
    if n == 1 and not position then return end
    if n <= (rod.fampSequence or 0) and (not position or n <= (rod.fampPosition or 0)) then return end
    if position and n > (rod.fampPosition or 0) then
        if not allowed(player, rod, data.x, data.y, n == 1) then return end
        local bobber = rod.bobber
        if bobber then
            if bobber.player ~= player or bobber.fishingRod ~= rod then return end
            bobber.x, bobber.y = data.x, data.y
            bobber.sq = getCell():getGridSquare(data.x, data.y, 0)
            if rod.fampFishPull and not bobber.fish and n > 1 then
                rod.fampAnchorX, rod.fampAnchorY = data.x, data.y
                rod.fampFishPull = nil
            end
        else
            rod.spawnBobberX, rod.spawnBobberY = data.x, data.y
        end
        rod.fampPosition = n
    end
    -- A newer tension-only sample cannot invalidate a position still in flight.
    if n > (rod.fampSequence or 0) then
        rod.fampTaut = data.t
        rod.fampSequence = n
    end
    if getDebug and getDebug() then
        local bobber = rod.bobber
        print("[FishingActionMPFix] cast applied " .. data.c .. "/" .. n
            .. " taut=" .. tostring(rod.fampTaut) .. " x=" .. (bobber and bobber.x or rod.spawnBobberX)
            .. " y=" .. (bobber and bobber.y or rod.spawnBobberY))
    end
end

local function receive(module, command, player, data)
    if module ~= "FishingActionMPFix" or command ~= "float" or not player or type(data) ~= "table" then return end
    if type(data.c) ~= "number" or type(data.t) ~= "boolean" or not finite(data.n)
            or data.n < 1 or data.n ~= math.floor(data.n) then return end
    local rod = bridge.activeRod(player, data.c)
    if not rod then return end
    apply(player, rod, data)
end
Events.OnClientCommand.Add(receive)

-- Only change the predator eligibility bit passed to Vanilla when a fish is
-- created. Never replace getTension(), the damage rolls, timers or fish weights.
local originalFish = Fishing.Fish.new
function Fishing.Fish:new(player, lure, isReel, x, y, ...)
    local bobber = Fishing.Bobber.getBobber(player)
    local rod = bobber and bobber.fishingRod
    if rod and rod.bobber == bobber and rod.player == player and rod.fampCast then
        rod.fampFishPull = true
        if rod.fampTaut ~= nil then isReel = rod.fampTaut end
        if getDebug and getDebug() then
            print("[FishingActionMPFix] cast bite " .. rod.fampCast .. " isReel=" .. tostring(isReel)
                .. " x=" .. x .. " y=" .. y)
        end
    end
    return originalFish(self, player, lure, isReel, x, y, ...)
end
