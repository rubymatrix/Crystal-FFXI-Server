-----------------------------------
-- ZM1 The New Frontier: complete the mission when Norg event 1 ends on a client up to 20100904_2.
-----------------------------------
-- Today's event 1 opens with a short notice that asks whether to watch the cutscene now (option 1) or later
-- (option 0). "Later" postpones the storyline until the player examines the Tales' Beginning (event 293).
--
-- The 2010 event 1 is the full cutscene with no notice: it reads no params, requests no update and never writes
-- the option, so it always ends with option 0. The core script read that as "later", so 2010 players were always
-- postponed. The 2010 client has neither event 293 nor the Tales' Beginning (this module turns the NPC off), so they
-- could never finish ZM1.
--
-- For those clients, event 1 completes the mission however it ends, and zoning into Norg plays event 1 again for a
-- player who was already postponed. Later clients keep the core behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_rotz_the_new_frontier')
-----------------------------------

local legacyClient = '20100904_2'

m:addOverride('xi.server.onServerStart', function()
    super()

    xi.module.modifyInteractionEntry('scripts/missions/rotz/01_The_New_Frontier', function(mission)
        local norg            = mission.sections[1][xi.zone.NORG]
        local coreAfterZoneIn = norg.afterZoneIn
        local coreFinish1     = norg.onEventFinish[1]

        norg.afterZoneIn = function(player)
            if
                player:isClientVersionAfter(legacyClient) or
                player:getCharVar('[ROZ]TalesBeginning') == 0
            then
                return coreAfterZoneIn(player)
            end

            -- Postponed before this fix: the 2010 event reads no params, so these are the core's full-cutscene ones.
            return mission:progressEvent(1, 252, 0, 838927106, 1, 0, 4457218, 292556943, 0)
        end

        norg.onEventFinish[1] = function(player, csid, option, npc)
            if player:isClientVersionAfter(legacyClient) then
                return coreFinish1(player, csid, option, npc)
            end

            if player:getCharVar('[ROZ]TalesBeginning') > 0 then
                player:setCharVar('[ROZ]TalesBeginning', 0)
                player:enableEntities({})
            end

            mission:complete(player)
        end
    end)
end)

return m
