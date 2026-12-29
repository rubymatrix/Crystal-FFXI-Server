-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- The doors into battles that get their own copy of a zone. The client waits at the door for the server's answer
-- (0x0BF), which has to name the door by the number the 2010 client knows. 4 lets everyone in, 1 to 3 refuse.
-----------------------------------
local client2010 = require('scripts/tests/client_events/client')
-----------------------------------
local kLog = xi.mission.log_id.TOAU

local function mission(id, status, item)
    return function(player)
        player:addMission(kLog, xi.mission.id.toau[id])
        player:setMissionStatus(kLog, status)
        player:addKeyItem(xi.keyItem[item])
    end
end

local kRuins, kIsle = xi.zone.ALZADAAL_UNDERSEA_RUINS, xi.zone.NYZUL_ISLE
local kDoors =
{
    { title = 'Shades of Vengeance', npc = '_273', zone = xi.zone.CAEDARVA_MIRE, inside = xi.zone.PERIQIA, event = 143, ready = mission('SHADES_OF_VENGEANCE', 0, 'PERIQIA_ASSAULT_AREA_ENTRY_PERMIT') },
    { title = 'Path of Darkness', npc = '_20m', zone = kRuins, inside = kIsle, event = 405, ready = mission('PATH_OF_DARKNESS', 1, 'NYZUL_ISLE_ROUTE') },
    { title = 'Nashmeira\'s Plea', npc = '_20m', zone = kRuins, inside = kIsle, event = 405, ready = mission('NASHMEIRAS_PLEA', 1, 'MYTHRIL_MIRROR') },
    {
        title  = 'Nyzul Isle Investigation',
        npc    = '_20m',
        zone   = kRuins,
        inside = kIsle,
        event  = 405,
        ready  = function(player)
            player:addKeyItem(xi.keyItem.NYZUL_ISLE_ASSAULT_ORDERS)
        end,
    },
    {
        title  = 'Assault: Excavation Duty',
        npc    = '_1p3',
        zone   = xi.zone.MOUNT_ZHAYOLM,
        inside = xi.zone.LEBROS_CAVERN,
        event  = 203,
        ready  = function(player)
            player:addAssault(xi.assault.mission.EXCAVATION_DUTY)
            player:addKeyItem(xi.keyItem.LEBROS_ASSAULT_ORDERS)
            player:addKeyItem(xi.keyItem.ASSAULT_ARMBAND)
        end,
    },
}

local function spawn(door, filter)
    local player = xi.test.world:spawnPlayer({ level = 75 })
    local client = client2010.new(player, filter)
    door.ready(player)
    return player, client
end

describe('2010 client instance doors', function()
    for _, door in ipairs(kDoors) do
        it(door.title .. ' lets the player in', function()
            local player, client = spawn(door)
            client:enter(door.zone)
            local run = client:talk(door.npc, { 2 })
            assert(run.ok, run.why)
            assert(player:getZoneID() == door.inside, 'not inside: zone ' .. player:getZoneID())
            assert(run.events[1] == door.event and run.events[2] ~= 116, 'events: ' .. table.concat(run.events, ' '))
        end)

        it(door.title .. ' refuses a party with an unready member', function()
            local player, client = spawn(door)
            local friend         = xi.test.world:spawnPlayer({ level = 75 })
            player.actions:inviteToParty(friend)
            friend.actions:acceptPartyInvite()
            friend:gotoZone(door.zone)
            client:enter(door.zone)
            friend.entities:moveTo(door.npc)

            local run = client:talk(door.npc, { 2 })
            assert(run.ok, run.why)
            assert(run.events[1] == door.event, 'the door did nothing')
            assert(player:getZoneID() == door.zone, 'the player went in')
            assert(friend:getZoneID() == door.zone, 'the friend went in')
        end)

        it(door.title .. ' hangs when the answer names another door', function()
            local player, client = spawn(door, function(id, bytes, sent)
                if not sent and id == 0x0BF then
                    return bytes:sub(1, 12) .. string.char((bytes:byte(13) + 1) % 256) .. bytes:sub(14)
                end
            end)

            client:enter(door.zone)
            local run = client:talk(door.npc, { 2 })
            assert(not run.ok, 'the door opened')
            assert(player:getZoneID() == door.zone, 'the player went in')
        end)
    end
end)
