-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- Plays every event of a mission or quest script with the 2010 client: each from a fresh player, set up with what
-- probe.lua found the script asks for, and once for every choice the player has.
--
-- ET_STEPS names a file that gets one line of JSON for every step.
-----------------------------------
local client2010 = require('scripts/tests/client_events/client')
local probe      = require('scripts/tests/client_events/probe')

local exports = {}

local function doNothing()
end

local kSteps    = os.getenv('ET_STEPS')
-- Ways through one event that are played live. The client-only sweep tries the rest.
local kMaxPaths = tonumber(os.getenv('ET_PATHS')) or 6
local kNone     = 65535
-- "<part of a script's path> <NPC or area> <event>" plays only that step, to look into it
local kOnly     = os.getenv('ET_ONLY')

local function toJson(value)
    if type(value) == 'table' then
        local list = {}
        if #value > 0 or next(value) == nil then
            for _, entry in ipairs(value) do
                table.insert(list, toJson(entry))
            end

            return '[' .. table.concat(list, ',') .. ']'
        end

        for key, entry in pairs(value) do
            table.insert(list, string.format('"%s":%s', key, toJson(entry)))
        end

        return '{' .. table.concat(list, ',') .. '}'
    elseif type(value) == 'string' then
        return '"' .. value:gsub('[%c"\\]', function(char)
            return string.format('\\u%04x', char:byte())
        end) .. '"'
    end

    return tostring(value)
end

local function words(text)
    local list = {}
    for word in text:gmatch('%S+') do
        table.insert(list, tonumber(word) or word)
    end

    return list
end

-- Things a step can need, and how to give them to a player. Each gets the player, the value and the rest of the name.
-- What is not here cannot be set up, and a step that needs it is skipped and says so.
local kGive =
{
    mission = function(player, value, area)
        if player:getCurrentMission(area) ~= value then
            if player:getCurrentMission(area) ~= kNone and area <= 2 then
                player:delMission(area, player:getCurrentMission(area))
            end

            if value ~= kNone then
                player:addMission(area, value)
            end
        end
    end,

    status = function(player, value, area, sub)
        if sub then
            player:setMissionStatus(area, value, sub)
        else
            player:setMissionStatus(area, value)
        end
    end,

    fame = function(player, value, area)
        -- Jeuno, Selbina and Rabao go by the fame in the nations
        local areas = (area == xi.fameArea.JEUNO or area == xi.fameArea.SELBINA_RABAO) and { 0, 1, 2 } or { area }
        for _, one in ipairs(areas) do
            player:setFame(one, value > 1 and 2500 or 0)
        end
    end,

    levelcap = function(player, value)
        player:setLevelCap(value)
    end,

    gil = function(player, value)
        player:setGil(value)
    end,

    merits = function(player, value)
        player:setMerits(value)
    end,

    skill = function(player, value, id)
        player:setSkillLevel(id, value)
    end,

    canequip  = function(player, value, id)
        if value and not player:canEquipItem(id, true) then
            for job = xi.job.WAR, xi.job.SCH do
                player:changeJob(job)
                if player:canEquipItem(id, true) then
                    break
                end
            end

            -- Another job starts at its own level
            player:setLevel(75)
        end
    end,

    effect    = function(player, value, id)
        if value then
            player:addStatusEffect(id, { power = 1, duration = 3600, origin = player })
        end
    end,

    hasjob    = function(player, value, id)
        if value then
            player:unlockJob(id)
        end
    end,

    var = function(player, value, ...)
        player:setCharVar(table.concat({ ... }, ' '), value)
    end,

    localvar = function(player, value, ...)
        player:setLocalVar(table.concat({ ... }, ' '), value)
    end,

    nation = function(player, value)
        player:setNation(value)
    end,

    rank = function(player, value)
        player:setRank(math.max(value, 1))
    end,

    points = function(player, value)
        player:setRankPoints(value)
    end,

    completed = function(player, value, area, id)
        if value and not player:hasCompletedMission(area, id) then
            -- The server only completes the mission a player is on
            player:addMission(area, id)
            player:completeMission(area, id)
        end
    end,

    quest = function(player, value, area, id)
        if value == 1 then
            player:addQuest(area, id)
        elseif value == 2 then
            player:completeQuest(area, id)
        end
    end,

    keyitem = function(player, value, id)
        if value then
            player:addKeyItem(id)
        elseif player:hasKeyItem(id) then
            player:delKeyItem(id)
        end
    end,

    item  = function(player, value, id)
        if value and not player:hasItem(id) then
            player:addItem(id)
        end
    end,

    spell = function(player, value, id)
        if value then
            player:addSpell(id)
        end
    end,

    title = function(player, value, id)
        if value then
            player:addTitle(id)
        end
    end,

    equip = function(player, value, slot)
        if value == 0 then
            player:unequipItem(slot)
        else
            if not player:hasItem(value) then
                player:addItem(value)
            end

            player:equipItem(value)
        end
    end,
}

