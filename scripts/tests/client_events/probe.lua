-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- Finds out what a player needs for a mission or quest script to start each of its events.
--
-- A script's handler is run with a stand-in player. Every question the script asks about the player is answered in every
-- way its own source suggests, one run per way, and the event it then starts is noted with the answers that led to it.
-- Nothing in the world changes: whatever a script tries to do to the stand-in player is ignored.
-----------------------------------
local exports = {}

-- Runs per handler before the search is cut off
local kMaxRuns = 40000
-- Different ways kept for one event of one handler, unless the caller wants more
local kMaxWays = 3
local kNone    = 65535
-- The client the events are played with
local kVersion = '20100904_2'

-- Zones that came after Treasures of Aht Urhgan. Those from 80 to 99 and from 256 on did too.
local kLater = {}
for _, zone in ipairs({ 15, 45, 129, 132, 136, 137, 138, 155, 156, 164, 171, 175, 182, 189, 199, 214, 215, 216, 217, 218, 219, 222, 253, 254, 255 }) do
    kLater[zone] = true
end

-- Hours that fall into every part of the day, noon first
local kHours = { 12, 0, 5, 6, 8, 17, 19, 21, 23 }

-- What a script can compare a noted time with. Each is read again when the step is played.
local kClocks = { VanadielUniqueDay = { 0, -1, 3 }, GetSystemTime = { -100000, 100000 } }

-- Clothes a level 75 warrior can wear, for the scripts that ask what the player has on. The first is allowed at the palace.
local kClothes =
{
    [xi.slot.BODY]  = 12555, -- Haubergeon
    [xi.slot.HANDS] = 12696, -- Leather Gloves
    [xi.slot.LEGS]  = 12824, -- Leather Trousers
    [xi.slot.FEET]  = 12952, -- Leather Highboots
}

local function readFile(path)
    local file = assert(io.open(path, 'r'))
    local text = file:read('*a')
    file:close()
    return text
end

local function sortedKeys(set)
    local list = {}
    for value in pairs(set) do
        table.insert(list, value)
    end

    table.sort(list)
    return list
end

-- The script as the server runs it. A module that changes a script loads its own copy of it.
function exports.container(file)
    local name = file:gsub('[\\]', '/'):gsub('^%./', ''):gsub('%.lua$', '')
    return type(package.loaded[name]) == 'table' and package.loaded[name] or require(file)
end

-- The files the handlers of a script were written in
local function sourcesOf(value, known, list)
    if type(value) == 'function' then
        local source = debug.getinfo(value, 'S').source:gsub('^@', ''):gsub('[\\]', '/')
        if not known[source] and not source:find('scripts/globals/', 1, true) then
            known[source] = true
            table.insert(list, source)
        end
    elseif type(value) == 'table' and not known[value] then
        known[value] = true
        for _, entry in pairs(value) do
            sourcesOf(entry, known, list)
        end
    end

    return list
end

-- The mobs a script names, as in its zone's list of ids
function exports.mobNames(mission)
    local names = {}
    for _, source in ipairs(sourcesOf(mission.sections, {}, {})) do
        local file = io.open(source, 'r')
        for name in (file and file:read('*a') or ''):gmatch('%.mob%.([%u%d_]+)') do
            table.insert(names, name)
        end

        if file then
            file:close()
        end
    end

    return names
end

