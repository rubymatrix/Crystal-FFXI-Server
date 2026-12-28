-----------------------------------
-- The Holy Crest: Wyvern Egg trade at the ??? (qm1), for clients up to 20100904_2
-- Their ??? only has event 33. The core plays event 56 first and advances the quest when it ends, but the legacy
-- protocol never sends 56 to these clients, so the trade did nothing. Go straight to event 33 instead.
-- Examining it gives the warmer-air line, which may not be in modern FFXI.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_meriphataud_mountains_the_holy_crest')

local airWarmerMessage = 8276 -- The air here is warmer than the surrounding area...

m:addOverride('xi.zones.Meriphataud_Mountains.npcs.qm1.onTrigger', function(player, npc)
    if player:isClientVersionAfter('20100904_2') then
        return super(player, npc)
    end

    player:messageSpecial(airWarmerMessage)
end)

m:addOverride('xi.zones.Meriphataud_Mountains.npcs.qm1.onTrade', function(player, npc, trade)
    if player:isClientVersionAfter('20100904_2') then
        return super(player, npc, trade)
    end

    if
        npcUtil.tradeHas(trade, xi.item.WYVERN_EGG) and
        player:getCharVar('TheHolyCrest_Event') == 4
    then
        player:startEvent(33)
    end
end)

m:addOverride('xi.zones.Meriphataud_Mountains.npcs.qm1.onEventFinish', function(player, csid, option, npc)
    -- Only the legacy trade reaches event 33 with the quest still at 4
    if
        csid == 33 and
        player:getCharVar('TheHolyCrest_Event') == 4
    then
        player:setCharVar('TheHolyCrest_Event', 5)
        player:confirmTrade()

        return
    end

    super(player, csid, option, npc)
end)

return m