-- Zones with an instance per group that the scripts ask about on the way out
local kInstances = { [xi.zone.THE_ASHU_TALIF] = true }

-- Read when the step is played, not given to the player
local kPlayed  = { x = true, y = true, z = true, npc = true, previous = true, trade = true, option = true, race = true, tradeqty = true, tradepoints = true, level = true, job = true, hour = true, space = true, zonevar = true, ['npc.getLocalVar'] = true }
-- Missions first, because a new mission starts its status over
local kOrder   = { 'levelcap', 'canequip', 'skill', 'nation', 'rank', 'points', 'fame', 'gil', 'merits', 'hasjob', 'effect', 'completed', 'mission', 'status', 'quest', 'var', 'localvar', 'keyitem', 'item', 'spell', 'title', 'equip' }

local function split(way)
    local groups, played = {}, {}
    for _, need in ipairs(way.needs) do
        local parts = words(need.key)
        local kind  = table.remove(parts, 1)
        if kGive[kind] then
            groups[kind] = groups[kind] or {}
            table.insert(groups[kind], { value = need.value, parts = parts, time = need.time })
        elseif kPlayed[kind] then
            if kind == 'tradeqty' then
                if need.value > 0 then
                    played.trade = played.trade or {}
                    table.insert(played.trade, { parts[1], need.value })
                end
            elseif kind == 'trade' then
                if need.value then
                    played.trade = way.trades[need.key]
                end
            elseif kind == 'zonevar' or kind == 'npc.getLocalVar' then
                played[kind] = played[kind] or {}
                table.insert(played[kind], { parts[1], tonumber(need.value) or need.value and 1 or 0 })
            elseif
                not need.usual or
                kind == 'npc' or
                kind == 'hour' or
                kind == 'previous' or
                kind == 'x' or
                kind == 'y' or
                kind == 'z'
            then
                played[kind] = need.value
            end
        elseif not need.usual and need.value then
            return nil, nil, 'cannot set up ' .. need.key
        end
    end

    return groups, played
end

local function give(player, groups)
    for _, kind in ipairs(kOrder) do
        for _, need in ipairs(groups[kind] or {}) do
            kGive[kind](player, need.time and _G[need.time.clock]() + need.time.offset or need.value, unpack(need.parts))
        end
    end
end

local function describeNeeds(way)
    local list = {}
    for _, need in ipairs(way.needs) do
        if not need.usual then
            table.insert(list, need.key .. '=' .. tostring(need.value))
        end
    end

    return table.concat(list, '; ')
end

