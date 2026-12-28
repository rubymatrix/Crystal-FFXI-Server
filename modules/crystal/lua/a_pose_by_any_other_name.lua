-----------------------------------
-- A Pose by Any Other Name: send the main job to Angelica's request (Windurst Waters event 92) for clients up to
-- 20100904_2.
-----------------------------------
-- Event 92 branches on p0 as the player's main job (1 WAR ... 20 SCH) to pick which body piece Angelica wants, then
-- says "Go equip yourself with <item>", the item being one of p1-p6. The core sends p0 = 0, which matches no branch,
-- so she never said which body to wear. The quest still set the requested body on the server, so the player had to
-- guess it before the hour ran out.
--
-- For those clients the override sends the main job as p0. The 2010 event has no case for GEO (21) or RUN (22), so
-- they're sent as a job that asks for the same body: GEO as WHM (Tunic), RUN as WAR (Bronze Harness). The other
-- params and everything the core trigger sets are kept. Later clients keep the core behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_a_pose_by_any_other_name')
-----------------------------------

local legacyClient = '20100904_2'

-- Jobs the 2010 event has no case for, sent as a job that asks for the same body.
local legacyJob =
{
    [xi.job.GEO] = xi.job.WHM,
    [xi.job.RUN] = xi.job.WAR,
}

m:addOverride('xi.server.onServerStart', function()
    super()

    xi.module.modifyInteractionEntry('scripts/quests/windurst/A_Pose_by_Any_Other_Name', function(quest)
        local angelica    = quest.sections[2][xi.zone.WINDURST_WATERS]['Angelica']
        local coreTrigger = angelica.onTrigger

        angelica.onTrigger = function(player, npc)
            local action = coreTrigger(player, npc)

            if
                player:isClientVersionAfter(legacyClient) or
                action == nil or
                action.id ~= 92
            then
                return action
            end

            local job = player:getMainJob()
            action.options[1] = legacyJob[job] or job

            return action
        end
    end)
end)

return m
