-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- San d'Oria 8-2: the key pieces can be picked up again after the door has taken them, and then the mission cannot end.
-- Fails for as long as the server has that bug.
-----------------------------------
local client2010 = require('scripts/tests/client_events/client')
local steps      = require('scripts/tests/client_events/steps')

describe('San d\'Oria 8-2 in the 2010 client', function()
    local kArea    = xi.mission.log_id.SANDORIA
    local kMission = xi.mission.id.sandoria.LIGHTBRINGER

    -- Brings a player to the report in the castle. again: touches the three spots once more on the way out.
    local function report(again)
        local player = xi.test.world:spawnPlayer({ level = 75 })
        player:setNation(xi.nation.SANDORIA)
        player:setRank(8)
        player:addMission(kArea, kMission)
        player:setMissionStatus(kArea, 5)
        for _, piece in ipairs({ 'PIECE_OF_A_BROKEN_KEY1', 'PIECE_OF_A_BROKEN_KEY2', 'PIECE_OF_A_BROKEN_KEY3' }) do
            player:addKeyItem(xi.keyItem[piece])
        end

        player:setCharVar('Mission[0][' .. kMission .. ']Prog', 1)
        local client = client2010.new(player)
        client:enter(xi.zone.TEMPLE_OF_UGGALEPIH)
        local door = client:talk(steps.entitiesOf(xi.zone.TEMPLE_OF_UGGALEPIH, '_4fv')[1].id)
        assert(door.ok and door.events[1] == 65, 'the door did not open')
        assert(player:getMissionStatus(kArea) == 6, 'the door did not count')
        if again then
            for _, spot in ipairs({ 'qm_key1', 'qm_key2', 'qm_key3' }) do
                client:talk(steps.entitiesOf(xi.zone.TEMPLE_OF_UGGALEPIH, spot)[1].id)
            end
        end

        client:enter(xi.zone.CHATEAU_DORAGUILLE)
        client:talk(steps.entitiesOf(xi.zone.CHATEAU_DORAGUILLE, '_6h4')[1].id)
        assert(player:hasCompletedMission(kArea, kMission), 'the mission did not end, its status is ' .. player:getMissionStatus(kArea))
    end

    it('ends after the door', function()
        report(false)
    end)

    it('ends after the door when the spots are touched again', function()
        report(true)
    end)
end)
