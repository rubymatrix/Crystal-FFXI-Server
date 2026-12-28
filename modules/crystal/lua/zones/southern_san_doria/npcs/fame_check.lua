-----------------------------------
-- Namonutice: Fame checker, for clients up to 20100904_2
-- The era override sends today's thresholds, which the 2010 event 31 ranks too low. With RESTRICT_CONTENT = 1 and
-- ENABLE_ROV = 0 the server ranks fame on the pre-2014 thresholds, the same as the 2010 client, so pass the raw points.
-- Newer clients keep the era behaviour.
-----------------------------------
-- Source: https://wiki.ffo.jp/html/2683.html
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_southern_san_doria_fame_check')

m:addOverrideByEra('xi.zones.Southern_San_dOria.npcs.Namonutice.onTrigger', {
    [xi.expansion.ROV] = function(player, npc)
        if player:isClientVersionAfter('20100904_2') then
            return super(player, npc)
        end

        player:startEvent(31, player:getFame(xi.fameArea.SANDORIA))
    end,
})
