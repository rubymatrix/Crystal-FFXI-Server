-----------------------------------
-- ASA 1 A Shantotto Ascension: complete the mission when Windurst Walls event 510 ends on a client up to 20100904_2.
-----------------------------------
-- Today the intro is two events: 510 (Yoran-Oran and Koru-Moru, then Shantotto's portal, up to "Some time later...")
-- and 514 (the Shantotto Empire in Inner Horutoto Ruins, back to Windurst Walls). The core plays 514 when 510 ends
-- and completes the mission when 514 ends.
--
-- The 2010 event 510 is the whole intro in one event, and the 2010 client has no event 514. The server releases an
-- event the client lacks without its finish handler, so the mission never completed and 510 played again on every
-- zone-in from Windurst Waters or Woods. The 2010 510 reads no params (its p0 is the client language, which it writes
-- itself), so the params need no change.
--
-- For those clients, event 510 completes the mission. Later clients keep the core behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_asa_a_shantotto_ascension')
-----------------------------------

local legacyClient = '20100904_2'

m:addOverride('xi.server.onServerStart', function()
    super()

    xi.module.modifyInteractionEntry('scripts/missions/asa/01_A_Shantotto_Ascension', function(mission)
        local windurstWalls = mission.sections[1][xi.zone.WINDURST_WALLS]
        local coreFinish510 = windurstWalls.onEventFinish[510]

        windurstWalls.onEventFinish[510] = function(player, csid, option, npc)
            if player:isClientVersionAfter(legacyClient) then
                return coreFinish510(player, csid, option, npc)
            end

            mission:complete(player)
        end
    end)
end)

return m
