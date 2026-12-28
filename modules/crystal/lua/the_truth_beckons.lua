-----------------------------------
-- The Truth Beckons: Joachim's params (Port Jeuno events 326 and 327) for a client up to 20100904_2.
-----------------------------------
-- Event 326, the short menu before the player has been to Abyssea. "About the cavernous maws" names a group of maws
-- for each of p4 and p5 that is 1 (La Theine, Konschtat, Tahrongi / Jugner, Valkurm, Buburimu), then says "These
-- [zero/three/six/nine] areas", picked by p7 (0-3). The core sends no params, so 2010 players heard "These zero
-- areas" and no names. Today's event reads p6 for a third group too; the 2010 event has only these two.
--
-- Event 327, the cutscene after the first visit. p0 is the player's race (1-8, as xi.race) and picks the player's
-- reaction at the start; p2 is how many Traverser Stones they can hold. The core sends p0 = 0, so the reaction never
-- played. Today's event also reads p0 > 0 as "a stone lasts 60 minutes" instead of 30, which is likely why the core
-- sends 0. The 2010 line always says thirty minutes, so the race changes nothing else there.
--
-- For those clients, 326 names both groups and says "six" (all thawed, as the core's full menu 328 treats them), and
-- 327 gets the race. Later clients keep the core behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_the_truth_beckons')
-----------------------------------

local legacyClient = '20100904_2'

m:addOverride('xi.server.onServerStart', function()
    super()

    xi.module.modifyInteractionEntry('scripts/quests/abyssea/The_Truth_Beckons', function(quest)
        local joachim     = quest.sections[1][xi.zone.PORT_JEUNO]['Joachim']
        local coreTrigger = joachim.onTrigger

        joachim.onTrigger = function(player, npc)
            if player:isClientVersionAfter(legacyClient) then
                return coreTrigger(player, npc)
            end

            if quest:getVar(player, 'Prog') == 1 then
                return quest:progressEvent(327, player:getRace(), 0, xi.abyssea.getTraverserCap(player))
            end

            -- p4, p5: both groups of maws are named. p7 = 2: "six" areas.
            return quest:progressEvent(326, 0, 0, 0, 0, 1, 1, 0, 2)
        end
    end)
end)

return m
