-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- NPCs that share a name with others in their zone. The 2010 client only sees the one that has its number, so the
-- number has to go to the one that players talk to.
-----------------------------------
local client2010 = require('scripts/tests/client_events/client')
-----------------------------------
local kNpcPacket  = 0x00E
local kShopPacket = 0x03E
-- Harmodios's number in the 2010 client
local kHarmodios  = 31

local function visit(zone, name, prepare, inside)
    local player = xi.test.world:spawnPlayer({ level = 75 })
    local seen   = {}
    local client = client2010.new(player, function(id, bytes)
        seen[id] = true
        if id == kNpcPacket then
            local low, high = bytes:byte(9, 10)
            seen['npc ' .. low + high * 256] = true
        end
    end)

    if prepare then
        prepare(player)
    end

    if inside then
        client:enterMogHouse(zone)
    else
        client:enter(zone)
    end

    -- The one that stands in the Mog House, or the shopkeeper
    local npc
    for _, entity in ipairs(GetZone(zone):queryEntitiesByName(name)) do
        if
            (inside and entity:getZPos() == 1.5) or
            (not inside and entity:getStatus() == xi.status.NORMAL)
        then
            npc = npc or entity
        end
    end

    return client:talk(assert(npc, 'nobody there'):getID()), seen
end

describe('The right NPC for the 2010 client', function()
    for _, town in ipairs({ 'UPPER_JEUNO', 'LOWER_JEUNO', 'PORT_JEUNO', 'RULUDE_GARDENS', 'WINDURST_WOODS' }) do
        it('Mog House moogle in ' .. town, function()
            local run = visit(xi.zone[town], 'Moogle', function(player)
                player:addQuest(xi.questLog.OTHER_AREAS, xi.quest.id.otherAreas.GIVE_A_MOOGLE_A_BREAK)
            end, true)

            assert(run.ok, run.why)
            assert(run.events[1] == 30006, 'played ' .. table.concat(run.events, ', '))
        end)
    end

    it('Harmodios opens his shop', function()
        local run, seen = visit(xi.zone.BASTOK_MARKETS, 'Harmodios')
        assert(run.ok, run.why)
        assert(seen[kShopPacket], 'no shop')
        assert(seen['npc ' .. kHarmodios], 'the client never gets to see him')
    end)

    it('Harmodios in Comeback Queen', function()
        local run = visit(xi.zone.BASTOK_MARKETS, 'Harmodios', function(player)
            player:addQuest(xi.questLog.JEUNO, xi.quest.id.jeuno.COMEBACK_QUEEN)
        end)

        assert(run.ok, run.why)
        assert(run.events[1] == 490, 'played ' .. table.concat(run.events, ', '))
    end)
end)
