-----------------------------------
-- Limit Break 8-10 at the Nomad Moogle (Ru'Lude Gardens): merit-points talk only, for clients up to 20100904_2.
-----------------------------------
-- The 2010 client has Limit Break 6 and 7 only. Its event 10045 has branches for p2 = 0 (merit points), 1 (LB6) and
-- 2 (LB7); any other p2 falls through to "Ask about merit points?". It returns options -1 and 4-8, and 0 when the
-- player just talks. The events LB8-LB10 play next (10137, 10161, 10191-10195, 10139, 10240) aren't in its zone data
-- at all, so those quests can't be played on it whatever the params.
--
-- The core's LB8-LB10 handlers check today's options, and some act on 0: LB09_2 completes the quest on option 0, so a
-- 2010 player who got that far on another client finished it just by talking to the moogle, without trading the
-- Seasoning Stone.
--
-- For those clients, in Ru'Lude Gardens, the LB8-LB10 quests' Nomad Moogle trigger plays 10045 as the "LB7 done"
-- merit-points talk (p2 = 2, p3 = 2), their trades take nothing, and their event update and finish handlers do
-- nothing. Later clients keep the core behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_limit_break_8_to_10_guard')
-----------------------------------

local legacyClient = '20100904_2'

local guardedQuests =
{
    'scripts/quests/jeuno/LB08_Beyond_the_Stars',
    'scripts/quests/jeuno/LB09_1_Dormant_Powers_Dislodged',
    'scripts/quests/jeuno/LB09_2_Prelude_to_Puissance',
    'scripts/quests/jeuno/LB10_Beyond_Infinity',
}

local function guardRuludeGardens(quest, ruludeGardens)
    local moogle = ruludeGardens['Nomad_Moogle']

    if type(moogle) == 'table' and moogle.onTrigger then
        local coreTrigger = moogle.onTrigger

        moogle.onTrigger = function(player, npc)
            if player:isClientVersionAfter(legacyClient) then
                return coreTrigger(player, npc)
            end

            -- p1 = 1 (has the Limit Breaker), p2 = 2 (LB7), p3 = 2 (done): "Been working hard...? Ask about merit points?"
            return quest:event(10045, player:getMainLvl(), 1, 2, 2)
        end
    end

    if type(moogle) == 'table' and moogle.onTrade then
        local coreTrade = moogle.onTrade

        moogle.onTrade = function(player, npc, trade)
            if player:isClientVersionAfter(legacyClient) then
                return coreTrade(player, npc, trade)
            end
        end
    end

    for _, handlers in ipairs({ ruludeGardens.onEventUpdate or {}, ruludeGardens.onEventFinish or {} }) do
        for csid, coreHandler in pairs(handlers) do
            handlers[csid] = function(player, ...)
                if player:isClientVersionAfter(legacyClient) then
                    return coreHandler(player, ...)
                end
            end
        end
    end
end

m:addOverride('xi.server.onServerStart', function()
    super()

    for _, filename in ipairs(guardedQuests) do
        xi.module.modifyInteractionEntry(filename, function(quest)
            for _, section in ipairs(quest.sections) do
                if section[xi.zone.RULUDE_GARDENS] then
                    guardRuludeGardens(quest, section[xi.zone.RULUDE_GARDENS])
                end
            end
        end)
    end
end)

return m
