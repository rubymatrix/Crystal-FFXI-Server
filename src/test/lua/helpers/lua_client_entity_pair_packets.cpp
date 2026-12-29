/*
===========================================================================

  Copyright (c) 2025 LandSandBoat Dev Teams

  This program is free software: you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation, either version 3 of the License, or
  (at your option) any later version.

  This program is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with this program.  If not, see http://www.gnu.org/licenses/

===========================================================================
*/

#include "lua/helpers/lua_client_entity_pair_packets.h"

#include "ai/ai_container.h"
#include "common/logging.h"
#include "enums/packet_s2c.h"
#include "lua/lua_client_entity_pair.h"
#include "lua/lua_simulation.h"
#include "lua/sol_bindings.h"
#include "map/compatibility/client.h"
#include "map/compatibility/cutscene.h"
#include "map/compatibility/guards.h"
#include "map/compatibility/profile.h"
#include "map/map_engine.h"
#include "map/map_networking.h"
#include "map/packets/c2s/0x00a_login.h"
#include "map/packets/s2c/0x028_battle2.h"
#include "map/packets/s2c/0x083_guild_buylist.h"
#include "packets/c2s/0x011_zone_transition.h"
#include "test_char.h"
#include "test_common.h"
#include "utils/charutils.h"
#include "utils/zoneutils.h"

#include <algorithm>
#include <array>
#include <cstring>
#include <limits>

namespace
{

// The event a packet starts, 0 for none
auto startedEvent(const CBasicPacket& packet) -> uint16
{
    switch (packet.ref<uint16>(0) & 0x1FF)
    {
        case 0x00A:
            return packet.ref<uint16>(0x62) != 0 ? packet.ref<uint16>(0x64) : 0;
        case 0x032:
        case 0x033:
            return packet.ref<uint16>(0x0C);
        case 0x034:
            return packet.ref<uint16>(0x2C);
        default:
            return 0;
    }
}

} // namespace

CLuaClientEntityPairPackets::CLuaClientEntityPairPackets(CLuaClientEntityPair* parent)
: parent_(parent)
{
}

auto CLuaClientEntityPairPackets::createPacket(PacketC2S packetType) -> std::unique_ptr<CBasicPacket>
{
    auto packet = std::make_unique<CBasicPacket>();
    packet->setType(static_cast<uint16_t>(packetType));
    packet->setSequence(sequenceNum_++);

    return packet;
}

void CLuaClientEntityPairPackets::sendBasicPacket(CBasicPacket& packet) const
{
    DebugTestFmt("C2S 0x{:03X} {}", packet.getType(), magic_enum::enum_name(static_cast<PacketC2S>(packet.getType())));
    dispatch(packet);
}

// Handles a packet already in today's layout. An older client's session gets the same hooks around it as in the map
// server (MapNetworking::parse), so what it is sent ahead of a cutscene is tested too.
void CLuaClientEntityPairPackets::dispatch(CBasicPacket& packet) const
{
    const auto testChar   = parent_->testChar();
    auto*      session    = testChar->session();
    auto*      PChar      = testChar->entity();
    const bool translated = session->client.translated();
    if (translated)
    {
        compatibility::guards::beforeDispatch(session, PChar, packet);
        compatibility::cutscene::beforeDispatch(session, PChar, packet);
    }

    const size_t queued = PChar->getPacketList().size();
    parent_->engine()->networking().packetSystem().dispatch(packet.getType(), session, PChar, packet);

    if (translated)
    {
        compatibility::guards::afterDispatch(session, PChar, packet, queued, false);
        compatibility::cutscene::afterDispatch(session, PChar, queued);
    }
}

/************************************************************************
 *  Function: send()
 *  Purpose : Send a packet from FFI cdata
 *  Example : packets:send(0x1A, ffiPacket, ffi.sizeof(ffiPacket))
 *  Notes   : Takes packet ID, FFI struct pointer, and struct size
 ************************************************************************/

