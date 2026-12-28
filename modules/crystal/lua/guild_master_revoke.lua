-----------------------------------
-- Guild masters for the legacy client: revoke craftsman status the way the legacy events expect.
-----------------------------------
-- Today's guild master events take param 7 as a count of crafts at the common cap rank and param 8 as a mask of
-- the crafts that can NOT be renounced (bit = skill - 48), then let the player pick one guild to renounce. The core
-- script (scripts/globals/hobbies/crafting/guild_master.lua) sends those on every second talk.
--
-- The legacy client's guild master events (at least on patch 20100904_2) work differently, and all nine use the
-- same code:
--   * They ignore param 7. If param 8 is not 0, they play the revoke dialog instead of the normal one then end.
--   * Param 8 is the mask of the OTHER guilds the player is a craftsman at, bit = skill - 49 (bit 0 Carpenters'
--     ... bit 7 Culinarians'). The event lists every guild whose bit is set.
--   * Revoking is all or nothing ("Revoke all other craftsman statuses?"). Confirming ends the event with option
--     999, declining with 0x40000000.
-- So today's mask, which is never 0, made every guild member see the revoke dialog on every second talk, listing
-- the guilds the player is NOT a craftsman at.
--
-- Here the guild master offers the revoke dialog, on every second talk, only to a player at the common cap rank
-- in this guild and at least one other, and option 999 brings each of those other crafts down to the rank below and
-- to at most the common cap.
-----------------------------------
require('modules/module_utils')
require('scripts/globals/hobbies/crafting/guild_master')
-----------------------------------
local m = Module:new('crystal_guild_master_revoke')
-----------------------------------

local revokeOption = 999

-- Trigger event and craft of each guild master with a revoke dialog (not the fishing guild), and the zone dialog
-- line for "Your craftsman status at the [guild] Guild has been revoked." (param 0 = the revoked skill). Those are
-- today's line ids, which the compat dialog map turns into the legacy ones. Today's RENOUNCE_CRAFTSMAN line has no
-- legacy counterpart, so the legacy client never shows it.
local guildMasters =
{
    ['Cheupirudaux' ] = { event =   621, skill = xi.skill.WOODWORKING,  revokedMessage = 7041 }, -- Northern San d'Oria
    ['Ghemp'        ] = { event =   101, skill = xi.skill.SMITHING,     revokedMessage = 6929 }, -- Metalworks
    ['Mevreauche'   ] = { event =   626, skill = xi.skill.SMITHING,     revokedMessage = 7041 }, -- Northern San d'Oria
    ['Reinberta'    ] = { event =   300, skill = xi.skill.GOLDSMITHING, revokedMessage = 7163 }, -- Bastok Markets
    ['Ponono'       ] = { event = 10011, skill = xi.skill.CLOTHCRAFT,   revokedMessage = 7289 }, -- Windurst Woods
    ['Faulpie'      ] = { event =   648, skill = xi.skill.LEATHERCRAFT, revokedMessage = 6863 }, -- Southern San d'Oria
    ['Peshi_Yohnts' ] = { event = 10016, skill = xi.skill.BONECRAFT,    revokedMessage = 7289 }, -- Windurst Woods
    ['Abd-al-Raziq' ] = { event =   120, skill = xi.skill.ALCHEMY,      revokedMessage = 7141 }, -- Bastok Mines
    ['Piketo-Puketo'] = { event = 10013, skill = xi.skill.COOKING,      revokedMessage = 7239 }, -- Windurst Waters
}

local function getCraftsmanRank()
    return math.floor(xi.settings.map.CRAFT_COMMON_CAP / 100)
end

-- One bit per skill the player can have revoked here; 0 if none.
local function getRevokeMask(player, skillId)
    local guildId       = skillId - xi.skill.FISHING
    local craftsmanRank = getCraftsmanRank()

    if
        not xi.crafting.hasJoinedGuild(player, guildId) or
        player:getSkillRank(skillId) < craftsmanRank
    then
        return 0
    end

    local mask = 0

    for otherSkill = xi.skill.WOODWORKING, xi.skill.COOKING do
        if
            otherSkill ~= skillId and
            player:getSkillRank(otherSkill) >= craftsmanRank
        then
            mask = bit.bor(mask, bit.lshift(1, otherSkill - xi.skill.WOODWORKING))
        end
    end

    return mask
end

m:addOverride('xi.crafting.guildMasterOnTrigger', function(player, npc)
    local guildMaster = guildMasters[npc:getName()]
    local revokeMask  = guildMaster and getRevokeMask(player, guildMaster.skill) or 0

    -- The revoke dialog ends the event, so it alternates with the normal one (test items, the expert quest).
    if
        revokeMask ~= 0 and
        player:getLocalVar('skipRevokeDialog') == 0
    then
        player:setLocalVar('skipRevokeDialog', 1)
        player:startEvent(guildMaster.event, 0, 0, 0, 0, 0, 0, 0, revokeMask)

        return
    end

    player:setLocalVar('skipRevokeDialog', 0)

    -- The core sends today's renounce params unless this var is set, and the legacy event would read them as a list
    -- of guilds to revoke. The core clears it again.
    player:setLocalVar('skipRenounceDialog', 1)
    super(player, npc)
end)

m:addOverride('xi.crafting.guildMasterOnEventFinish', function(player, csid, option, npc)
    local guildMaster = guildMasters[npc:getName()]

    if
        guildMaster and
        csid == guildMaster.event and
        option == revokeOption
    then
        local revokeMask     = getRevokeMask(player, guildMaster.skill)
        local journeymanRank = getCraftsmanRank() - 1
        local skillCap       = xi.settings.map.CRAFT_COMMON_CAP

        for otherSkill = xi.skill.WOODWORKING, xi.skill.COOKING do
            local craftBit = otherSkill - xi.skill.WOODWORKING

            if utils.mask.getBit(revokeMask, craftBit) then
                player:setSkillRank(otherSkill, journeymanRank)
                player:setSkillLevel(otherSkill, math.min(player:getCharSkillLevel(otherSkill), skillCap))
                player:messageSpecial(guildMaster.revokedMessage, craftBit)
            end
        end
    end

    -- Option 999 means nothing to the core, which still runs its Records of Eminence check.
    super(player, csid, option, npc)
end)

return m