-- What the source of a script says a value can be
local function readHints(path, mission)
    local text  = readFile(path)
    for _, source in ipairs(sourcesOf(mission.sections, {}, {})) do
        local file = io.open(source, 'r')
        if file then
            text = text .. file:read('*a')
            file:close()
        end
    end

    local hints = { numbers = { [0] = true, [1] = true }, missions = {}, previous = {}, battles = {}, position = { X = {}, Y = {}, Z = {} } }
    for number in text:gmatch('[=~<>]=?%s*(%d+)') do
        hints.numbers[tonumber(number)] = true
    end

    for number in text:gmatch('[<>]=?%s*(%d+)') do
        hints.numbers[tonumber(number) + 1]              = true
        hints.numbers[math.max(tonumber(number) - 1, 0)] = true
    end

    mission.testRandom = text:find('random', 1, true) ~= nil

    -- What a script rolls, it also asks for
    for low, high in text:gmatch('randomInt%((%d+),%s*(%d+)%)') do
        if high - low <= 16 then
            for number = tonumber(low), tonumber(high) do
                hints.numbers[number] = true
            end
        end
    end

    -- Won battles are told apart by name, or by how far they are from the first of a row
    for name in text:gmatch('xi%.battlefield%.id%.([%w_]+)') do
        if xi.battlefield.id[name] then
            hints.battles[xi.battlefield.id[name]] = true
        end
    end

    for number in text:gmatch("'battlefieldWin'%)%s*%-%s*(%d+)") do
        for offset = 0, 5 do
            hints.battles[tonumber(number) + offset] = true
        end
    end

    -- Which variables hold a time, and by which clock
    hints.clocks, hints.jobs, hints.quantities = {}, {}, {}
    for line in text:gmatch('[^\n]+') do
        for clock in pairs(kClocks) do
            if line:find(clock .. '()', 1, true) then
                for name in line:gmatch("[gs]etV?a?r?C?h?a?r?V?a?r?%([^']*'([%w_]+)'") do
                    hints.clocks[name] = clock
                end

                for name in line:gmatch('vars%.([%w_]+)') do
                    hints.clocks[name] = clock
                end
            end
        end
    end

    for name in text:gmatch('xi%.job%.([%u]+)') do
        hints.jobs[xi.job[name] or 1] = true
    end

    hints.mogHouse = text:find('moghouseZones', 1, true) ~= nil
    mission.testMogHouse = hints.mogHouse

    -- A script that counts up before it compares is asked one short of the goal
    if text:find('incrementCharVar', 1, true) then
        for number in text:gmatch('== (%d+)') do
            hints.numbers[math.max(tonumber(number) - 1, 0)] = true
        end
    end

    -- Larger ones are negative numbers for an event, not something a player has
    for number in pairs(hints.numbers) do
        if number >= 2147483648 then
            hints.numbers[number] = nil
        end
    end

    hints.weathers = {}
    if text:find('getWeather()', 1, true) then
        for _, weather in ipairs({ xi.weather.HOT_SPELL, xi.weather.RAIN, xi.weather.DUST_STORM, xi.weather.WIND, xi.weather.SNOW, xi.weather.THUNDER, xi.weather.AURORAS, xi.weather.GLOOM }) do
            hints.weathers[weather] = true
        end
    end

    for number in text:gmatch('getItemQty%b()%s*[=<>]+%s*(%d+)') do
        hints.quantities[math.max(tonumber(number), 1)] = true
    end

    -- A deadline can be over, near or far away
    if text:find('VanadielTime()', 1, true) then
        hints.now       = VanadielTime()
        hints.deadlines = { [0] = true, [VanadielTime() + xi.vanaTime.HOUR / 2] = true, [VanadielTime() + xi.vanaTime.DAY / 2] = true }
    end

    for args in text:gmatch('setMissionStatus%b()') do
        for number in args:gmatch(',%s*(%d+)') do
            hints.numbers[tonumber(number)] = true
        end
    end

    for args in text:gmatch('setVar%b()') do
        local number = args:match(',%s*(%d+)%s*%)$')
        if number then
            hints.numbers[tonumber(number)] = true
        end
    end

    local all = 0
    for args in text:gmatch('Bits?S?e?t?%b()') do
        for number in args:gmatch(',%s*(%d+)') do
            if tonumber(number) < 31 then
                local value = bit.lshift(1, tonumber(number))
                all         = bit.bor(all, value)
                hints.numbers[value] = true
            end
        end
    end

    hints.numbers[all] = true

    for area, name in text:gmatch('xi%.mission%.id%.([%w_]+)%.([%w_]+)') do
        local id = xi.mission.id[area] and xi.mission.id[area][name]
        if id then
            hints.missions[id] = true
            -- Having done a mission means being on a later one
            local after
            for _, other in pairs(xi.mission.id[area]) do
                if other > id and other ~= kNone and (not after or other < after) then
                    after = other
                end
            end

            hints.missions[after or id] = true
        end
    end

    for name in text:gmatch('prevZone%s*[=~]=%s*xi%.zone%.([%w_]+)') do
        if xi.zone[name] then
            hints.previous[xi.zone[name]] = true
        end
    end

    for name in text:gmatch('getPreviousZone%(%)%s*[=~]=%s*xi%.zone%.([%w_]+)') do
        if xi.zone[name] then
            hints.previous[xi.zone[name]] = true
        end
    end

    for axis, number in text:gmatch('get([XYZ])Pos%(%)%s*[<>]=?%s*(%-?[%d%.]+)') do
        hints.position[axis][tonumber(number) - 1] = true
        hints.position[axis][tonumber(number) + 1] = true
    end

    for axis, number in text:gmatch('get([XYZ])Pos%(%)%s*==%s*(%-?[%d%.]+)') do
        hints.position[axis][tonumber(number)] = true
    end

    return hints
