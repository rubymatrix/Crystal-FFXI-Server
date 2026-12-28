-----------------------------------
-- Runic Portal (Aht Urhgan Whitegate): destination menu, for clients up to 20100904_2
-- Their event 101 takes one flag per staging point in p1-p6 (Azouph, Dvucca, Mamool Ja, Halvung, Ilrusi, Nyzul),
-- shows a destination when its flag is 1, and returns it as option 1-6 (0 for "I've changed my mind"). It has no
-- payment step: in 2010 the portal takes a Runic Portal Use Permit, which Imperial Standing buys from Sharin-Garin.
-- The core sends a later client's params (p1 = the portal bitmask, p2-p6 = mercenary rank, Imperial Standing, captain,
-- Astral Candescence and permit), so the menu showed destinations by the wrong flags. It also reads options 1-6 as the
-- Captain's free trip, so nobody else could travel.
-- Here a player with the permit, or the Captain Wildcat Badge (free, as in the core), gets the 2010 flags, and the
-- permit is used up on travel. Without either, the portal turns the player away with the 2010 line.
-- Assault orders (events 120-125, the same in both clients) and newer clients keep the core's behavior.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_aht_urhgan_whitegate_runic_portal')

local ID = zones[xi.zone.AHT_URHGAN_WHITEGATE]

local legacyClient      = '20100904_2'
local authorizedMessage = ID.text.RUNIC_PORTAL + 1 -- Confirming <key item>... You are authorized to use the runic portal.

-- Menu option -> destination, in the 2010 menu's order. Option n is bit n of the runic portal mask.
local destinations =
{
    [1] = xi.teleport.id.AZOUPH_SP,
    [2] = xi.teleport.id.DVUCCA_SP,
    [3] = xi.teleport.id.MAMOOL_SP,
    [4] = xi.teleport.id.HALVUNG_SP,
    [5] = xi.teleport.id.ILRUSI_SP,
    [6] = xi.teleport.id.NYZUL_SP,
}

-- 1 if the player opened the path from staging point n, else 0
local function portalFlag(player, n)
    local runicPortals = player:getTeleport(xi.teleport.type.RUNIC_PORTAL)

    return bit.band(bit.rshift(runicPortals, n), 1)
end

m:addOverride('xi.zones.Aht_Urhgan_Whitegate.npcs.Runic_Portal.onTrigger', function(player, npc)
    if
        player:isClientVersionAfter(legacyClient) or
        xi.assault.hasOrders(player)
    then
        return super(player, npc)
    end

    local authorization = nil
    if player:hasKeyItem(xi.keyItem.CAPTAIN_WILDCAT_BADGE) then
        authorization = xi.keyItem.CAPTAIN_WILDCAT_BADGE
    elseif player:hasKeyItem(xi.keyItem.RUNIC_PORTAL_USE_PERMIT) then
        authorization = xi.keyItem.RUNIC_PORTAL_USE_PERMIT
    end

    if authorization == nil then
        player:messageSpecial(ID.text.RUNIC_PORTAL) -- You cannot use the runic portal without the Empire's authorization.
        return
    end

    player:messageSpecial(authorizedMessage, authorization)
    player:startEvent(101, 0,
        portalFlag(player, 1), portalFlag(player, 2), portalFlag(player, 3),
        portalFlag(player, 4), portalFlag(player, 5), portalFlag(player, 6), 0)
end)

m:addOverride('xi.zones.Aht_Urhgan_Whitegate.npcs.Runic_Portal.onEventFinish', function(player, csid, option, npc)
    if
        player:isClientVersionAfter(legacyClient) or
        csid ~= 101
    then
        return super(player, csid, option, npc)
    end

    local destination = destinations[option]
    if
        destination == nil or
        portalFlag(player, option) == 0
    then
        return
    end

    if not player:hasKeyItem(xi.keyItem.CAPTAIN_WILDCAT_BADGE) then
        if not player:hasKeyItem(xi.keyItem.RUNIC_PORTAL_USE_PERMIT) then
            return
        end

        player:delKeyItem(xi.keyItem.RUNIC_PORTAL_USE_PERMIT)
    end

    xi.teleport.to(player, destination)
end)

return m