local function snapshot(player, mission, way)
    local list = {}
    if mission.missionId then
        table.insert(list, player:getCurrentMission(mission.areaId))
        table.insert(list, player:getMissionStatus(mission.areaId))
    elseif mission.questId then
        table.insert(list, player:getQuestStatus(mission.areaId, mission.questId))
    end

    for _, need in ipairs(way.needs) do
        local parts = words(need.key)
        local kind  = table.remove(parts, 1)
        if kind == 'var' then
            table.insert(list, player:getCharVar(table.concat(parts, ' ')))
        elseif kind == 'status' and parts[2] then
            table.insert(list, player:getMissionStatus(parts[1], parts[2]))
        elseif kind == 'keyitem' then
            table.insert(list, tostring(player:hasKeyItem(parts[1])))
        end
    end

    return table.concat(list, ' ')
end

local function hasFinish(mission, zone, event)
    for _, section in ipairs(mission.sections) do
        local place = section[zone]
        if place and place.onEventFinish and place.onEventFinish[event] then
            return true
        end
    end

    return false
end

local function contains(list, value)
    for _, entry in ipairs(list) do
        if entry == value then
            return true
        end
    end

    return false
end

-- Gives the player one line of a trade
function exports.hand(player, item)
    if item[1] == 'gil' or item[1] == xi.item.GIL then
        item[1] = xi.item.GIL
        player:addGil(item[2])
    elseif item.points then
        player:addItem({ id = item[1], exdata = { unlockPoints = item.points } })
    elseif not player:addItem(item[1], item[2]) then
        -- Some items do not stack
        for _ = 1, item[2] do
            if not player:addItem(item[1], 1) then
                error('cannot hand over item ' .. item[1])
            end
        end
    end
end

-- A mob the player has just beaten. The fight itself is not played.
function exports.fallen(name, id)
    return setmetatable({}, { __index = function(_, method)
        return function()
            if method == 'getName' then
                return name
            elseif method == 'getID' then
                return id or 0
            end

            return method == 'isDead' or 0
        end
    end })
end

-- The quest whose event came up instead of the one that was expected
local function inTheWay(mission, zone, name, event, needs, done)
    local files = GetContainerFilenamesList()
    for i = 1, #files do
        local other = probe.container(files[i])
        if
            other.questId and
            not contains(done, other) and
            not (other.areaId == mission.areaId and other.questId == mission.questId) and
            not needs:find('quest ' .. other.areaId .. ' ' .. other.questId .. '=', 1, true)
        then
            for _, section in ipairs(other.sections) do
                if section[zone] and section[zone][name] then
                    local path = files[i]:gsub('[\\]', '/')
                    local file = io.open(path:match('%.lua$') and path or path .. '.lua', 'r')
                    local text = file and file:read('*a') or ''
                    if file then
                        file:close()
                    end

                    if text:find('[vV]ent%(' .. event .. '[,%)]') then
                        return other
                    end
                end
            end
        end
    end
end

-- Sends away the mobs of a script that an earlier step has called
local function clearMobs(mission, zone)
    if not mission.testMobs then
        mission.testMobs = {}
        for _, name in ipairs(probe.mobNames(mission)) do
            mission.testMobs[name] = true
        end
    end

    for name, id in pairs(zones[zone] and zones[zone].mob or {}) do
        for _, mob in ipairs(mission.testMobs[name] and (type(id) == 'table' and id or { id }) or {}) do
            if
                type(mob) == 'number' and
                GetMobByID(mob) and
                GetMobByID(mob):isSpawned()
            then
                DespawnMob(mob)
            end
        end
    end
end

-- Leaves no room in the player's bags
local function fill(player, space)
    while space == 0 and player:getFreeSlotsCount() > 0 do
        player:addItem(xi.item.BRONZE_SWORD)
    end
end

