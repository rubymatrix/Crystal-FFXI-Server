-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- Plays a whole storyline in order with one character and the 2010 client.
--
-- At every point only what the scripts offer the character in its real state is played. When nothing is left to do, the
-- one thing a script still asks for is handed over and noted as given: an item, a key item, rank points, a day of waiting.
-- When even that does not help, the mission is noted as stuck and completed by hand, so the next one can be tried.
-- Fights are won for the player and also noted.
--
-- ET_STORY names a file that gets one line of JSON for everything that happened.
-----------------------------------
local client2010 = require('scripts/tests/client_events/client')
local probe      = require('scripts/tests/client_events/probe')
local steps      = require('scripts/tests/client_events/steps')

local exports = {}

local function doNothing()
end

local kStory    = os.getenv('ET_STORY')
-- Lines of "<zone> <event>": events seen to move something on when played on their own (steps.lua). They come first, and
-- only what leads to one of them is ever handed over.
local kMoving   = os.getenv('ET_MOVING')
local kNone     = 65535
-- Things tried in one mission before it counts as stuck
local kMaxTries = 400
local kMaxGifts = 25
-- Ways kept for one event, for people who say the same in many situations
local kMaxWays  = 40

-- How often a mission may come back, as the journey abroad does between its two countries
local kMaxVisits = 4
-- Mobs of one name beaten at once, and how often that is tried in one mission
local kMaxGroup  = 12
local kMaxKills  = 2

-- What moves a mission on but is written outside its script, in the zone's own NPCs. needs is what those ask for.
-- instance: the battle behind that door, which counts as won once the player is inside.
local function elsewhere(title)
    local log, key = xi.mission.log_id, xi.keyItem
    return ({
        ['2_3_Distant_Beliefs'] =
        {
            { zone = xi.zone.PHOMIUNA_AQUEDUCTS, name = 'Wooden_Ladder', x = -159.32, y = -1, z = 60, needs = { ['var Mission[6][228]Status'] = 1 } },
        },

        -- One handle or the other opens the trap door, depending on the day
        ['3_1_To_Each_His_Own_Right'] =
        {
            { zone = xi.zone.CASTLE_OZTROJA, name = '_47b', x = 20.5, y = -1, z = -14.3, needs = { ['status ' .. log.WINDURST] = 3 } },
            { zone = xi.zone.CASTLE_OZTROJA, name = '_47c', x = 19.5, y = -1, z = -14.3, needs = { ['status ' .. log.WINDURST] = 3 } },
        },

        ['31_Shades_of_Vengeance'] =
        {
            { zone = xi.zone.CAEDARVA_MIRE, name = '_273', instance = 5600, needs = { ['status ' .. log.TOAU] = 0, ['keyitem ' .. key.PERIQIA_ASSAULT_AREA_ENTRY_PERMIT] = true } },
        },

        ['42_Path_of_Darkness'] =
        {
            { zone = xi.zone.ALZADAAL_UNDERSEA_RUINS, name = '_20m', instance = 7700, needs = { ['status ' .. log.TOAU] = 1, ['keyitem ' .. key.NYZUL_ISLE_ROUTE] = true } },
        },

        ['44_Nashmeiras_Plea'] =
        {
            { zone = xi.zone.ALZADAAL_UNDERSEA_RUINS, name = '_20m', instance = 7701, needs = { ['status ' .. log.TOAU] = 1, ['keyitem ' .. key.MYTHRIL_MIRROR] = true } },
        },
    })[title] or {}
end

local function readMoving()
    local set  = {}
    local file = kMoving and io.open(kMoving, 'r')
    if file then
        for line in file:lines() do
            set[line] = true
        end

        file:close()
    end

    return set
end

local journeyClass = {}
journeyClass.__index = journeyClass

function journeyClass:note(kind, what, more)
    local line = { story = self.story, mission = self.title or '', kind = kind, what = what }
    for key, value in pairs(more or {}) do
        line[key] = value
    end

    if kStory then
        local file = assert(io.open(kStory, 'a'))
        file:write(steps.toJson(line), '\n')
        file:close()
    end
end

