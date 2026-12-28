-----------------------------------
-- Sagheera: Cosmo-Cleanse restock time, for clients up to 20100904_2
-- Their event 310 sells Cosmo-Cleanse itself. It is out of stock while p4 + 259200 > p5, and shows p4 + 259200 as
-- the next shipment, in seconds since the Vana'diel epoch (the Mog Locker lease uses the same clock). The core sends a
-- later client's encoding: p5 = 1, p4 = 0x80000001 when ready, else the ready time 2 hours late. Purchases worked, but
-- the next shipment showed 74 hours late. Here p5 is now and p4 is the ready time less the 72 hours the client adds.
-- The other params are the core's: p3 = gil (the client wants 15000), p6 = 1 if the player already has one.
-- Newer clients keep the core's params.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('crystal_port_jeuno_sagheera')

local clientWait = 259200 -- 72 hours, added to p4 by the 2010 event

-- Seconds since the Vana'diel epoch when Cosmo-Cleanse is back in stock, 0 if it is in stock now
local function getRestockTime(player)
    local lastUse = player:getCharVar('Cosmo_Cleanse_TIME')
    if lastUse == 0 then
        return 0
    end

    local wait  = player:hasKeyItem(xi.keyItem.RHAPSODY_IN_MAUVE) and 3600 or 72000 -- same as the core
    local ready = lastUse + wait
    if ready <= GetSystemTime() then
        return 0
    end

    return ready - xi.time.VANADIEL_EPOCH
end

m:addOverride('xi.zones.Port_Jeuno.npcs.Sagheera.onTrigger', function(player, npc)
    if
        player:isClientVersionAfter('20100904_2') or
        player:getCurrentMission(xi.mission.log_id.COP) < xi.mission.id.cop.GARDEN_OF_ANTIQUITY
    then
        return super(player, npc)
    end

    -- Menu bits as the core sends them
    local storedABCs   = player:getCurrency('ancient_beastcoin')
    local interactions = player:getCharVar('SagheeraInteractions')
    local menu         = 0

    menu = utils.mask.setBit(menu, 0, not utils.mask.getBit(interactions, 0))
    menu = utils.mask.setBit(menu, 1, not utils.mask.getBit(interactions, 1))
    menu = utils.mask.setBit(menu, 2, storedABCs > 0)
    menu = utils.mask.setBit(menu, 3, not utils.mask.getBit(interactions, 2))
    menu = utils.mask.setBit(menu, 10, true)
    menu = utils.mask.setBit(menu, 11, true)
    menu = utils.mask.setBit(menu, 13, player:hasKeyItem(xi.keyItem.RHAPSODY_IN_MAUVE))

    -- Upgrade waiting: p1 = its combination, p2 = the same while it is not ready yet
    local afUpgrade  = player:getCharVar('AFupgrade')
    local afNotReady = 0
    if afUpgrade > 0 and player:getCharVar('AFupgradeDay') > GetSystemTime() then
        afNotReady = afUpgrade
    end

    local hasCosmoCleanse = player:hasKeyItem(xi.keyItem.COSMO_CLEANSE) and 1 or 0
    local restockTime     = getRestockTime(player)
    local shownRestock    = 0
    if hasCosmoCleanse == 0 and restockTime > 0 then
        shownRestock = restockTime - clientWait
    end

    local now = GetSystemTime() - xi.time.VANADIEL_EPOCH

    player:startEvent(310, menu, afUpgrade, afNotReady, player:getGil(), shownRestock, now, hasCosmoCleanse, storedABCs, 501)
end)
