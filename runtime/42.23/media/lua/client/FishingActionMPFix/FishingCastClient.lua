-- Only the local bobber performs Vanilla movement. Keep all sampling state on that bobber.
if not isClient() then return end
require "Fishing/Bobber"
require "Fishing/FishingManager"

local Bobber = Fishing.Bobber
local MODULE = "FishingActionMPFix"
local SETTLED = 0.0001
local READY = "castReady"

-- Vanilla keeps its manager across a rod-to-rod swap. End the old cast
-- through the normal state transition, including the native stop packet.
local function handChanged(manager)
    local rod = manager.fishingRod
    if not rod or (rod.rodItem and rod.rodItem == manager.player:getPrimaryHandItem()) then return false end
    manager:changeState("None")
    return true
end

Events.OnEquipPrimary.Add(function(player)
    if not player or not player:isLocalPlayer() then return end
    local manager = Fishing.ManagerInstances and Fishing.ManagerInstances[player:getUsername()]
    if manager and manager.player == player then handChanged(manager) end
end)

-- Cover changes made without OnEquipPrimary, including before landing.
local originalManagerUpdate = Fishing.FishingManager.update
function Fishing.FishingManager:update(...)
    if handChanged(self) then return end
    return originalManagerUpdate(self, ...)
end

local function send(bobber, state, taut, x, y)
    state.serial = state.serial + 1
    local report = { c = state.cast, n = state.serial, t = taut }
    if x then
        report.x, report.y = x, y
        state.sentX, state.sentY = x, y
    end
    state.taut = taut
    sendClientCommand(bobber.player, MODULE, "float", report)
    if getDebug and getDebug() then
        print("[FishingActionMPFix] cast send " .. state.cast .. "/" .. state.serial
            .. " taut=" .. tostring(taut) .. " x=" .. tostring(x) .. " y=" .. tostring(y))
    end
end

local function moved(state, x, y)
    return math.floor(x) ~= math.floor(state.sentX) or math.floor(y) ~= math.floor(state.sentY)
        or math.abs(x - state.sentX) + math.abs(y - state.sentY) > SETTLED
end

local function sample(bobber, state, initial, tension)
    local rod = bobber.fishingRod
    if not rod or not rod.lineLen or rod.bobber ~= bobber then return end
    local x, y = bobber:getX(), bobber:getY()
    local reeling = rod.currentLineStatus == "REEL"
    local stopped = state.reeling and not reeling
    local hooked = bobber.fish ~= nil
    -- Both a local miss and a server expiry clear this same reference. A later
    -- confirmation of a local miss must not count as another escape.
    local escaped = state.hooked and not hooked
    state.reeling, state.hooked = reeling, hooked
    if not state.cast then return end

    tension = tension or rod:getTension()
    local taut = tension >= 0.1
    if initial then
        send(bobber, state, taut, state.landX, state.landY)
    end
    local changed = moved(state, x, y)
    if reeling or hooked then state.settling = false end
    if escaped or stopped or (initial and changed) then
        -- Positive tension can still move a released float on subsequent ticks.
        state.settling = not hooked and not reeling and tension > SETTLED
        send(bobber, state, taut, x, y)
    elseif not hooked then
        local settled = state.settling and tension <= SETTLED
        if settled then state.settling = false end
        if changed and (settled or taut ~= state.taut) then
            send(bobber, state, taut, x, y)
        elseif taut ~= state.taut then
            send(bobber, state, taut)
        end
    end
end

local originalNew = Bobber.new
function Bobber:new(player, rod, x, y, ...)
    local bobber = originalNew(self, player, rod, x, y, ...)
    if bobber and player:isLocalPlayer() and bobber.id ~= nil then
        bobber.fampSample = { landX = x, landY = y, serial = 0 }
    end
    return bobber
end

local originalUpdate = Bobber.update
function Bobber:update(...)
    -- Vanilla tests eligibility before applying this tick's pull. At long
    -- distances the pull alone can bring the value back below the threshold.
    local state, rod = self.fampSample, self.fishingRod
    local tension = state and state.cast and rod.lineLen and rod:getTension()
    local result = originalUpdate(self, ...)
    if state then sample(self, state, false, tension) end
    return result
end

local function ready(module, command, args)
    if module ~= MODULE or (command ~= READY and command ~= "castEnded")
            or type(args) ~= "table" or type(args.c) ~= "number" then return end
    for i = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(i)
        if player and player:getOnlineID() == args.p then
            local manager = Fishing.ManagerInstances and Fishing.ManagerInstances[player:getUsername()]
            local rod = manager and manager.fishingRod
            local bobber = rod and rod.bobber
            local state = bobber and bobber.fampSample
            if command == "castEnded" then
                if state and state.cast == args.c then manager:changeState("None") end
                return
            end
            -- A delayed ready from a previous use of the signed byte ID must
            -- neither displace a newer binding nor block its arrival.
            if state and (not state.cast or args.c > state.cast) and bobber.id == args.a
                    and rod.rodItem and rod.rodItem:getID() == args.r then
                state.cast, state.serial = args.c, 0
                sample(bobber, state, true)
            end
            return
        end
    end
end
Events.OnServerCommand.Add(ready)
