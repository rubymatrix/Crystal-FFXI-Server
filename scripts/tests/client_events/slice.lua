-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- The first slice of the event tester: six kinds of event played by the 2010 client's own scripts, and
-- broken cases that have to fail for the right reason.
-- Run with: xi_test --file client_events/slice
-----------------------------------
local client2010 = require('scripts/tests/client_events/client')

local kReleased = 0x052 -- the server gives the controls back, or answers a waiting event
local kEventEnd = 0x05B

local function mustPass(run)
    assert(run.ok, string.format('events %s: %s', table.concat(run.events, ', '), tostring(run.why)))
    return run
end

local function mustFail(run, reason)
    assert(not run.ok, 'this must not pass')
    assert(string.find(run.why, reason, 1, true), string.format('failed for another reason: %s', run.why))
end

local function mustPlay(run, ...)
    local wanted = { ... }
    assert(table.concat(run.events, ',') == table.concat(wanted, ','),
        string.format('expected events %s, the client played %s', table.concat(wanted, ','), table.concat(run.events, ',')))
    return mustPass(run)
end

local function spawn(params, filter)
    local player = xi.test.world:spawnPlayer(params)
    return player, client2010.new(player, filter)
end

describe('Events in the 2010 client', function()
    it('plays a plain conversation', function()
        local _, client = spawn({})
        mustPass(client:enter(xi.zone.METALWORKS))
        mustPlay(client:talk('Abbudin'), 558)
    end)

    it('plays every choice of a conversation', function()
        local function talk(answers)
            local _, client = spawn({})
            mustPass(client:enter(xi.zone.BASTOK_MINES))
            return client:talk('Arva', answers)
        end

        local function check(run)
            mustPlay(run, 3)
        end

        local runs, complete = client2010.everyWay(talk, check)

        assert(complete and #runs > 1, 'expected more than one way through')
    end)

    it('answers an event that waits for the server', function()
        local player, client = spawn({ level = 10 })
        local friend = xi.test.world:spawnPlayer({ level = 10 })
        player:addQuest(xi.questLog.SANDORIA, xi.quest.id.sandoria.INTRODUCTION_TO_TEAMWORK)
        player.actions:inviteToParty(friend)
        friend.actions:acceptPartyInvite()
        friend:gotoZone(xi.zone.WEST_RONFAURE)
        mustPass(client:enter(xi.zone.WEST_RONFAURE))
        friend.entities:moveTo('Vilatroire')
        mustPlay(client:talk('Vilatroire'), 129)
        player.assert:hasCompletedQuest(xi.questLog.SANDORIA, xi.quest.id.sandoria.INTRODUCTION_TO_TEAMWORK)
    end)

    it('completes a quest: The Trader in the Forest', function()
        local player, client = spawn({})
        local log, id = xi.questLog.SANDORIA, xi.quest.id.sandoria.THE_TRADER_IN_THE_FOREST
        mustPass(client:enter(xi.zone.NORTHERN_SAN_DORIA))

        -- Say no first, then yes
        mustPlay(client:talk('Abeaule', { 1 }), 524)
        player.assert.no:hasQuest(log, id)
        mustPlay(client:talk('Abeaule', { 0 }), 592)
        player.assert:hasQuest(log, id):hasItem(xi.item.SUPPLIES_ORDER)

        mustPass(client:enter(xi.zone.WEST_RONFAURE))
        mustPlay(client:trade('Phairet', { xi.item.SUPPLIES_ORDER }), 124)
        player.assert.no:hasItem(xi.item.SUPPLIES_ORDER)
        player.assert:hasItem(xi.item.CLUMP_OF_BATAGREENS)

        mustPass(client:enter(xi.zone.NORTHERN_SAN_DORIA))
        mustPlay(client:trade('Abeaule', { xi.item.CLUMP_OF_BATAGREENS }), 525)
        player.assert:hasCompletedQuest(log, id):hasItem(xi.item.ROBE)
    end)

    it('completes a nation mission: The Zeruhn Report', function()
        local player, client = spawn({})
        player:setNation(xi.nation.BASTOK)
        player:setRank(1)

        mustPass(client:enter(xi.zone.BASTOK_MARKETS))
        mustPlay(client:talk('Cleades'), 1000)
        player.assert:hasMission(xi.mission.log_id.BASTOK, xi.mission.id.bastok.THE_ZERUHN_REPORT)

        mustPass(client:enter(xi.zone.ZERUHN_MINES))
        mustPlay(client:talk('Makarim'), 121)
        player.assert:hasKI(xi.keyItem.ZERUHN_REPORT)

        mustPass(client:enter(xi.zone.METALWORKS))
        mustPlay(client:talk('Naji'), 710)
        player.assert:hasCompletedMission(xi.mission.log_id.BASTOK, xi.mission.id.bastok.THE_ZERUHN_REPORT)
    end)

    it('plays a cutscene on entering a zone', function()
        xi.test.world:setSetting('main.NEW_CHARACTER_CUTSCENE', 1)
        local player, client = spawn({})
        player:setNation(xi.nation.BASTOK)
        player:setCharVar('HQuest[newCharacterCS]notSeen', 1)
        mustPlay(client:enter(xi.zone.BASTOK_MINES), 1)
        player.assert:hasItem(xi.item.ADVENTURER_COUPON)
    end)

    it('plays a script that has no end of its own', function()
        -- It stops at the zeros the client's file is padded with
        local player, client = spawn({})
        mustPass(client:enter(xi.zone.AHT_URHGAN_WHITEGATE))
        mustPlay(client:after(function()
            player:startEvent(813)
        end), 813)
    end)
end)

describe('Broken events in the 2010 client', function()
    it('notices a reply that never comes', function()
        local broken = false
        local player, client = spawn({}, function(id, _, fromClient)
            return not broken or fromClient or (id ~= kReleased and id ~= 0x05C)
        end)

        mustPass(client:enter(xi.zone.BASTOK_MINES))
        broken = true
        mustFail(client:after(function()
            player:startEvent(22)
        end), 'no reply from the server')
    end)

    it('notices an event the 2010 client does not have', function()
        local player, client = spawn({})
        mustPass(client:enter(xi.zone.SOUTHERN_SAN_DORIA))
        mustFail(client:after(function()
            player:startEvent(3642)
        end), 'the 2010 client has no event 3642')
    end)

    it('notices an event whose script is empty', function()
        local player, client = spawn({})
        mustPass(client:enter(xi.zone.AHT_URHGAN_WHITEGATE))
        mustFail(client:after(function()
            player:startEvent(3114, 0, 1, 0, 0, 0, 0, 1, 0)
        end), 'stop without ending the event')
    end)

    it('notices a server that never hears the end', function()
        local _, client = spawn({}, function(id, _, fromClient)
            return not fromClient or id ~= kEventEnd
        end)

        mustPass(client:enter(xi.zone.METALWORKS))
        mustFail(client:talk('Abbudin'), 'the client is done but the server is not')
    end)

    it('notices controls that are never given back', function()
        -- A locked door: the server answers with a message and gives the controls back
        local kDoor  = '_6le'
        local broken = false
        local _, client = spawn({}, function(id)
            return not broken or id ~= kReleased
        end)

        mustPass(client:enter(xi.zone.METALWORKS))
        mustPass(client:talk(kDoor))
        broken = true
        mustFail(client:talk(kDoor), 'the controls stay locked')
    end)
end)