-- Brings a fresh player to the step and plays it
local function play(mission, how, way, groups, played, entities, answers, done)
    clearMobs(mission, how.zone)
    if played.hour then
        xi.test.world:setVanaTime(played.hour, 0)
    end

    local player = xi.test.world:spawnPlayer({ level = played.level or 75, race = played.race, job = played.job })
    for _, quest in ipairs(done or {}) do
        player:completeQuest(quest.areaId, quest.questId)
    end

    give(player, groups)
    local client = client2010.new(player)
    client.label = way.label
    local before, run, arrived
    if played.previous and played.previous ~= 0 then
        before  = snapshot(player, mission, way)
        arrived = client:enter(played.previous, nil, kInstances[played.previous] and answers or nil)
        give(player, groups)
    end

    local place
    if played.x or played.y or played.z then
        local base = entities[played.npc or 1] or { x = 0, y = 0, z = 0 }
        place      = { x = played.x or base.x, y = played.y or base.y, z = played.z or base.z }
    end

    if arrived and contains(arrived.events, way.id) then
        -- An instance sends the player straight on to the zone
        run = arrived
    elseif how.kind == 'enter' or how.kind == 'after' then
        before = snapshot(player, mission, way)
        run    = mission.testMogHouse and client:enterMogHouse(how.zone, answers) or client:enter(how.zone, place, answers)
        if #run.events == 0 and kInstances[played.previous] then
            -- The test player cannot stand in an instance of its own, so the zone is told where the player came from
            run = client:after(function()
                local event = InteractionGlobal.onZoneIn(player, played.previous, function()
                    return -1
                end)

                if type(event) == 'number' and event > 0 then
                    player:startEvent(event)
                end
            end, answers)
        end
    else
        if mission.testMogHouse then
            client:enterMogHouse(how.zone)
        else
            client:enter(how.zone)
        end

        give(player, groups)
        before = snapshot(player, mission, way)
        if how.kind == 'talk' or how.kind == 'trade' then
            local entity = entities[played.npc or 1]
            -- Some things only show in fair weather
            if
                GetNPCByID(entity.id) and
                GetNPCByID(entity.id):getStatus() ~= xi.status.NORMAL
            then
                player:setWeather(xi.weather.NONE)
            end

            -- What an earlier player left behind in the place or with this person
            for _, var in ipairs(played.zonevar or {}) do
                GetZone(how.zone):setLocalVar(var[1], var[2])
            end

            for _, var in ipairs(played['npc.getLocalVar'] or {}) do
                GetNPCByID(entity.id):setLocalVar(var[1], var[2])
            end

            if how.kind == 'trade' then
                -- Where the script wants nothing it knows, the player hands over something else
                local items = {}
                for _, item in ipairs(played.trade or { { xi.item.FLINT_STONE, 1 } }) do
                    item.points = played.tradepoints
                    exports.hand(player, item)
                    table.insert(items, item)
                end

                fill(player, played.space)
                run = client:trade(entity.id, items, answers, place)
            else
                fill(player, played.space)
                run = client:talk(entity.id, answers, place)
                -- An NPC with several things to say takes turns
                local seen = run.events
                for _ = 1, 3 do
                    if contains(run.events, way.id) or not run.ok then
                        break
                    end

                    give(player, groups)
                    run       = client:talk(entity.id, answers, place)
                    run.again = true
                    for _, event in ipairs(run.events) do
                        table.insert(seen, event)
                    end
                end

                run.seen = seen
            end
        elseif how.kind == 'area' then
            run = client:after(function()
                InteractionGlobal.onTriggerAreaEnter(player, { getTriggerAreaID = function()
                    return how.name
                end }, nil, doNothing)
            end, answers)
        elseif how.kind == 'kill' then
            run = client:after(function()
                InteractionGlobal.onMobDeath(exports.fallen(how.name), player, { isKiller = true, noKiller = false }, doNothing)
            end, answers)
        else
            run = client:after(function()
                InteractionGlobal.onEventFinish(player, how.name, played.option or 0, player, doNothing)
            end, answers)
        end
    end

    run.moved = snapshot(player, mission, way) ~= before
    return run
end

local function report(step)
    if kSteps then
        local file = assert(io.open(kSteps, 'a'))
        file:write(toJson(step), '\n')
        file:close()
    end
end