void CLuaClientEntityPairPackets::send(const PacketC2S packetId, const sol::object& ffiData, const size_t ffiSize)
{
    // Get the raw pointer from FFI cdata using lua_topointer
    lua_State* L        = ffiData.lua_state();
    std::ignore         = ffiData.push();
    const void* rawData = lua_topointer(L, -1);
    lua_pop(L, 1);

    if (!rawData)
    {
        TestError("send: Failed to extract pointer from FFI cdata");
        return;
    }

    const size_t packetSize = ffiSize;
    const auto   packet     = std::make_unique<CBasicPacket>();
    packet->setType(static_cast<uint16_t>(packetId));
    packet->setSize(packetSize);
    packet->setSequence(sequenceNum_++);

    // Copy packet data from FFI struct to CBasicPacket
    // FFI struct has GP_CLI_HEADER (4 bytes) then actual data
    // CBasicPacket header (4 bytes) is set by setType/setSize/setSequence
    // Copy the actual data (skipping the FFI header) into CBasicPacket starting at byte 4
    const auto srcData = static_cast<const uint8_t*>(rawData);
    for (size_t i = 4; i < packetSize; ++i)
    {
        packet->ref<uint8_t>(i) = srcData[i]; // Copy from FFI byte 4+ to packet byte 4+
    }

    sendBasicPacket(*packet);
}

/************************************************************************
 *  Function: sendZonePackets()
 *  Purpose : Send packets for zone transition
 *  Example : packets:sendZonePackets()
 *  Notes   : Handles the zone-in packet sequence
 ************************************************************************/

void CLuaClientEntityPairPackets::sendZonePackets()
{
    const auto testChar = parent_->testChar();

    // IMPORTANT: Both TestChar and CLuaClientEntityPair wrapper need to be updated
    // TestChar holds the actual CCharEntity, while parent_ is the Lua wrapper
    // that also needs its internal pointer updated to the newly loaded entity
    testChar->setBlowfish(BLOWFISH_PENDING_ZONE);
    testChar->setEntity(charutils::LoadChar(testChar->charId()));
    zoneutils::EnsureZoneLoaded(parent_->engine()->scheduler(), parent_->engine()->config(), testChar->entity()->loc.destination);
    parent_->setEntity(testChar->entity());

    // Send LOGIN packet to begin zone-in sequence
    const auto loginPacket = createPacket<GP_CLI_COMMAND_LOGIN>();
    auto*      login       = loginPacket->as<GP_CLI_COMMAND_LOGIN>();
    login->UniqueNo        = testChar->charId();
    sendBasicPacket(*loginPacket);

    // Send ZONE_TRANSITION packet to complete zone-in sequence
    const auto transitionPacket = createPacket<GP_CLI_COMMAND_ZONE_TRANSITION>();
    auto*      transition       = transitionPacket->as<GP_CLI_COMMAND_ZONE_TRANSITION>();
    transition->unknown00       = 2;
    transition->unknown01       = 0;
    sendBasicPacket(*transitionPacket);

    // Execute AfterZoneIn logic
    parent_->simulation()->skipTime(4);
    testChar->entity()->PAI->checkQueueImmediately();
}

/************************************************************************
 *  Function: parseIncoming()
 *  Purpose : Process incoming packets from the server
 *  Example : packets:parseIncoming()
 *  Notes   : Currently handles zone change requests
 ************************************************************************/

void CLuaClientEntityPairPackets::parseIncoming()
{
    const auto testChar        = parent_->testChar();
    bool       foundZonePacket = false;

    for (auto&& packet : testChar->entity()->getPacketList())
    {
        switch (packet->getType())
        {
            case 0x0B: // CServerIPPacket: request from server to change zone
            {
                foundZonePacket = true;
                break;
            }
            default:
                break;
        }
    }

    if (foundZonePacket)
    {
        DebugTest("Server requesting zone change");
        sendZonePackets();
    }
}

