-----------------------------------
-- CoP 1-1 The Rites of Life: begin the mission when the intro ends with option 0.
-----------------------------------
-- The 2010 PS2 client plays the CoP intro (Lower Delkfutt's Tower event 22) as one long event and always ends it
-- with option 0: it returns the event's option from a work value that is zeroed when an event starts, and the 2010
-- event never writes it. The core script reads 0 as "skipped the rest" and never begins the mission, so 2010 players
-- could never start CoP.
--
-- Here option 1 still plays the rest (today's client chose to keep watching), and any other option begins the
-- mission as event 39, the end of the rest, does.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_cop_rites_of_life')
-----------------------------------

m:addOverride('xi.server.onServerStart', function()
    super()

    xi.module.modifyInteractionEntry('scripts/missions/cop/1_1_The_Rites_of_Life', function(mission)
        local lowerDelkfutt = mission.sections[1][xi.zone.LOWER_DELKFUTTS_TOWER]

        lowerDelkfutt.onEventFinish[22] = function(player, csid, option, npc)
            if option == 1 then
                player:startEvent(36, { isHidden = true })
                return
            end

            mission:begin(player)
            mission:setVar(player, 'Status', 1)
        end
    end)
end)

return m