-- What a need is right now for this character. nil when only playing it can tell.
function journeyClass:actual(need)
    local player = self.player
    local parts  = steps.words(need.key)
    local kind   = parts[1]
    local rest   = table.concat(parts, ' ', 2)
    if kind == 'mission' then
        return player:getCurrentMission(parts[2])
    elseif kind == 'status' then
        if parts[3] then
            return player:getMissionStatus(parts[2], parts[3])
        end

        return player:getMissionStatus(parts[2])
    elseif kind == 'var' then
        return player:getCharVar(rest)
    elseif kind == 'localvar' then
        return player:getLocalVar(rest)
    elseif kind == 'nation' then
        return player:getNation()
    elseif kind == 'rank' then
        return player:getRank(player:getNation())
    elseif kind == 'completed' then
        return player:hasCompletedMission(parts[2], parts[3])
    elseif kind == 'quest' then
        return player:getQuestStatus(parts[2], parts[3])
    elseif kind == 'keyitem' then
        return player:hasKeyItem(parts[2])
    elseif kind == 'item' then
        return player:hasItem(parts[2])
    elseif kind == 'spell' then
        return player:hasSpell(parts[2])
    elseif kind == 'title' then
        return player:hasTitle(parts[2])
    elseif kind == 'equip' then
        return player:getEquipID(parts[2])
    end

    return nil
end

-- The needs of a way this character does not meet. The script itself is asked, with what is true of the character: a need
-- it read but does not care about, or meets in another way than the one noted, is none.
function journeyClass:missing(way)
    local list, facts, noted = {}, {}, {}
    for _, need in ipairs(way.needs) do
        local actual = self:actual(need)
        noted[need.key] = need.value
        if actual ~= nil and actual ~= need.value then
            -- The outcome of a battle is part of playing it
            if not (way.how.kind == 'finish' and need.key:match('^localvar ')) then
                table.insert(list, need)
            end
        end

        table.insert(facts, tostring(actual))
    end

    if #list == 0 then
        return list
    end

    local now = table.concat(facts, ' ')
    if way.asked == now then
        return way.lacks
    end

    -- Whether the script does the same for this character if only the needs in given were met
    local function holds(given)
        return way.replay(function(key)
            -- The outcome of a battle is part of playing it
            if
                not given[key] and
                not (way.how.kind == 'finish' and key:match('^localvar '))
            then
                local actual = self:actual({ key = key })
                if actual ~= nil then
                    return actual
                end
            end

            return noted[key]
        end)
    end

    -- Take back whatever the script can do without. What a player cannot be given goes first.
    local given, order, easy = {}, {}, {}
    for _, need in ipairs(list) do
        given[need.key] = true
        local kind      = need.key:match('^%a+')
        local hard      = need.value == false or kind == 'status' or kind == 'mission' or kind == 'var'
        table.insert(hard and order or easy, need)
    end

    for _, need in ipairs(easy) do
        table.insert(order, need)
    end

    for _, need in ipairs(holds(given) and order or {}) do
        given[need.key] = nil
        if not holds(given) then
            given[need.key] = true
        end
    end

    local lacks = {}
    for _, need in ipairs(list) do
        if given[need.key] then
            table.insert(lacks, need)
        end
    end

    way.asked, way.lacks = now, lacks
    return lacks
end

function journeyClass:state()
    local list = { self.player:getCurrentMission(self.area), self.player:getMissionStatus(self.area) }
    for _, need in ipairs(self.watched) do
        table.insert(list, tostring(self:actual(need)))
    end

    return table.concat(list, ' ')
end

