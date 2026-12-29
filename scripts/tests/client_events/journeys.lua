-----------------------------------
-- Copyright (c) 2026 Project Crystal Dev Team
-----------------------------------
-- Each storyline from start to finish with one character and the 2010 client
local journey = require('scripts/tests/client_events/journey')

describe('Storylines in the 2010 client', function()
    local log = xi.mission.log_id
    local list =
    {
        { name = 'sandoria', folder = 'missions/sandoria', area = log.SANDORIA, nation = xi.nation.SANDORIA, guard = { name = 'Ambrotien', zone = xi.zone.SOUTHERN_SAN_DORIA } },
        { name = 'bastok',   folder = 'missions/bastok',   area = log.BASTOK,   nation = xi.nation.BASTOK,   guard = { name = 'Rashid', zone = xi.zone.BASTOK_MINES } },
        { name = 'windurst', folder = 'missions/windurst', area = log.WINDURST, nation = xi.nation.WINDURST, guard = { name = 'Rakoh_Buuma', zone = xi.zone.WINDURST_WOODS } },
        { name = 'zilart',   folder = 'missions/rotz',     area = log.ZILART },
        { name = 'promathia', folder = 'missions/cop',     area = log.COP },
        { name = 'ahturhgan', folder = 'missions/toau',    area = log.TOAU },
    }

    -- ET_STORIES: names of the only ones to play
    local only = os.getenv('ET_STORIES')
    for _, story in ipairs(list) do
        if only and not only:find(story.name, 1, true) then
            goto skip_to_next
        end

        it(story.name, function()
            journey.play(story)
        end)

        ::skip_to_next::
    end
end)
