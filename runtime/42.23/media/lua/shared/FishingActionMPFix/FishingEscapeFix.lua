require "Fishing/Bobber"
require "Fishing/FishingRod"

FishingActionMPFix = FishingActionMPFix or {}
if FishingActionMPFix.fishingRodMissFishOriginal then return end

-- Vanilla disables the bite timer once reeling starts. Only that fish earned
-- the pause. Leave both timers and the rest of the cast to Vanilla.
local function clearAfterEscape(bobber)
    if not bobber or not bobber.catchFishStarted or bobber.fish ~= nil then return end
    local rod = bobber.fishingRod
    if rod and rod.bobber == bobber and not bobber:isOnGround() then
        bobber.catchFishStarted = false
    end
end

local Rod = Fishing.FishingRod
local missFish = Rod.missFish
FishingActionMPFix.fishingRodMissFishOriginal = missFish
function Rod:missFish(...)
    local bobber = self.bobber
    local fish = bobber and bobber.fish
    local result = missFish(self, ...)
    if fish and self.bobber == bobber then clearAfterEscape(bobber) end
    return result
end

-- Registered after Vanilla's Bobber handler. A server loss can arrive on the
-- client without a local missFish. A late start can reach an empty server float.
Events.OnFishingActionMPUpdate.Add(function(data)
    local player = data and data.player
    if not player then return end
    local bobber
    if isServer() then
        if not (data.UpdateBobberParameters and data.CatchFishStarted) then return end
        bobber = Fishing.Bobber.getBobber(player)
    elseif isClient() and data.UpdateFish and not data.fish then
        local manager = Fishing.ManagerInstances and Fishing.ManagerInstances[player:getUsername()]
        local rod = manager and manager.fishingRod
        bobber = rod and rod.bobber
    end
    if bobber and bobber.player == player then clearAfterEscape(bobber) end
end)
