-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- Story steps the inventory says a 2010 client cannot get past, played for real.
-- Every case here is a bug in the tracker. It fails until the bug is fixed.
-- Run with: xi_test --file client_events/story
-----------------------------------
local client2010 = require('scripts/tests/client_events/client')

local kRoyalPalaceDoor = 'Imperial_Whitegate'

local function spawn(log, id, nation)
    local player = xi.test.world:spawnPlayer({ level = 75 })
    if nation then
        player:setNation(nation)
        player:setRank(5)
    end

    local client = client2010.new(player)
    player:addMission(log, id)
    return player, client
end

local function setVar(player, log, id, name, value)
    player:setCharVar(string.format('Mission[%d][%d]%s', log, id, name), value)
end

local function mustPass(run)
    assert(run.ok, string.format('events %s: %s', table.concat(run.events, ', '), tostring(run.why)))
end

-- Enters a zone whose cutscene moves the mission on, and checks that it did.
local function zoneIn(name, log, id, zone, status, usesVar)
    it(name, function()
        local player, client = spawn(log, id)
        local before
        if usesVar then
            setVar(player, log, id, 'Status', status)
        else
            player:setMissionStatus(log, status)
        end

        before = player:getCurrentMission(log)
        mustPass(client:enter(zone))
        local now = usesVar and player:getCharVar(string.format('Mission[%d][%d]Status', log, id)) or player:getMissionStatus(log)
        assert(player:getCurrentMission(log) ~= before or now ~= status, 'no cutscene played, and the mission did not move on')
    end)
end

-- Talks to something whose event moves the mission on, and checks that it did.
local function trigger(name, log, id, zone, npc, status, usesVar, nation)
    it(name, function()
        local player, client = spawn(log, id, nation)
        if usesVar then
            setVar(player, log, id, 'Status', status)
        else
            player:setMissionStatus(log, status)
        end

        client:enter(zone)
        mustPass(client:talk(npc))
        local now = usesVar and player:getCharVar(string.format('Mission[%d][%d]Status', log, id)) or player:getMissionStatus(log)
        assert(player:getCurrentMission(log) ~= id or now ~= status, 'the mission did not move on')
    end)
end

describe('Story steps in the 2010 client', function()
    local log = xi.mission.log_id
    local id  = xi.mission.id

    trigger('San d\'Oria 5-2 The Shadow Lord', log.SANDORIA, id.sandoria.THE_SHADOW_LORD, xi.zone.THRONE_ROOM, '_4l1', 2, false, xi.nation.SANDORIA)
    trigger('Bastok 5-2 Xarcabard, Land of Truths', log.BASTOK, id.bastok.XARCABARD_LAND_OF_TRUTHS, xi.zone.THRONE_ROOM, '_4l1', 2, false, xi.nation.BASTOK)
    trigger('Windurst 5-2 The Shadow Awaits', log.WINDURST, id.windurst.THE_SHADOW_AWAITS, xi.zone.THRONE_ROOM, '_4l1', 2, false, xi.nation.WINDURST)
    zoneIn('Zilart 4 The Temple of Uggalepih', log.ZILART, id.zilart.THE_TEMPLE_OF_UGGALEPIH, xi.zone.SACRIFICIAL_CHAMBER, 1, false)
    zoneIn('Zilart 8 Return to Delkfutt\'s Tower', log.ZILART, id.zilart.RETURN_TO_DELKFUTTS_TOWER, xi.zone.STELLAR_FULCRUM, 2, false)
    trigger('Promathia 1-1 The Rites of Life', log.COP, id.cop.THE_RITES_OF_LIFE, xi.zone.UPPER_JEUNO, 'Monberaux', 2, true)
    trigger('Promathia 6-4 One to be Feared', log.COP, id.cop.ONE_TO_BE_FEARED, xi.zone.SEALIONS_DEN, '_0w0', 2, true)
    trigger('Promathia 7-5 The Warrior\'s Path', log.COP, id.cop.THE_WARRIORS_PATH, xi.zone.SEALIONS_DEN, '_0w0', 0, true)
    zoneIn('Promathia 8-4 Dawn', log.COP, id.cop.DAWN, xi.zone.EMPYREAL_PARADOX, 2, true)
    zoneIn('Aht Urhgan 40 Unraveling Reason', log.TOAU, id.toau.UNRAVELING_REASON, xi.zone.WAJAOM_WOODLANDS, 2, false)

    it('Aht Urhgan 15 The Black Coffin', function()
        local player, client = spawn(log.TOAU, id.toau.THE_BLACK_COFFIN)
        player:addKeyItem(xi.keyItem.EPHRAMADIAN_GOLD_COIN)
        client:enter(xi.zone.ARRAPAGO_REEF)
        mustPass(client:after(function()
            player:startEvent(8)
            player:startEvent(34, { [7] = 1, isHidden = true })
            player:startEvent(35, { isHidden = true })
        end))
    end)

    it('Aht Urhgan 26 Seal of the Serpent, with a weapon on', function()
        local player, client = spawn(log.TOAU, id.toau.SEAL_OF_THE_SERPENT)
        player:addItem(xi.item.BRONZE_SWORD)
        player:equipItem(xi.item.BRONZE_SWORD, nil, xi.slot.MAIN)
        mustPass(client:enter(xi.zone.AHT_URHGAN_WHITEGATE))
        mustPass(client:talk(kRoyalPalaceDoor))
    end)

    it('Aht Urhgan 46 Imperial Coronation, dressed for it but with a weapon on', function()
        local player, client = spawn(log.TOAU, id.toau.IMPERIAL_CORONATION)
        mustPass(client:enter(xi.zone.AHT_URHGAN_WHITEGATE))
        mustPass(client:after(function()
            -- The same call as the mission's, for a player who passes the dress check
            player:startEvent(3081, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0)
        end))
    end)
end)
