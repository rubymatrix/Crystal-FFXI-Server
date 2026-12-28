-----------------------------------
-- DNC AF2 The Road to Divadom: on a client up to 20100904_2, Laila's last scene is Upper Jeuno event 10139 alone.
-----------------------------------
-- Today the scene is split in three: event 10139 reads p1, and with p1 = 0 it stops after Valeriano leaves so that
-- events 10214 and 10215 (Laila's story of Troupe Valeriano) can follow. The core queues 10139, 10214, 10215 and then
-- the reward event 10170.
--
-- The 2010 event 10139 reads no params and plays the whole scene, Laila's story included. 10214 and 10215 are not in
-- the 2010 zone data, so the server released them unplayed, with a warning each, before 10170.
--
-- For those clients, Laila plays 10139 and then 10170. Later clients keep the core behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_dnc_af2_the_road_to_divadom')
-----------------------------------

local legacyClient = '20100904_2'

m:addOverride('xi.server.onServerStart', function()
    super()

    xi.module.modifyInteractionEntry('scripts/quests/jeuno/DNC_AF2_The_Road_to_Divadom', function(quest)
        local laila       = quest.sections[2][xi.zone.UPPER_JEUNO]['Laila']
        local coreTrigger = laila.onTrigger

        laila.onTrigger = function(player, npc)
            if
                player:isClientVersionAfter(legacyClient) or
                quest:getVar(player, 'Prog') ~= 3
            then
                return coreTrigger(player, npc)
            end

            player:startEvent(10139)
            return quest:progressEvent(10170)
        end
    end)
end)

return m
