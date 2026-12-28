-----------------------------------
-- You Call That a Knife: take the Sandfish when Kazham event 127 ends on a client up to 20100904_2.
-----------------------------------
-- Today's event 127 (Mhebi Juhbily, Sandfish trade) asks "Give her the Sandfish?" and returns 511 (Forthwith) or
-- 510 (Nope). The core takes the fish and moves the quest on only on 511.
--
-- The 2010 event 127 has no question: she admires the fish and the event ends without writing the option, so it
-- always ends with 0. The core never took the fish, and 2010 players could never start the quest.
--
-- For those clients, event 127 takes the Sandfish and moves the quest on however it ends. Later clients keep the core
-- behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_you_call_that_a_knife')
-----------------------------------

local legacyClient = '20100904_2'

m:addOverride('xi.server.onServerStart', function()
    super()

    xi.module.modifyInteractionEntry('scripts/quests/outlands/You_Call_That_a_Knife', function(quest)
        local kazham        = quest.sections[1][xi.zone.KAZHAM]
        local coreFinish127 = kazham.onEventFinish[127]

        kazham.onEventFinish[127] = function(player, csid, option, npc)
            if player:isClientVersionAfter(legacyClient) then
                return coreFinish127(player, csid, option, npc)
            end

            quest:setVar(player, 'Prog', 1)
            player:confirmTrade()
        end
    end)
end)

return m
