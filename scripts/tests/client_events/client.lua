-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- A headless 2010 PS2 client for tests.
--
-- The server's packets are translated as for a real 2010 client, then played by the event tester
-- (tools/event-tester in ffxi-ps2-main), which runs the client's own event scripts. Whatever the
-- client answers goes back through the same translation. Nothing here knows how an event should go:
-- a test only says who to talk to and what the player picks.
--
-- ET_LIBRARY, ET_INSTALL and ET_OPS override where the tester and the client's files are.
-- ET_RESULTS names a file that gets one line of JSON for every event played.
-----------------------------------
local ffi = require('ffi')

ffi.cdef([[
    typedef struct ET_TRADE
    {
        uint8_t  head[4];
        uint32_t UniqueNo;
        uint32_t ItemNumTbl[10];
        uint8_t  PropertyItemIndexTbl[10];
        uint16_t ActIndex;
        uint8_t  ItemNum;
        uint8_t  padding[3];
    } ET_TRADE;
    typedef struct EventTester EventTester;
    EventTester* et_open(const char* install, const char* ops);
    void         et_close(EventTester* h);
    void         et_player(EventTester* h, uint32_t uid, uint16_t index, int32_t sex, int32_t nation);
    void         et_receive(EventTester* h, const char* p, int32_t len);
    int32_t      et_run(EventTester* h);
    int32_t      et_send(EventTester* h, uint8_t* to, int32_t room);
    void         et_pick(EventTester* h, int32_t number);
    void         et_number(EventTester* h, int32_t number);
    void         et_text(EventTester* h, const char* word);
    int32_t      et_busy(EventTester* h);
    void         et_lock(EventTester* h);
    int32_t      et_report(EventTester* h, uint8_t* to, int32_t room);
    int32_t      et_reachable(EventTester* h, uint16_t zone, uint16_t event);
    int32_t      et_save(EventTester* h, const char* path, const char* head);
]])

local kRoot    = '../../'
local kLibrary = os.getenv('ET_LIBRARY') or kRoot .. 'tools/event-tester/target/release/event_tester.dll'
local kInstall = os.getenv('ET_INSTALL') or kRoot .. 'retail/install/image/ffxi'
local kOps     = os.getenv('ET_OPS') or kRoot .. 'tools/event_ops.json'
local kResults = os.getenv('ET_RESULTS')

local kStatus =
{
    IDLE       = 0,
    SENDING    = 1,
    QUESTION   = 2,
    NUMBER     = 3,
    TEXT       = 4,
    SERVER     = 5,
    ENDED      = 6,
    FAILED     = 7,
    UNMODELLED = 8,
}

-- Seconds of server time a waiting client is given before the reply counts as missing.
local kPatience  = 5
-- More exchanges than any event needs. Reaching it means the two sides talk in circles.
local kMaxRounds = 2000
local kRoom      = 1024 * 1024
-- What a filter returns to hold a packet back
local kHeld      = false

local library
local handle
local buffer

local function open()
    if not handle then
        library = ffi.load(kLibrary)
        handle  = library.et_open(kInstall, kOps)
        assert(handle ~= nil, 'the event tester could not read the 2010 client')
        buffer = ffi.new('uint8_t[?]', kRoom)
    end

    return handle
end

local function typeOf(bytes)
    return bytes:byte(1) + bytes:byte(2) % 2 * 256
end

---@class Client2010
local clientClass = {}
clientClass.__index = clientClass

local exports = { SKIP = 0x40000000 }

-- Gives a test player a 2010 client. The client knows nothing until the next zone change.
-- filter(type, bytes, fromClient) can hold back a packet by returning false: used to prove that the tester notices.
function exports.new(player, filter)
    open()
    player.packets:useClient('PS2', '20100904_2')
    player.packets:clear()
    library.et_player(handle, player:getID(), player:getTargID(), player:getGender(), player:getNation())
    return setmetatable({ player = player, filter = filter, counted = 0, lost = {} }, clientClass)
end

-- Whether the server's list of the 2010 client's events has this one
function exports.has(zone, event)
    if not exports.events then
        exports.events   = {}
        local file = assert(io.open('res/compatibility/20100904_2/events.bin', 'rb'))
        local data = file:read('*a')
        file:close()
        local function u16(at)
            local low, high = data:byte(at + 1, at + 2)
            return low + high * 256
        end

        local at = 12
        for _ = 1, u16(8) do
            local list = {}
            for i = 0, u16(at + 2) - 1 do
                list[u16(at + 6 + i * 2)] = true
            end

            exports.events[u16(at)] = list
            at                = at + 6 + u16(at + 2) * 2
        end
    end

    return exports.events[zone] ~= nil and exports.events[zone][event] == true
end

function clientClass:report()
    local size = library.et_report(handle, buffer, kRoom)
    assert(size <= kRoom, 'event report too large')
    return assert(loadstring(ffi.string(buffer, size)))()