/************************************************************************
 *  Function: getIncoming()
 *  Purpose : Get all incoming packets as a Lua table
 *  Example : local packets = packets:getIncoming()
 *  Notes   : Returns table with packet info and data
 ************************************************************************/

auto CLuaClientEntityPairPackets::getIncoming() const -> sol::table
{
    const auto testChar = parent_->testChar();
    auto       table    = lua.create_table();
    auto       idx      = 1;

    for (auto&& packet : testChar->entity()->getPacketList())
    {
        auto packetTable = lua.create_table();

        packetTable["type"]     = packet->getType();
        packetTable["size"]     = packet->getSize();
        packetTable["sequence"] = packet->getSequence();

        // Create a table of bytes for the packet data
        auto dataTable = lua.create_table();
        for (size_t i = 0; i < packet->getSize(); ++i)
        {
            dataTable[i] = packet->ref<uint8_t>(i);
        }

        packetTable["data"] = dataTable;

        table[idx++] = packetTable;
    }

    return table;
}

/************************************************************************
 *  Function: actionPackets()
 *  Purpose : Get all BATTLE2 (0x028) packets unpacked into Lua tables
 *  Example : local actions = packets:actionPackets()
 *  Notes   : Filters for type 0x028 and unpacks using GP_SERV_COMMAND_BATTLE2::unpack
 ************************************************************************/

auto CLuaClientEntityPairPackets::actionPackets() const -> sol::table
{
    const auto testChar = parent_->testChar();
    auto       table    = lua.create_table();
    auto       idx      = 1;

    for (auto&& pkt : testChar->entity()->getPacketList())
    {
        if (pkt->getType() == static_cast<uint16_t>(PacketS2C::GP_SERV_COMMAND_BATTLE2))
        {
            auto* packet = reinterpret_cast<GP_SERV_COMMAND_BATTLE2*>(pkt.get());
            table[idx++] = packet->unpack();
        }
    }

    return table;
}

/************************************************************************
 *  Function: guildList()
 *  Purpose : Decode a received guild buy/sell list packet into { [itemNo] = { count, max, price } }
 ************************************************************************/

auto CLuaClientEntityPairPackets::guildList(uint16 packetId) const -> sol::table
{
    const auto testChar = parent_->testChar();
    auto       table    = lua.create_table();

    for (auto&& pkt : testChar->entity()->getPacketList())
    {
        if (pkt->getType() != packetId)
        {
            continue;
        }

        const auto& body = pkt->ref<GP_SERV_COMMAND_GUILD_BUYLIST::PacketData>(sizeof(GP_SERV_HEADER));
        for (uint8 i = 0; i < body.Count; ++i)
        {
            const auto& item = body.List[i];

            auto row     = lua.create_table();
            row["count"] = item.Count;
            row["max"]   = item.Max;
            row["price"] = item.Price;

            table[item.ItemNo] = row;
        }
    }

    return table;
}

/************************************************************************
 *  Function: clear()
 *  Purpose : Clear all packets from the player's packet list
 *  Example : packets:clear()
 *  Notes   : Used to clean up packets between tests
 ************************************************************************/

void CLuaClientEntityPairPackets::clear() const
{
    const auto testChar = parent_->testChar();
    testChar->entity()->clearPacketList();
}

/************************************************************************
 *  Function: useClient()
 *  Purpose : Give the player's session an older client, as its login would
 *  Example : packets:useClient('PS2', '20100904_2')
 *  Notes   : Packets are translated by takeTranslated() and sendRaw()
 ************************************************************************/

void CLuaClientEntityPairPackets::useClient(const std::string& platform, const std::string& version) const
{
    std::array<uint8, 4> tag{};
    std::copy_n(platform.begin(), std::min(platform.size(), tag.size()), tag.begin());

    auto* session   = parent_->testChar()->session();
    session->client = compatibility::identify(tag.data(), 0, version, std::numeric_limits<uint32>::max());
    if (!session->client.translated())
    {
        TestError("useClient: no translation profile for {}", session->client.describe());
    }
}

