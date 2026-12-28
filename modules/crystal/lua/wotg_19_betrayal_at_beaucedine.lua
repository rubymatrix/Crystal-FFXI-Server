-----------------------------------
-- WotG 19 Betrayal at Beaucedine: complete the mission when Beaucedine Glacier [S] event 16 ends, for clients up to
-- 20100904_2.
-----------------------------------
-- Today the last scene is two events. Event 16 (Regal Pawprints, after Count Halphas) copies p0 into a local and,
-- when it is 0, stops after the Portentous Woman's first lines. The core then moves the player to the pawprints so
-- that zone-in event 30 plays the rest, and completes the mission when 30 ends.
--
-- The 2010 event 16 has no such stop: it plays the whole scene, the Portentous Woman and Ragelise included, and ends
-- with Ceithir's "We must return to San d'Oria". The 2010 client has no event 30, so the server released it without
-- its finish handler, on every zone-in, and the mission never completed. Both clients also take p0 as the player's
-- race (1-8) for their reactions, which the core sends as 0 to get the stop.
--
-- For those clients, event 16 gets the race as p0 and completes the mission. A player already left waiting for event
-- 30 gets no zone-in event and plays event 16 again at the pawprints. Later clients keep the core behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_wotg_19_betrayal_at_beaucedine')
-----------------------------------

local legacyClient = '20100904_2'

m:addOverride('xi.server.onServerStart', function()
    super()

    xi.module.modifyInteractionEntry('scripts/missions/wotg/19_Betrayal_at_Beaucedine', function(mission)
        local beaucedine   = mission.sections[1][xi.zone.BEAUCEDINE_GLACIER_S]
        local pawprints    = beaucedine['Regal_Pawprints_2']
        local coreTrigger  = pawprints.onTrigger
        local coreZoneIn   = beaucedine.onZoneIn
        local coreFinish16 = beaucedine.onEventFinish[16]

        pawprints.onTrigger = function(player, npc)
            local missionStatus = mission:getVar(player, 'Status')

            if
                player:isClientVersionAfter(legacyClient) or
                (missionStatus ~= 2 and missionStatus ~= 3)
            then
                return coreTrigger(player, npc)
            end

            -- The core's params, with p0 = race instead of 0.
            return mission:progressEvent(16, player:getRace(), 300, 200, 100, 0, 0, 0, 0)
        end

        beaucedine.onZoneIn = function(player, prevZone)
            if
                player:isClientVersionAfter(legacyClient) or
                mission:getVar(player, 'Status') ~= 3
            then
                return coreZoneIn(player, prevZone)
            end

            -- No event 30 on these clients: the pawprints play event 16 again.
        end

        beaucedine.onEventFinish[16] = function(player, csid, option, npc)
            if player:isClientVersionAfter(legacyClient) then
                return coreFinish16(player, csid, option, npc)
            end

            mission:complete(player)
        end
    end)
end)

return m