end

-- Hands over what the server sent. Returns whether there was anything.
function clientClass:receive()
    local packets, lost, leaving = self.player.packets:takeTranslated()
    for _, event in ipairs(lost) do
        table.insert(self.lost, event)
    end

    for _, bytes in ipairs(packets) do
        local id = typeOf(bytes)
        local verdict = self.filter and self.filter(id, bytes, false)
        -- A filter may drop a packet (false) or put another in its place
        if verdict ~= kHeld then
            bytes = type(verdict) == 'string' and verdict or bytes
            library.et_receive(handle, bytes, #bytes)
            if id == 0x00A then
                -- The client is ready for the zone's packets
                self.player.packets:sendRaw(string.char(0x0C, 0x06, 0, 0) .. string.rep('\0', 8))
            end
        end
    end

    if leaving or self.player:isPendingZone() then
        xi.test.world:tick()
        self.player:tick()
        return true
    end

    return #packets > 0
end

-- Lets both sides talk until the player has to do something, the event ends or a reply is missing.
function clientClass:advance()
    local waited = 0
    for _ = 1, kMaxRounds do
        local got    = self:receive()
        local status = library.et_run(handle)
        if status == kStatus.SENDING then
            local size = library.et_send(handle, buffer, kRoom)
            local bytes = ffi.string(buffer, size)
            if not self.filter or self.filter(typeOf(bytes), bytes, true) ~= kHeld then
                self.player.packets:sendRaw(bytes)
            end
        elseif status == kStatus.SERVER then
            if not got then
                waited = waited + 1
                if waited > kPatience then
                    return status
                end

                xi.test.world:skipTime(1)
                xi.test.world:tick()
                -- New instances are made ready by the time server
                xi.test.world:tick(xi.tick.TIME)
            end
        elseif status ~= kStatus.IDLE or not got then
            return status
        end
    end

    error('client and server never stop talking')
end

local function listed(places)
    return type(places) == 'table' and table.concat(places, ', ') or tostring(places)
end

-- How many questions the player goes through every choice in turn
local kPatience = 40

-- Plays the open event, and any that follows at once, to the end. answers are used in order: a choice's number, SKIP,
-- a number or a word. Past the end of the list the choice taken least so far in that menu is
-- taken (some menus only let go once every topic was read), or the window closed if answers.close is set.
-- Returns { ok, why, events, asked }. ok is only true when the client is back in control and the server agrees.
function clientClass:play(answers)
    answers       = answers or {}
    local run     = { ok = false, events = {}, asked = {} }
    local function finish(ok, why)
        run.ok  = ok
        run.why = why
        run.report = self:report()
        if kResults then
            local names = {}
            for _, event in ipairs(run.events) do
                table.insert(names, tostring(event))
            end

            local line = string.format('{"ok":%s,"why":%q,"zone":%d,"events":[%s],"label":%q}', tostring(ok), why or '', self.player:getZoneID(), table.concat(names, ','), self.label or '')
            library.et_save(handle, kResults, line)
        end

        return run
    end

    local taken = {}
    local luck  = 1
    for _ = 1, 500 do
        local status = self:advance()
        local report = self:report()
        while self.counted < #report.started do
            self.counted = self.counted + 1
            table.insert(run.events, report.started[self.counted])
        end

        local answer = answers[#run.asked + 1]
        if status == kStatus.QUESTION then
            local numbers = {}
            for _, choice in ipairs(report.question.choices) do
                table.insert(numbers, choice.number)
            end

            local menu = table.concat(numbers, ' ')
            if not answer then
                answer = answers.close and exports.SKIP or numbers[1]
                for _, number in ipairs(answers.close and {} or numbers) do
                    if
                        (taken[menu .. ':' .. number] or 0) < (taken[menu .. ':' .. answer] or 0)
                    then
                        answer = number
                    end
                end

                -- Two menus that lead to each other can keep that in step for good, so a long talk goes on at random
                if #run.asked >= kPatience and not answers.close then
                    luck   = (luck * 1103515245 + 12345) % 2147483648
                    answer = numbers[math.floor(luck / 65536) % #numbers + 1]
                end
            end

            taken[menu .. ':' .. answer] = (taken[menu .. ':' .. answer] or 0) + 1
            table.insert(run.asked, { choices = numbers, answer = answer })
            library.et_pick(handle, answer)
        elseif status == kStatus.NUMBER then
            table.insert(run.asked, { number = true, answer = answer or 0 })
            library.et_number(handle, answer or 0)
        elseif status == kStatus.TEXT then
            table.insert(run.asked, { word = true, answer = answer or '' })
            library.et_text(handle, answer or '')
        elseif status == kStatus.ENDED then
            run.result = report.result
        elseif status == kStatus.SERVER then
            return finish(false, 'no reply from the server: the client waits for ' .. listed(report.waiting_for))
        elseif status == kStatus.FAILED or status == kStatus.UNMODELLED then
            return finish(false, (status == kStatus.UNMODELLED and 'not modelled: ' or '') .. report.trouble)
        else
            if #self.lost > 0 then
                local lost = table.concat(self.lost, ', ')
                local known = exports.has(self.player:getZoneID(), self.lost[#self.lost])
                self.lost  = {}
                if known then
                    return finish(false, 'the server has no 2010 number for the NPC of event ' .. lost)
                end

                return finish(false, 'the 2010 client has no event ' .. lost)
            end

            local inEvent, why = pcall(function()
                self.player.events:expectNotInEvent()
            end)

            if not inEvent then
                return finish(false, 'the client is done but the server is not: ' .. tostring(why))
            elseif library.et_busy(handle) ~= 0 then
                return finish(false, 'the controls stay locked: no event and no release came')
            end

            return finish(true)
        end
    end

    return finish(false, 'more than 500 questions')
end

-- Gets the player out of an event that hangs, as logging out and in again would
function clientClass:recover()
    local player = self.player
    if player:isInEvent() then
        player:release()
    end

    player.packets:clear()
    library.et_player(handle, player:getID(), player:getTargID(), player:getGender(), player:getNation())
    self.counted = 0
    self.lost    = {}
end

-- The player's own Mog House in that town
function clientClass:enterMogHouse(zone, answers)
    self.player:gotoMogHouse(zone)
    return self:play(answers)
end

function clientClass:enter(zone, pos, answers)
    if pos then
        -- The way a script sends a player somewhere: the position is known before the zone's own scripts run
        self.player:setPos(pos.x, pos.y, pos.z, 0, zone)
    else
        self.player:gotoZone(zone)
    end

    return self:play(answers)
end

-- Runs anything on the server that may start an event, then plays it.
function clientClass:after(act, answers)
    act(self.player)
    return self:play(answers)
end

function clientClass:walk(npc, place)
    self.player.entities:moveTo(npc)
    if place then
        self.player:setPos(place.x, place.y, place.z)
    end

    self:receive()
end

-- Walks to an NPC and talks to it. place, if given, is where to stand instead of right at the NPC.
function clientClass:talk(npc, answers, place)
    self:walk(npc, place)
    library.et_lock(handle)
    self.player.actions:trigger(self.player.entities:get(npc))
    return self:play(answers)
end

-- Trades items the player holds: an item, or { item, count }. Copies that do not stack come out of slots of their own.
function clientClass:trade(npc, items, answers, place)
    self:walk(npc, place)
    local entity = self.player.entities:get(npc)
    local packet = ffi.new('ET_TRADE')
    local used   = {}
    packet.UniqueNo = entity:getID()
    packet.ActIndex = entity:getTargID()
    for _, item in ipairs(items) do
        local id, left = item, 1
        if type(item) == 'table' then
            id, left = item[1], item[2] or 1
        end

        if id == xi.item.GIL then
            packet.ItemNumTbl[packet.ItemNum] = left
            packet.ItemNum = packet.ItemNum + 1
            left = 0
        end

        for slot = 1, 80 do
            local held = left > 0 and not used[slot] and self.player:getStorageItem(xi.inv.INVENTORY, slot, 255)
            if held and held:getID() == id then
                if packet.ItemNum >= 8 then
                    error('too many items for one trade')
                end

                local count = math.min(left, held:getQuantity())
                used[slot]  = true
                left        = left - count
                packet.ItemNumTbl[packet.ItemNum]           = count
                packet.PropertyItemIndexTbl[packet.ItemNum] = slot
                packet.ItemNum = packet.ItemNum + 1
            end
        end

        if left > 0 then
            error('the player does not hold item ' .. id)
        end
    end

    -- Unlike a talk, a trade leaves the controls free until the server answers
    self.player.packets:send(0x036, packet, ffi.sizeof(packet))
    return self:play(answers)
end

-- Tries every way through an event. start() must bring a fresh player to it, play it with the given answers and return
-- the run; check(run), if given, looks at the server afterwards. Returns every run; complete tells whether limit cut it.
function exports.everyWay(start, check, limit)
    limit      = limit or 60
    local todo = { {} }
    local runs = {}
    while #todo > 0 and #runs < limit do
        local answers = table.remove(todo)
        local run     = start(answers)
        run.answers   = answers
        if check then
            check(run)
        end

        table.insert(runs, run)
        for i = #answers + 1, #run.asked do
            local asked = run.asked[i]
            if asked.choices then
                local options = { exports.SKIP }
                for _, number in ipairs(asked.choices) do
                    table.insert(options, number)
                end

                for _, option in ipairs(options) do
                    if option ~= asked.answer then
                        local path = {}
                        for k = 1, i - 1 do
                            path[k] = run.asked[k].answer
                        end

                        path[i] = option
                        table.insert(todo, path)
                    end
                end
            end
        end
    end

    return runs, #todo == 0
end

return exports