end

local runClass = {}
runClass.__index = runClass

-- The answer to one question about the player. The same question gets the same answer for the whole run.
function runClass:ask(key, options)
    key = key:gsub(' nil$', ' 0')
    local known = self.answers[key]
    if known ~= nil then
        return known
    end

    if self.fixed then
        local value = self.fixed(key)
        if value == nil then
            value = options[1]
        end

        self.answers[key] = value
        return value
    end

    local at     = #self.trail + 1
    local choice = self.path[at] or 1
    local value  = options[choice]
    table.insert(self.trail, { key = key, value = value, count = #options, choice = choice })
    self.answers[key] = value
    return value
end

local function first(value, set)
    local list = { value }
    for _, other in ipairs(sortedKeys(set)) do
        if other ~= value then
            table.insert(list, other)
        end
    end

    return list
end

local kFlags = { false, true }

-- The log and number of the mission being read. A quest has neither.
local function logOf(mission)
    return mission.missionId and mission.areaId or nil
end

local function playerFor(run, mission, hints, zone, start)
    local own  = logOf(mission)
    local home = mission.areaId and mission.areaId <= 2 and mission.areaId or 0

    -- A variable can hold a number the script knows, or a time before, at or after now
    local function var(name)
        local key   = 'var ' .. name
        local clock = hints.clocks[name:match('([%w_]+)$')]
        if not clock or run.fixed or run.answers[key] ~= nil then
            local value = run:ask(key, name:find('Time') and hints.deadlines and first(0, hints.deadlines) or first(0, hints.numbers))
            if name:find('Time') and hints.deadlines and value ~= 0 then
                -- A deadline moves with the clock until the step is played
                run.times[key] = { clock = 'VanadielTime', offset = value - hints.now }
            end

            return value
        end

        local options = first(0, hints.numbers)
        local now     = _G[clock]()
        local later   = {}
        for _, offset in ipairs(kClocks[clock]) do
            table.insert(options, now + offset)
            later[now + offset] = { clock = clock, offset = offset }
        end

        local value     = run:ask(key, options)
        run.times[key] = later[value]
        return value
    end

    local numbers = first(0, hints.numbers)
    local ranks   = first(1, hints.numbers)
    local known   =
    {
        getZoneID = function()
            return zone
        end,

        getID = function()
            return 1
        end,

        getName = function()
            return 'Stand-in'
        end,

        getObjType = function()
            return xi.objType.PC
        end,

        isPC = function()
            return true
        end,

        inMogHouse = function()
            return hints.mogHouse
        end,

        getMainLvl = function()
            return run:ask('level', { 75, 10 })
        end,

        getMainJob = function()
            return run:ask('job', first(xi.job.WAR, hints.jobs))
        end,

        getLevelCap = function()
            return run:ask('levelcap', { 75, 50, 55, 60, 65, 70 })
        end,

        getFameLevel = function(_, area)
            return run:ask('fame ' .. area, { 9, 1 })
        end,

        getGil = function()
            return run:ask('gil', { 1000000, 0 })
        end,

        getMeritCount = function()
            return run:ask('merits', { 20, 0 })
        end,

        hasStatusEffect = function(_, id)
            return run:ask('effect ' .. tostring(id), kFlags)
        end,

        hasJob = function(_, id)
            return run:ask('hasjob ' .. tostring(id), kFlags)
        end,

        getCharSkillLevel = function(_, id)
            return run:ask('skill ' .. tostring(id), { 3000, 0 })
        end,

        canEquipItem = function(_, id)
            return run:ask('canequip ' .. tostring(id), { true, false })
        end,

        getCurrentMission = function(_, area)
            local usual   = area == own and mission.missionId or (area <= 2 and kNone or 0)
            local options = first(usual, run.missions)
            if area > 2 then
                -- Only the nations can leave a player without a mission
                for at = #options, 1, -1 do
                    if options[at] == kNone then
                        table.remove(options, at)
                    end
                end
            end

            return run:ask('mission ' .. area, options)
        end,

        getMissionStatus = function(_, area, sub)
            return run:ask('status ' .. area .. (sub and ' ' .. sub or ''), numbers)
        end,

        getCharVar = function(_, name)
            return var(name)
        end,

        getVar = function(self, name)
            return self:getCharVar(name)
        end,

        getLocalVar = function(_, name)
            return run:ask('localvar ' .. name, name == 'battlefieldWin' and first(0, hints.battles) or numbers)
        end,

        getNation        = function()
            return run:ask('nation', first(home, { [0] = true, [1] = true, [2] = true }))
        end,

        getRank          = function(_, nation)
            -- A rank counts for one nation, and the player can only be given one in their own
            if
                nation and
                run:ask('nation', first(nation, { [0] = true, [1] = true, [2] = true })) ~= nation
            then
                return 1
            end

            return run:ask('rank', ranks)
        end,

        isClientVersionAfter = function(_, version, inclusive)
            return version < kVersion or inclusive == true and version == kVersion
        end,

        getChocoboRaisingInfo = function()
            return nil
        end,

        getBattlefield        = function()
            local id = run:ask('battlefield', first(0, hints.battles))
            if id == 0 then
                return nil
            end

            return
            {
                getID = function()
                    return id
                end,

                getLocalVar = function()
                    return 0
                end,
            }
        end,

        getRankPoints = function()
            return run:ask('points', { 4000, 0 })
        end,

        getRace = function()
            return run:ask('race', { 1, 2, 3, 5, 7, 8 })
        end,

        getGender = function()
            return run:ask('race', { 1, 2, 3, 5, 7, 8 }) % 2
        end,

        getEquipID = function(_, slot)
            return run:ask('equip ' .. slot, { 0, kClothes[slot] or xi.item.BRONZE_SWORD })
        end,

        getFreeSlotsCount = function()
            return run:ask('space', { 20, 0 })
        end,

        getPreviousZone = function()
            return run:ask('previous', first(0, hints.previous))
        end,

        getQuestStatus = function(_, area, id)
            return run:ask('quest ' .. area .. ' ' .. tostring(id), { 0, 1, 2 })
        end,

        hasCompletedQuest = function(_, area, id)
            return run:ask('quest ' .. area .. ' ' .. tostring(id), { 0, 1, 2 }) == 2
        end,

        hasCompletedMission = function(self, area, id)
            -- As the server does it: these count as completed once a later one is the current one
            if area == xi.mission.log_id.COP or id >= 64 then
                return id < self:getCurrentMission(area)
            end

            return run:ask('completed ' .. area .. ' ' .. id, kFlags)
        end,

        hasKeyItem = function(_, id)
            return run:ask('keyitem ' .. tostring(id), kFlags)
        end,

        hasItem = function(_, id)
            return run:ask('item ' .. tostring(id), kFlags)
        end,

        findItem = function(_, id)
            return run:ask('item ' .. tostring(id), kFlags) or nil
        end,

        hasSpell = function(_, id)
            return run:ask('spell ' .. tostring(id), kFlags)
        end,

        hasTitle = function(_, id)
            return run:ask('title ' .. tostring(id), kFlags)
        end,

        checkDistance = function()
            return run:ask('distance', { 0 })
        end,

        getXPos = function()
            return run:ask('x', first(start.x, hints.position.X))
        end,

        getYPos = function()
            return run:ask('y', first(start.y, hints.position.Y))
        end,

        getZPos = function()
            return run:ask('z', first(start.z, hints.position.Z))
        end,

        getAlliance = function(self)
            return { self }
        end,

        getParty = function(self)
            return { self }
        end,

        getZone          = function()
            return
            {
                getID = function()
                    return zone
                end,

                getWeather = function()
                    return run:ask('weather', first(xi.weather.NONE, hints.weathers))
                end,

                getLocalVar = function(_, name)
                    return run:ask('zonevar ' .. name, kFlags) and 1 or 0
                end,

                queryEntitiesByName = function(_, name)
                    return { run:entity(name) }
                end,
            }
        end,

        startEvent = function(_, id, ...)
            table.insert(run.started, { id = id, options = { ... } })
        end,
    }
    known.startCutscene         = known.startEvent
    known.startOptionalCutscene = known.startEvent

    return setmetatable({}, { __index = function(_, name)
        return known[name] or function(_, ...)
            if name:match('^is') or name:match('^has') or name:match('^can') then
                return run:ask('other ' .. name .. ' ' .. table.concat({ tostring((...)) }), kFlags)
            elseif name:match('^get') then
                return run:ask('other ' .. name .. ' ' .. table.concat({ tostring((...)) }), { 0 })
            elseif name == 'setMissionStatus' then
                -- What a script writes it can read back
                local area, value, sub = ...
                run.answers['status ' .. area .. (sub and ' ' .. sub or '')] = value
                run:change(name, ...)
            elseif name == 'setCharVar' or name == 'setVar' or name == 'setLocalVar' then
                local key, value = ...
                run.answers[(name == 'setLocalVar' and 'localvar ' or 'var ') .. key] = value
                run:change(name, ...)
            elseif name == 'incrementCharVar' then
                local key, value = ...
                run.answers['var ' .. key] = var(key) + value
                run:change(name, ...)
            elseif
                name:match('^set') or
                name:match('^add') or
                name:match('^del') or
                name:match('^complete') or
                name:match('^increment')
            then
                run:change(name, ...)
            end
        end
    end })
end

-- A stand-in for an NPC or mob. Its name, number and place are real.
local function entityFor(run, name, entities)
    local entity = entities[1]
    if #entities > 1 then
        entity = entities[run:ask('npc', entities.order)]
    end

    local place = entity or { id = 0, x = 0, y = 0, z = 0 }
    return setmetatable({}, { __index = function(_, method)
        return ({
            getID = function()
                return place.id
            end,

            getName = function()
                return name
            end,

            getXPos = function()
                return place.x
            end,

            getYPos = function()
                return place.y
            end,

            getZPos = function()
                return place.z
            end,
        })[method] or function(_, what)
            if method:match('^is') or method:match('^has') then
                return run:ask('npc.' .. method, kFlags)
            elseif method:match('^get') then
                return run:ask('npc.' .. method .. ' ' .. tostring(what), { 0 })
            end
        end
    end })
end

function runClass:entity(name)
    return entityFor(self, name, { { id = 0, x = 0, y = 0, z = 0 } })
end

-- Notes that a script did something to the player
function runClass:change(name, ...)
    local parts = { name }
    for i = 1, select('#', ...) do
        table.insert(parts, tostring((select(i, ...))))
    end

    table.insert(self.changes, table.concat(parts, ' '))
end

local function itemList(items)
    if type(items) ~= 'table' then
        return { { items, 1 } }
    end

    local list = {}
    for _, entry in ipairs(items) do
        if type(entry) == 'table' then
            table.insert(list, { entry[1], entry[2] or 1 })
        else
            table.insert(list, { entry, 1 })
        end
    end

    return list
end

-- What a script can call to change the world. None of it may happen while the script is only being read.
local kChanges = { 'SpawnMob', 'DespawnMob', 'SetServerVariable', 'DisallowRespawn', 'printf' }

-- Runs act() with the world replaced by stand-ins
local function withStandIns(run, act)
    local real = { GetMobByID = GetMobByID, GetNPCByID = GetNPCByID, VanadielHour = VanadielHour, VanadielTOTD = VanadielTOTD }
    local util = {}
    for _, name in ipairs(kChanges) do
        real[name] = _G[name]
        _G[name]   = function(id)
            if name == 'SpawnMob' then
                table.insert(run.spawned, id)
            end

            return run:entity('mob')
        end
    end

    local function trade(_, items)
        local list = itemList(items)
        local name = {}
        for _, entry in ipairs(list) do
            table.insert(name, tostring(entry[1]) .. 'x' .. tostring(entry[2]))
        end

        local key       = 'trade ' .. table.concat(name, ' ')
        run.trades[key] = list
        return run:ask(key, kFlags)
    end

    for _, name in ipairs({ 'tradeHas', 'tradeHasExactly', 'tradeMatches', 'tradeHasOnly' }) do
        util[name]    = npcUtil[name]
        npcUtil[name] = trade
    end

    for _, name in ipairs({ 'giveItem', 'giveKeyItem', 'popFromQM', 'giveReward', 'giveTempItem', 'completeMission', 'completeQuest', 'giveCurrency' }) do
        util[name]    = npcUtil[name]
        npcUtil[name] = function(_, ...)
            run:change(name, ...)
            return true
        end
    end

    GetMobByID = function(id)
        return entityFor(run, 'mob', { { id = id, x = 0, y = 0, z = 0 } })
    end

    GetNPCByID = GetMobByID
    VanadielHour = function()
        return run:ask('hour', kHours)
    end

    VanadielTOTD = function()
        local hour = VanadielHour()
        return hour < 4 and xi.time.MIDNIGHT or hour < 6 and xi.time.NEW_DAY or hour < 7 and xi.time.DAWN or hour < 17 and xi.time.DAY or
            hour < 18 and xi.time.DUSK or hour < 20 and xi.time.EVENING or xi.time.NIGHT
    end

    local ok, result = pcall(act)
    for name, original in pairs(real) do
        _G[name] = original
    end

    for name, original in pairs(util) do
        npcUtil[name] = original
    end

    return ok, result
end

local function show(options)
    local list = {}
    for i = 1, 9 do
        list[i] = type(options[i]) == 'table' and 'table' or tostring(options[i])
    end

    return table.concat(list, ',')
end

local function needsOf(run)
    local needs = {}
    for _, step in ipairs(run.trail) do
        table.insert(needs, { key = step.key, value = step.value, usual = step.choice == 1, time = run.times[step.key] })
    end

    return needs
end

-- Whether a zone came after Treasures of Aht Urhgan
function exports.isLater(zone)
    return zone >= 256 or zone >= 80 and zone < 100 or kLater[zone] or false
end

-- The mission numbers of a log
function exports.idsOf(area)
    for name, id in pairs(xi.mission.log_id) do
        if id == area then
            return xi.mission.id[name:lower()]
        end
    end
end

-- Every event one handler can start: { { id =, needs = { { key =, value =, usual = } }, trades = } }
-- The second result has the ways to change the player without an event, in quiet.
-- how: { kind = 'talk' | 'trade' | 'enter' | 'area' | 'finish' | 'kill' | 'after', name =, zone = }
function exports.search(mission, hints, check, handler, how, entities, maxWays)
    local found   = {}
    local order   = {}
    local quiet   = {}
    local queue   = { {} }
    local head    = 1
    local runs    = 0
    local problem
    entities.order = {}
    for i = 1, #entities do
        entities.order[i] = i
    end

    local own      = logOf(mission)
    local missions = { [mission.missionId or 0] = true }
    if not own or own <= 2 then
        missions[kNone] = true
    else
        -- The mission after this one, for what people say once it is done
        local after
        for _, id in pairs(exports.idsOf(mission.areaId)) do
            if id > mission.missionId and id ~= kNone and (not after or id < after) then
                after = id
            end
        end

        missions[after or mission.missionId] = true
    end

    for id in pairs(hints.missions) do
        missions[id] = true
    end

    -- Runs the handler once: along a path of choices, or with fixed(key) as the answer to every question
    local function once(path, fixed)
        local run    = setmetatable({ path = path, fixed = fixed, answers = {}, trail = {}, started = {}, trades = {}, changes = {}, spawned = {}, times = {}, counts = {}, missions = missions }, runClass)
        local start  = entities[1] or { x = 0, y = 0, z = 0 }
        local player = playerFor(run, mission, hints, how.zone, start)
        local ok, result = withStandIns(run, function()
            if check then
                local args = mission.getCheckArgs and mission:getCheckArgs(player) or {}
                local vars = setmetatable({}, { __index = function(_, name)
                    return mission:getVar(player, name)
                end })

                table.insert(args, vars)
                table.insert(args, setmetatable({}, { __index = function(_, name)
                    return player:getVar(name)
                end }))

                if not check(player, unpack(args)) then
                    return nil
                end
            end

            if type(handler) ~= 'function' then
                return handler
            end

            if how.kind == 'enter' then
                local previous = next(hints.previous) and run:ask('previous', first(0, hints.previous)) or 0
                return handler(player, previous)
            elseif how.kind == 'area' then
                return handler(player, { getTriggerAreaID = function()
                    return how.name
                end })
            elseif how.kind == 'kill' then
                return handler(entityFor(run, how.name, entities), player, { isKiller = true, noKiller = false })
            elseif how.kind == 'finish' then
                return handler(player, how.name, run:ask('option', first(0, hints.numbers)), entityFor(run, 'npc', {}))
            end

            local function quantity(id, wanted)
                local amount = run:ask('tradeqty ' .. id, first(0, wanted and { [wanted] = true } or next(hints.quantities) and hints.quantities or { [1] = true }))
                run.counts[id] = amount
                return amount
            end

            return handler(player, entityFor(run, how.name, entities), setmetatable({}, { __index = function(_, name)
                if name == 'getItem' then
                    return function()
                        return { getWeaponskillPoints = function()
                            return run:ask('tradepoints', { 0, 300 })
                        end }
                    end
                elseif name == 'getItemQty' then
                    return function(_, id)
                        return quantity(id)
                    end
                elseif name == 'hasItemQty' then
                    return function(_, id, wanted)
                        return quantity(id, wanted) >= wanted
                    end
                elseif name == 'getItemCount' then
                    return function()
                        local all = 0
                        for _, amount in pairs(run.counts) do
                            all = all + amount
                        end

                        return math.max(all, 1)
                    end
                end

                return function(_, ...)
                    return run:ask('other trade.' .. name .. ' ' .. tostring((...)), { 0 })
                end
            end }))
        end)

        if not ok then
            problem = tostring(result)
        elseif type(result) == 'number' then
            if result >= 0 then
                table.insert(run.started, { id = result, options = {} })
            end
        elseif type(result) == 'table' then
            if how.kind == 'enter' and type(result[1]) == 'number' then
                if result[1] >= 0 then
                    table.insert(run.started, { id = result[1], options = {} })
                end
            elseif result.type == Action.Type.Event then
                table.insert(run.started, { id = result.id, options = result.options })
            elseif result.type == Action.Type.KeyItem then
                run:change('giveKeyItem', result.id)
            end
        end

        return run
    end

    -- Whether the script would still do the same thing if fixed(key) were true of the player
    local function replayFor(id)
        return function(fixed)
            local run = once({}, fixed)
            for _, event in ipairs(run.started) do
                if event.id == id then
                    return true
                end
            end

            return id == nil and #run.started == 0 and (#run.changes > 0 or #run.spawned > 0)
        end
    end

    while head <= #queue and runs < kMaxRuns do
        local run    = once(queue[head])
        queue[head]  = false
        head         = head + 1
        runs         = runs + 1

        local changes = table.concat(run.changes, ', ')
        if
            #run.started == 0 and
            (changes ~= '' or #run.spawned > 0) and
            not quiet[changes .. tostring(run.answers.npc)]
        then
            quiet[changes .. tostring(run.answers.npc)] = true
            table.insert(quiet, { quiet = true, changes = changes, spawned = run.spawned, needs = needsOf(run), trades = run.trades, replay = replayFor(nil) })
        end

        for _, event in ipairs(run.started) do
            local list = found[event.id or -1]
            if not event.id then
                -- An answer the script has no event for
                list = { seen = { [show(event.options)] = true } }
            elseif not list then
                list = { seen = {} }
                found[event.id] = list
                table.insert(order, event.id)
            end

            local shown  = show(event.options)
            local key    = 'status ' .. tostring(own)
            local status = own and run.answers[key]
            local first  = list.seen[shown]
            if maxWays and first and status and event.id then
                -- The same scene in another state of the mission may lead somewhere else, if the script looks at that
                local same = first.replay(function(asked)
                    if asked == key then
                        return status
                    end

                    return first.known[asked]
                end)

                if not same then
                    shown = shown .. tostring(status)
                end
            end

            if #list < (maxWays or kMaxWays) and not list.seen[shown] then
                list.seen[shown] = { known = run.answers, replay = replayFor(event.id) }
                table.insert(list, { id = event.id, needs = needsOf(run), trades = run.trades, replay = replayFor(event.id) })
            end
        end

        for at = #run.path + 1, #run.trail do
            for choice = 2, run.trail[at].count do
                local path = {}
                for i = 1, at - 1 do
                    path[i] = run.trail[i].choice
                end

                path[at] = choice
                table.insert(queue, path)
            end
        end
    end

    local ways = {}
    for _, id in ipairs(order) do
        for _, way in ipairs(found[id]) do
            table.insert(ways, way)
        end
    end

    return ways, { runs = runs, complete = head > #queue, problem = problem, quiet = quiet }
end

-- Goes through every handler of a mission or quest that can start an event.
-- visit(how, ways, state, section) is called for each. entitiesOf(zone, name) lists the real NPCs of that name.
function exports.each(mission, path, entitiesOf, visit, maxWays)
    local hints = readHints(path, mission)
    for number, section in ipairs(mission.sections) do
        local zones = {}
        for zone in pairs(section) do
            if type(zone) == 'number' and not exports.isLater(zone) then
                table.insert(zones, zone)
            end
        end

        table.sort(zones)
        for _, zone in ipairs(zones) do
            local names = {}
            for name in pairs(section[zone]) do
                table.insert(names, name)
            end

            table.sort(names, function(a, b)
                return tostring(a) < tostring(b)
            end)

            for _, name in ipairs(names) do
                local entry = section[zone][name]
                local function go(kind, what, handler, entities)
                    if handler then
                        local how = { kind = kind, name = what, zone = zone }
                        local ways, state = exports.search(mission, hints, section.check, handler, how, entities or {}, maxWays)
                        visit(how, ways, state, number, section)
                    end
                end

                if name == 'onZoneIn' then
                    go('enter', nil, type(entry) == 'table' and entry[1] or entry)
                elseif name == 'afterZoneIn' then
                    go('after', nil, type(entry) == 'table' and entry[1] or entry)
                elseif name == 'onTriggerAreaEnter' then
                    for area, handler in pairs(entry) do
                        go('area', area, handler)
                    end
                elseif name == 'onEventFinish' then
                    for event, handler in pairs(entry) do
                        -- Smaller numbers are events of their own, and whatever follows them is played after them
                        if event >= 32000 then
                            go('finish', event, handler)
                        end
                    end
                elseif
                    name ~= 'onEventUpdate' and
                    name ~= 'onZoneOut' and
                    name ~= 'onTriggerAreaLeave'
                then
                    if type(entry) == 'function' or (type(entry) == 'table' and entry.type) then
                        go('talk', name, entry, entitiesOf(zone, name))
                    elseif type(entry) == 'table' then
                        go('talk', name, entry.onTrigger, entry.onTrigger and entitiesOf(zone, name))
                        go('trade', name, entry.onTrade, entry.onTrade and entitiesOf(zone, name))
                        go('kill', name, entry.onMobDeath)
                    end
                end
            end
        end
    end
end

return exports