/************************************************************************
 *  Function: takeTranslated()
 *  Purpose : Take every waiting packet the way the player's client would receive it
 *  Example : local packets, lostEvents, leaving = player.packets:takeTranslated()
 *  Notes   : Packets are raw strings in order, without those the client has no handler for, as in the map server.
 *            Lost events are the numbers of events the server started that the translation took out.
 *            Stops at a zone change, which stays queued for tick() to follow; leaving is then true.
 ************************************************************************/

auto CLuaClientEntityPairPackets::takeTranslated() const -> std::tuple<sol::table, sol::table, bool>
{
    const auto testChar = parent_->testChar();
    auto*      session  = testChar->session();
    auto*      PChar    = testChar->entity();
    auto       table    = lua.create_table();
    auto       lost     = lua.create_table();

    const auto add = [&](const uint8* data, const size_t size)
    {
        table.add(std::string(reinterpret_cast<const char*>(data), size));
    };

    // Translating can queue more (a release for an event the client lacks), so take them until none are left
    while (!PChar->isPacketListEmpty())
    {
        if (PChar->getPacketList().front()->getType() == static_cast<uint16>(PacketS2C::GP_SERV_COMMAND_LOGOUT))
        {
            return { table, lost, true };
        }

        const auto packet = PChar->popPacket();
        if (!session->client.translated())
        {
            add(&packet->ref<uint8>(0), packet->getSize());
            continue;
        }

        const uint16 started = startedEvent(*packet);
        const bool   dropped = compatibility::translateS2C(session, *packet) == compatibility::Result::Drop;
        const auto   extras  = compatibility::takeEmittedS2C();
        if (started != 0 && (dropped || startedEvent(*packet) == 0))
        {
            lost.add(started);
        }
        if (dropped)
        {
            continue;
        }

        add(&packet->ref<uint8>(0), packet->getSize());
        for (const auto& extra : extras)
        {
            add(extra.data(), extra.size());
        }
    }

    return { table, lost, false };
}

/************************************************************************
 *  Function: sendRaw()
 *  Purpose : Send a packet in the layout of the player's own client
 *  Example : packets:sendRaw(bytes)
 *  Notes   : It is translated first, then handled like any other
 ************************************************************************/

void CLuaClientEntityPairPackets::sendRaw(const std::string& bytes) const
{
    if (bytes.size() < 4 || bytes.size() > PACKET_SIZE)
    {
        TestError("sendRaw: {} bytes is not a packet", bytes.size());
        return;
    }

    std::array<uint8, PACKET_SIZE> buffer{};
    std::memcpy(buffer.data(), bytes.data(), bytes.size());
    const auto packet = CBasicPacket::createFromBuffer(buffer.data());

    auto* session = parent_->testChar()->session();
    if (session->client.translated() && compatibility::translateC2S(session, *packet) == compatibility::Result::Drop)
    {
        DebugTestFmt("C2S 0x{:03X} dropped by the translation", packet->getType());
        return;
    }
    dispatch(*packet);
}

void CLuaClientEntityPairPackets::Register()
{
    SOL_USERTYPE("CClientEntityPairPackets", CLuaClientEntityPairPackets);
    SOL_REGISTER("send", CLuaClientEntityPairPackets::send);
    SOL_REGISTER("getIncoming", CLuaClientEntityPairPackets::getIncoming);
    SOL_REGISTER("actionPackets", CLuaClientEntityPairPackets::actionPackets);
    SOL_REGISTER("clear", CLuaClientEntityPairPackets::clear);
    SOL_REGISTER("useClient", CLuaClientEntityPairPackets::useClient);
    SOL_REGISTER("takeTranslated", CLuaClientEntityPairPackets::takeTranslated);
    SOL_REGISTER("sendRaw", CLuaClientEntityPairPackets::sendRaw);
}
