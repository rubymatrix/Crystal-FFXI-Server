-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- Aht Urhgan 42 and 44 start at a lamp in Alzadaal. Hidden, touching it does nothing. As the server has it, it
-- starts both missions.
-----------------------------------
local client2010 = require('scripts/tests/client_events/client')
-----------------------------------
local kLog = xi.mission.log_id.TOAU

local function touch(mission, item, hidden)
    local player = xi.test.world:spawnPlayer({ level = 75 })
    local client = client2010.new(player)
    player:addMission(kLog, xi.mission.id.toau[mission])
    player:addKeyItem(xi.keyItem[item])
    client:enter(xi.zone.ALZADAAL_UNDERSEA_RUINS)

    local lamp   = player.entities:get('blank_lamp')
    local before = lamp:getStatus()
    if hidden then
        lamp:setStatus(xi.status.DISAPPEAR)
    end

    local run = client:talk('blank_lamp')
    lamp:setStatus(before)
    return run, player:getMissionStatus(kLog)
end

describe('Alzadaal lamp', function()
    for mission, item in pairs({ PATH_OF_DARKNESS = 'NYZUL_ISLE_ROUTE', NASHMEIRAS_PLEA = 'MYTHRIL_MIRROR' }) do
        it('starts ' .. mission, function()
            local run, status = touch(mission, item, false)
            assert(run.ok, run.why)
            assert(status == 1, 'the mission did not start: events ' .. table.concat(run.events, ', '))
        end)

        it('does not start ' .. mission .. ' when hidden', function()
            local _, status = touch(mission, item, true)
            assert(status == 0, 'the mission started')
        end)
    end
end)