local function playStep(mission, path, how, way, entities)
    local step =
    {
        script = path, zone = how.zone, how = how.kind, name = tostring(how.name or ''), event = way.id,
        needs = describeNeeds(way), paths = {}, finish = hasFinish(mission, how.zone, way.id), moved = false,
    }
    way.label = string.format('%s %s %s', path, how.kind, tostring(how.name or ''))

    local groups, played, why = split(way)
    if
        not why and
        (how.kind == 'talk' or how.kind == 'trade') and
        #entities == 0
    then
        why = 'no NPC of this name in the zone'
    end

    if why then
        step.verdict, step.why = 'skipped', why
        report(step)
        return step
    end

    step.hidden = #entities > 0 and entities[played.npc or 1].hidden or false

    step.verdict = 'passed'
    local ok, trouble = pcall(function()
        -- Someone with several quests to offer starts with one of them. A player would have done that one before.
        local done, opening = {}, nil
        if mission.questId or not mission.missionId then
            for _ = 1, 8 do
                opening     = play(mission, how, way, groups, played, entities, {}, done)
                local other
                for _, event in ipairs(contains(opening.events, way.id) and {} or opening.seen or opening.events) do
                    other = other or inTheWay(mission, how.zone, how.name, event, step.needs, done)
                end

                if not other then
                    break
                end

                table.insert(done, other)
                opening = nil
            end
        end

        -- A script that rolls a die gets a few more goes
        for _ = 1, mission.testRandom and 15 or 0 do
            opening = opening or play(mission, how, way, groups, played, entities, {}, done)
            if contains(opening.events, way.id) or not opening.ok then
                break
            end

            opening = nil
        end

        step.done = {}
        for _, other in ipairs(done) do
            table.insert(step.done, other.areaId .. ' ' .. other.questId)
        end

        local runs, complete = client2010.everyWay(function(answers)
            if #answers == 0 and opening then
                return opening
            end

            return play(mission, how, way, groups, played, entities, answers, done)
        end, nil, kMaxPaths)

        step.complete = complete
        for _, run in ipairs(runs) do
            table.insert(step.paths, { ok = run.ok, why = run.why or '', events = run.events, answers = run.answers, moved = run.moved, again = run.again, choices = #run.asked })
            step.moved = step.moved or run.moved
            if not run.ok and step.verdict == 'passed' then
                step.verdict, step.why = 'failed', run.why
            end
        end

        local lost = tostring(runs[1].why):match('has no event ([%d, ]+)') or tostring(runs[1].why):match('for the NPC of event ([%d, ]+)')
        local lack = lost and (', ' .. lost .. ','):find(', ' .. way.id .. ',', 1, true)
        if not contains(runs[1].events, way.id) and not lack then
            step.verdict = 'other'
            step.why     = 'expected ' .. way.id .. ', played ' .. (runs[1].events[1] and table.concat(runs[1].events, ',') or 'nothing') .. (runs[1].why and ': ' .. runs[1].why or '')
        end
    end)

    if not ok then
        step.verdict, step.why = 'broken', tostring(trouble)
    end

    report(step)
    return step
end

local loaded = {}

-- The NPCs that also exist for the 2010 client. The file gives each of today's numbers its number there, or 0xFFFF.
local function numbersOf(zone)
    if not exports.numbers then
        exports.numbers  = {}
        local file = assert(io.open('res/compatibility/20100904_2/entity_map.bin', 'rb'))
        local data = file:read('*a')
        file:close()
        local function u16(at)
            local low, high = data:byte(at + 1, at + 2)
            return low + high * 256
        end

        local at = 12
        for _ = 1, u16(8) do
            local count        = u16(at + 2) + u16(at + 4) * 65536
            exports.numbers[u16(at)] = { at = at + 6, count = count, u16 = u16 }
            at                 = at + 6 + count * 2
        end
    end

    return exports.numbers[zone]
end

local function isKnown(zone, id)
    local list  = numbersOf(zone)
    local index = bit.band(id, 0xFFF)
    return not list or index >= list.count or list.u16(list.at + index * 2) ~= 0xFFFF
end

-- The real NPCs of a name. A zone is only there once a player has been in it.
local function entitiesOf(zone, name)
    if not loaded[zone] and not GetZone(zone) then
        xi.test.world:spawnPlayer({ zone = zone, level = 75 }):gotoZone(zone)
    end

    loaded[zone] = true
    if not name then
        return {}
    end

    local list  = {}
    local place = GetZone(zone)
    for _, entity in ipairs(place and place:queryEntitiesByName(name) or {}) do
        table.insert(list, { id = entity:getID(), x = entity:getXPos(), y = entity:getYPos(), z = entity:getZPos(), hidden = entity:getStatus() ~= xi.status.NORMAL or not isKnown(zone, entity:getID()) })
    end

    -- Some NPCs are there several times, and only one of them can be seen. A Mog House has its own moogle.
    table.sort(list, function(a, b)
        if name == 'Moogle' and (a.z == 1.5) ~= (b.z == 1.5) then
            return a.z == 1.5
        end

        if a.hidden ~= b.hidden then
            return b.hidden
        end

        return a.id < b.id
    end)

    return list
end

-- Answers that do not fit together, such as an item picked by a number the player never got
local function isPossible(way, entities)
    for _, need in ipairs(way.needs) do
        if need.value and (need.key == 'item 0' or need.key:find('^trade nil')) then
            return false
        end

        -- A copy of an NPC that nobody can see, next to one that can be
        if
            need.key == 'npc' and
            entities[need.value] and
            entities[need.value].hidden and
            not entities[1].hidden
        then
            return false
        end
    end

    return true
end

-- One test per script under scripts/<folder>/, which plays every step of it
function exports.folder(folder)
    local files = GetContainerFilenamesList()
    for i = 1, #files do
        local path = files[i]:gsub('[\\]', '/')
        if
            (not kOnly or path:find(kOnly:match('^%S+'), 1, true)) and
            path:sub(1, #folder + 9) == 'scripts/' .. folder .. '/'
        then
            it(path:sub(9), function()
                local container = probe.container(files[i])
                local source    = path:match('%.lua$') and path or path .. '.lua'
                local count, bad = 0, {}
                for _, section in ipairs(container.sections) do
                    for zone in pairs(section) do
                        if
                            type(zone) == 'number' and
                            not probe.isLater(zone) and
                            (not kOnly or path:find(kOnly:match('^%S+'), 1, true))
                        then
                            entitiesOf(zone)
                        end
                    end
                end

                probe.each(container, source, entitiesOf, function(how, ways, state)
                    -- Some answers do not fit together and make a script fail. That matters only if nothing else came of it.
                    if state.problem and #ways == 0 and #state.quiet == 0 or not state.complete then
                        report({ script = path:sub(9), zone = how.zone, how = how.kind, name = tostring(how.name or ''), verdict = 'reader', why = state.problem or 'too many conditions, search cut off' })
                    end

                    for _, way in ipairs(ways) do
                        local entities = (how.kind == 'talk' or how.kind == 'trade') and entitiesOf(how.zone, how.name) or {}
                        if
                            not isPossible(way, entities) or
                            kOnly and
                            kOnly:match('^%S+ (.*)$') ~= tostring(how.name) .. ' ' .. way.id
                        then
                            goto skip_to_next
                        end

                        local step     = playStep(container, path:sub(9), how, way, entities)
                        count          = count + 1
                        if step.verdict ~= 'passed' then
                            table.insert(bad, string.format('zone %d %s %s event %d: %s, %s', how.zone, how.kind, tostring(how.name), way.id, step.verdict, tostring(step.why)))
                        end

                        ::skip_to_next::
                    end
                end)

                assert(#bad == 0, string.format('%d of %d steps:\n%s', #bad, count, table.concat(bad, '\n')))
            end)
        end
    end
end

-- For journey.lua
exports.toJson     = toJson
exports.words      = words
exports.give       = kGive
exports.entitiesOf = entitiesOf

return exports