function journeyClass:load()
    self.ways, self.watched, self.order, self.titles, self.containers = {}, {}, {}, {}, {}
    local files, seen, known = GetContainerFilenamesList(), {}, {}
    for i = 1, #files do
        local path = files[i]:gsub('[\\]', '/')
        if path:sub(1, #self.folder + 9) == 'scripts/' .. self.folder .. '/' then
            local container = probe.container(files[i])
            local title     = path:match('([^/]+)$')
            if not known[container.missionId] then
                known[container.missionId] = true
                table.insert(self.order, { id = container.missionId, title = title })
            end

            self.titles[container.missionId] = title
            self.containers[container.missionId] = container
            local source = path:match('%.lua$') and path or path .. '.lua'
            for _, section in ipairs(container.sections) do
                for zone in pairs(section) do
                    if type(zone) == 'number' then
                        steps.entitiesOf(zone)
                    end
                end
            end

            probe.each(container, source, steps.entitiesOf, function(how, ways, state)
                local function add(way)
                    way.how    = how
                    way.useful = way.quiet or self.moving[how.zone .. ' ' .. way.id] or false
                    way.name = string.format('%s %s %s in zone %d', title, how.kind, tostring(how.name or ''), how.zone)
                    table.insert(self.ways, way)
                    for _, need in ipairs(way.needs) do
                        if not seen[need.key] then
                            seen[need.key] = true
                            table.insert(self.watched, { key = need.key, value = need.value })
                        end
                    end
                end

                for _, way in ipairs(ways) do
                    add(way)
                end

                for _, way in ipairs(state.quiet) do
                    add(way)
                end
            end, kMaxWays)
        end
    end

    table.sort(self.order, function(a, b)
        return a.title < b.title
    end)

    for id, title in pairs(self.titles) do
        for _, entry in ipairs(elsewhere(title)) do
            local needs = { { key = 'mission ' .. self.area, value = id } }
            for key, value in pairs(entry.needs) do
                table.insert(needs, { key = key, value = value })
            end

            for _, axis in ipairs({ 'x', 'y', 'z' }) do
                if entry[axis] then
                    table.insert(needs, { key = axis, value = entry[axis] })
                end
            end

            -- Several can share a name: the closest one is meant
            local near, best
            for number, entity in ipairs(steps.entitiesOf(entry.zone, entry.name)) do
                local distance = entry.x and (entity.x - entry.x) ^ 2 + (entity.z - entry.z) ^ 2 or number
                if not near or distance < best then
                    near, best = number, distance
                end
            end

            table.insert(needs, { key = 'npc', value = near or 1 })
            table.insert(self.ways,
            {
                how      = { kind = 'talk', name = entry.name, zone = entry.zone },
                changes  = 'elsewhere',
                useful   = true,
                name     = string.format('%s talk %s in zone %d', title, entry.name, entry.zone),
                needs    = needs,
                trades   = {},
                instance = entry.instance,
                replay   = function(fixed)
                    for _, need in ipairs(needs) do
                        if need.key ~= 'npc' and fixed(need.key) ~= need.value then
                            return false
                        end
                    end

                    return true
                end,
            })
        end
    end

    local first, second = {}, {}
    for _, way in ipairs(self.ways) do
        table.insert((way.useful and not way.quiet) and first or second, way)
    end

    for _, way in ipairs(second) do
        table.insert(first, way)
    end

    self.ways = first
    for number, way in ipairs(self.ways) do
        way.key = number .. ' '
        -- What the player sees of it: two ways to the same scene need not both be played in the same situation
        way.scene = way.name .. ' ' .. tostring(way.id or way.changes) .. ' '
        for _, need in ipairs(way.needs) do
            if need.key == 'npc' then
                way.scene = way.scene .. tostring(need.value) .. ' '
            end
        end
    end
end

-- Does one thing in the world, plays whatever comes of it and notes the mobs that appear
function journeyClass:act(way, answers)
    local spawn   = SpawnMob
    self.appeared = {}
    SpawnMob      = function(id, ...)
        table.insert(self.appeared, id)
        return spawn(id, ...)
    end

    local ok, run = pcall(self.doIt, self, way, answers)
    SpawnMob      = spawn
    if not ok then
        error(run, 0)
    end

    return run
end

-- Beats every mob that appeared, for real as far as the server can tell. Returns whether there was one.
function journeyClass:beat(name)
    local beaten = false
    for _, id in ipairs(self.appeared) do
        local mob = GetMobByID(id)
        if mob and mob:isSpawned() then
            self:note('fight', name .. ': ' .. mob:getName())
            self.client:after(function()
                self.player:claimAndKillMob(mob)
            end)

            beaten = true
        end
    end

    self.appeared = {}
    return beaten
end

-- Wins the battle of the instance the player has just been let into. Nobody fights: the server is told it is over.
function journeyClass:instance(way, run)
    local instance = self.player:getInstance()
    if instance:getID() ~= way.instance then
        return run
    end

    -- A door that hangs is a fault, but the server moves the player on after 35 seconds
    if not run.ok then
        self:note('event', way.name, { events = run.events, ok = false, why = run.why, moved = false })
        for _ = 1, 40 do
            xi.test.world:skipTime(1)
            self.player:tick()
        end

        run = self.client:play()
    end

    if self.player:getZoneID() ~= instance:getZone():getID() then
        return run
    end

    self:note('fight', way.name .. ' (instance ' .. way.instance .. ')')
    local after = self.client:after(function()
        instance:complete()
        xi.test.world:tick()
    end)

    for _, event in ipairs(after.events) do
        table.insert(run.events, event)
    end

    run.ok, run.why = after.ok, after.why
    return run
end

function journeyClass:doIt(way, answers)
    local how, player, client = way.how, self.player, self.client
    local entities = (how.kind == 'talk' or how.kind == 'trade') and steps.entitiesOf(how.zone, how.name) or {}
    local index, option = 1, 0
    local place, trade, previous
    for _, need in ipairs(way.needs) do
        if need.key == 'npc' then
            index = need.value
        elseif need.key == 'option' then
            option = need.value
        elseif need.key == 'previous' then
            previous = need.value
        elseif
            (need.key == 'x' or need.key == 'y' or need.key == 'z') and
            not need.usual
        then
            place           = place or {}
            place[need.key] = need.value
        elseif
            type(need.value) == 'boolean' and
            need.value and
            need.key:match('^trade')
        then
            trade = way.trades[need.key]
        end
    end

    local entity = entities[index]
    if place then
        local base = entity or { x = 0, y = 0, z = 0 }
        place      = { x = place.x or base.x, y = place.y or base.y, z = place.z or base.z }
    end

    if how.kind == 'enter' or how.kind == 'after' then
        if previous and previous ~= 0 and player:getZoneID() ~= previous then
            client:enter(previous)
        end

        return client:enter(how.zone, place, answers)
    end

    if player:getZoneID() ~= how.zone then
        local before = self:state()
        local run    = client:enter(how.zone)
        if not run.ok or self:state() ~= before then
            return run
        elseif #run.events > 0 then
            -- A scene on the way in does not keep the player from what they came for
            self:note('event', 'on the way: ' .. way.name, { events = run.events, ok = true, why = '', moved = false })
        end
    end

    if how.kind == 'talk' or how.kind == 'trade' then
        if not entity then
            return { ok = true, events = {}, asked = {}, nothing = 'no NPC ' .. how.name }
        elseif trade then
            local items = {}
            for _, item in ipairs(trade) do
                steps.hand(player, item)
                table.insert(items, item)
            end

            self:note('given', 'the items to trade for ' .. way.name)
            return client:trade(entity.id, items, answers, place)
        end

        local run = client:talk(entity.id, answers, place)
        if way.instance and self.player:getInstance() then
            return self:instance(way, run)
        end

        return run
    elseif how.kind == 'area' then
        return client:after(function()
            InteractionGlobal.onTriggerAreaEnter(player, { getTriggerAreaID = function()
                return how.name
            end }, nil, doNothing)
        end, answers)
    elseif how.kind == 'kill' then
        self:note('fight', way.name)
        -- A script may want to see every one of a group fall
        return client:after(function()
            local mobs = steps.entitiesOf(how.zone, how.name)
            for i = 1, math.max(1, math.min(#mobs, kMaxGroup)) do
                InteractionGlobal.onMobDeath(steps.fallen(how.name, mobs[i] and mobs[i].id), player, { isKiller = true, noKiller = false }, doNothing)
            end
        end, answers)
    end

    self:note('fight', way.name)
    for _, need in ipairs(way.needs) do
        local name = need.key:match('^localvar (.*)$')
        if name then
            player:setLocalVar(name, need.value)
        end
    end

    return client:after(function()
        InteractionGlobal.onEventFinish(player, how.name, option, player, doNothing)
    end, answers)
end

-- Every order of answers worth trying after a run, except the one it had
local function otherAnswers(run, answers)
    local list, menus = {}, {}
    for i = 1, #run.asked do
        -- The same menu a third time is somebody asking for the explanation again
        local menu = table.concat(run.asked[i].choices or {}, ' ')
        menus[menu] = (menus[menu] or 0) + 1
        run.asked[i].again = menus[menu]
    end

    for i = #answers + 1, #run.asked do
        local asked = run.asked[i]
        for _, number in ipairs(asked.again < 3 and asked.choices or {}) do
            if number ~= asked.answer then
                local path = {}
                for k = 1, i - 1 do
                    path[k] = run.asked[k].answer
                end

                path[i] = number
                table.insert(list, path)
            end
        end
    end

    return list
end

function journeyClass:recover()
    self.client:recover()
    self.client:enter(self.player:getZoneID())
end

-- Plays one way until something changes. Returns whether it did.
function journeyClass:try(way)
    local before = self:state()
    local todo   = { {} }
    local count  = 0
    while #todo > 0 and count < 8 do
        count         = count + 1
        local answers = table.remove(todo, 1)
        local ok, run = pcall(self.act, self, way, answers)
        if not ok then
            self:note('broken', way.name, { why = tostring(run) })
            self:recover()
            return false
        end

        local moved = self:state() ~= before
        if run.ok and not moved and #run.events > 0 and self:beat(way.name) then
            -- Whoever called the mobs has something else to say now
            self:note('event', way.name, { events = run.events, ok = true, why = '', moved = false })
            ok, run = pcall(self.act, self, way, answers)
            if not ok then
                self:note('broken', way.name, { why = tostring(run) })
                self:recover()
                return false
            end

            moved = self:state() ~= before
        end

        for _, spawned in ipairs(way.spawned or {}) do
            pcall(DespawnMob, spawned)
        end

        if #run.events > 0 or moved or not run.ok then
            self:note((#run.events > 0 or not run.ok) and 'event' or 'quiet', way.name, { events = run.events, ok = run.ok, why = run.why or '', moved = moved, state = self:state():sub(1, 40) })
        end

        if not run.ok then
            self.failures = self.failures + 1
            self:recover()
        end

        if moved then
            return true
        end

        for _, path in ipairs(otherAnswers(run, answers)) do
            table.insert(todo, path)
        end
    end

    return false
end

-- Asks a gate guard for a mission, the way a player does
function journeyClass:accept(target)
    local guard = self.guard
    if not guard then
        return false
    end

    local todo, count = { { close = true } }, 0
    if self.player:getZoneID() ~= guard.zone then
        self.client:enter(guard.zone)
    end

    while #todo > 0 and count < 250 do
        count         = count + 1
        local answers = table.remove(todo, 1)
        local status  = self.player:getMissionStatus(self.area)
        local had     = {}
        for _, entry in ipairs(self.order) do
            had[entry.id] = self.player:hasCompletedMission(self.area, entry.id)
        end

        local run     = self.client:talk(guard.name, answers)
        local now     = self.player:getCurrentMission(self.area)
        if not run.ok then
            self.failures = self.failures + 1
            self:note('event', 'asking ' .. guard.name, { events = run.events, ok = false, why = run.why or '' })
            self:recover()
        end

        if now == target.id then
            self:note('event', 'accepted from ' .. guard.name, { events = run.events, ok = run.ok, why = run.why or '', moved = true })
            return true
        elseif now ~= kNone then
            -- Giving a mission up also forgets that it was finished before
            self.player:delMission(self.area, now)
            if had[now] then
                self.player:addMission(self.area, now)
                self.player:completeMission(self.area, now)
            end

            self.player:setMissionStatus(self.area, status)
        end

        for _, path in ipairs(otherAnswers(run, answers)) do
            path.close = true
            table.insert(todo, path)
        end
    end

    return false
end

-- Gets a mission the way its own script gives it: from the guard, or after the scenes that come before that, which
-- may be the last ones of the mission before
function journeyClass:obtain(target)
    if self:accept(target) then
        return true
    end

    local tried  = {}
    local waited = false
    local before = target.title
    for number, entry in ipairs(self.order) do
        if entry.id == target.id and number > 1 then
            before = self.order[number - 1].title
        end
    end

    for _ = 1, 10 do
        local state, moved = self:state(), false
        for _, way in ipairs(self.ways) do
            local title = way.name:match('^%S+')
            if
                (title == target.title or title == before) and
                not tried[way.scene .. state] and
                #self:missing(way) == 0
            then
                tried[way.scene .. state] = true
                moved = self:try(way)
                if moved then
                    break
                end
            end
        end

        if self.player:getCurrentMission(self.area) == target.id then
            return true
        elseif not moved then
            if waited then
                return false
            end

            -- Some closing scenes only come after a while
            waited = true
            xi.test.world:skipToNextVanaDay()
            for _, way in ipairs(self.ways) do
                way.asked = nil
            end
        elseif self:accept(target) then
            return true
        end
    end

    return false
end

-- What the closest ways on from here still lack
function journeyClass:lacking(id)
    local list = {}
    for _, way in ipairs(self.ways) do
        local mine = way.useful
        for _, need in ipairs(way.needs) do
            mine = mine and not (need.key == 'mission ' .. self.area and need.value ~= id)
        end

        local missing = mine and self:missing(way) or {}
        if #missing > 0 then
            local keys = {}
            for _, need in ipairs(missing) do
                table.insert(keys, need.key .. '=' .. tostring(need.value) .. ' (is ' .. tostring(self:actual(need)) .. ')')
            end

            table.insert(list, { #missing, way.name .. ' -> ' .. tostring(way.id or way.changes) .. ' lacks ' .. table.concat(keys, ', ') })
        end
    end

    table.sort(list, function(a, b)
        return a[1] < b[1]
    end)

    local shown = {}
    for i = 1, math.min(3, #list) do
        table.insert(shown, list[i][2])
    end

    return table.concat(shown, '; ')
end

-- Hands over the smallest thing that opens something new. With ahead, that may be the mission's own progress, as when a
-- battle that is not fought here would have been won; only ever forward. Returns whether there was one.
function journeyClass:gift(tried, ahead)
    local best, bestMissing, bestJump
    local before = self:state()
    for _, way in ipairs(self.ways) do
        if not tried[way.scene .. before] then
            local missing = self:missing(way)
            local usable  = way.useful and #missing > 0 and #missing <= 6
            local jump    = 0
            for _, need in ipairs(missing) do
                local kind = need.key:match('^%a+')
                local forward = ahead and kind == 'status' and (need.key .. ' '):find('status ' .. self.area .. ' ', 1, true) == 1 and need.value > self:actual(need)
                local back = kind == 'var' and not need.key:find('Time') and need.value < self:actual(need)
                if forward then
                    jump = jump + need.value - self:actual(need)
                end

                if type(need.value) == 'boolean' and not need.value or back then
                    -- Nobody is helped by losing something or being set back
                    usable = false
                elseif
                    kind == 'mission' or
                    (kind == 'status' and not forward) or
                    kind == 'nation' or
                    kind == 'completed' or
                    (kind == 'quest' and need.value == 0)
                then
                    usable = false
                end
            end

            -- As little as possible, and no further ahead than needed
            local better = not best or #missing < #bestMissing or (#missing == #bestMissing and jump < bestJump)
            if usable and better and not self.given[way.key] then
                local onMission = false
                for _, need in ipairs(way.needs) do
                    if
                        need.key == 'mission ' .. self.area and
                        need.value == self.player:getCurrentMission(self.area)
                    then
                        onMission = true
                    end
                end

                if onMission then
                    best, bestMissing, bestJump = way, missing, jump
                end
            end
        end
    end

    if not best then
        return false
    end

    self.given[best.key] = true
    for _, need in ipairs(bestMissing) do
        local parts = steps.words(need.key)
        local kind  = table.remove(parts, 1)
        self:note('given', need.key .. ' = ' .. tostring(need.value), { why = 'for ' .. best.name, was = tostring(self:actual(need)) })
        local value = need.value
        if kind == 'var' and value > self.started - xi.vanaTime.DAY then
            -- A deadline moves with the clock
            value = value - self.started + VanadielTime()
        end

        steps.give[kind](self.player, value, unpack(parts))
    end

    return true
end

-- Plays from the character's current mission until it changes. Returns whether it did by itself.
function journeyClass:mission(id)
    local tried, tries, gifts, kills, walked = {}, 0, 0, {}, {}
    self.given = {}
    while self.player:getCurrentMission(self.area) == id and tries < kMaxTries do
        local state = self:state()
        local here  = self.player:getZoneID()
        local function go(near)
            for _, way in ipairs(self.ways) do
                local key  = way.scene .. state
                local kind = way.how.kind
                local stay = way.how.zone == here and way.useful and (kind == 'kill' or not way.quiet) and kind ~= 'enter' and kind ~= 'after'
                local done = kind == 'kill' and (kills[way.name] or 0) >= kMaxKills
                if
                    (stay or not near) and
                    not done and
                    not tried[key] and
                    #self:missing(way) == 0
                then
                    tried[key] = true
                    tries      = tries + 1
                    if kind == 'kill' then
                        kills[way.name] = (kills[way.name] or 0) + 1
                    end

                    if self:try(way) then
                        if kind ~= 'kill' then
                            kills = {}
                        end

                        return true
                    end
                end
            end

            return false
        end

        -- What a script remembers only until the player leaves the zone has to be used first
        local moved = go(true) or go(false)

        if not moved and not walked[state] then
            -- Some people only go on once the player has been elsewhere
            walked[state] = true
            for _, zone in ipairs({ xi.zone.LOWER_JEUNO, xi.zone.PORT_JEUNO }) do
                self.client:enter(zone)
            end

            moved = self:state() ~= state
        end

        if not moved then
            gifts = gifts + 1
            if gifts > kMaxGifts or not (self:gift(tried) or self:gift(tried, true)) then
                return false
            end
        end
    end

    return self.player:getCurrentMission(self.area) ~= id
end

-- story: { name =, folder =, area =, nation =, guard = { name =, zone = } }
function exports.play(story)
    local self    = setmetatable({ story = story.name, folder = story.folder, area = story.area, guard = story.guard, failures = 0, moving = readMoving() }, journeyClass)
    self.started = VanadielTime()
    self:load()
    self.player   = xi.test.world:spawnPlayer({ level = 75 })
    self.player:setNation(story.nation or 0)
    if not story.guard then
        self.player:setRank(10)
    end

    self.client       = client2010.new(self.player)
    self.client.label = 'story ' .. story.name
    local stuck, done = {}, 0
    local finished    = {}
    if not story.guard then
        self.player:addMission(self.area, self.order[1].id)
    end

    for _ = 1, 80 do
        local now = self.player:getCurrentMission(self.area)
        if
            now == kNone or
            (finished[now] or 0) >= kMaxVisits or
            not self.titles[now]
        then
            local target
            for _, entry in ipairs(self.order) do
                -- The legs of the journey abroad come from the journey itself, never from the guard
                local leg = story.guard and entry.id >= 6 and entry.id <= 9
                if
                    not leg and
                    not finished[entry.id] and
                    not self.player:hasCompletedMission(self.area, entry.id)
                then
                    target = entry
                    break
                end
            end

            if not target then
                break
            end

            self.title = target.title
            if now ~= kNone and story.guard then
                local had = self.player:hasCompletedMission(self.area, now)
                self.player:delMission(self.area, now)
                if had then
                    self.player:addMission(self.area, now)
                    self.player:completeMission(self.area, now)
                end
            end

            self.player:setRankPoints(4000)
            if not self:obtain(target) then
                self:note('given', 'the mission itself', { why = story.guard and string.format('the guard did not offer it (rank %d, points %d, offers %s)', self.player:getRank(self.area), self.player:getRankPoints(), bit.tohex(bit.bnot((xi.mission.getMissionMask(self.player))))) or 'the one before did not lead to it' })
                self.player:delMission(self.area, self.player:getCurrentMission(self.area))
                self.player:addMission(self.area, target.id)
                self.player:setMissionStatus(self.area, 0)
            end

            now = self.player:getCurrentMission(self.area)
        end

        self.title    = self.titles[now] or tostring(now)
        finished[now] = (finished[now] or 0) + 1
        if self:mission(now) then
            done = done + 1
            self:note('done', self.title, { next = self.player:getCurrentMission(self.area) })
        else
            table.insert(stuck, self.title)
            self:note('stuck', self.title, { why = self:lacking(now), state = self:state():sub(1, 60) })
            -- Finished by hand, reward and all, so that the missions after it get their turn
            self.containers[now]:complete(self.player)
            self.player:setMissionStatus(self.area, 0)
        end
    end

    assert(#stuck == 0 and self.failures == 0, string.format('%d missions finished, %d events failed, stuck in: %s', done, self.failures, table.concat(stuck, ', ')))
end

return exports
