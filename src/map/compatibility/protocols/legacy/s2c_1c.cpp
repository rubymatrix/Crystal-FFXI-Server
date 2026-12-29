/*
===========================================================================

  Copyright (c) 2026 Project Crystal Dev Team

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

// Server packets 0x01C-0x03F for legacy clients.
// Packets not listed here have the same layout on both clients and are sent unchanged.
// Layouts are in FFXI-PS2 docs/packets/s2c_1c.md.

#include "groups.h"
#include "ids.h"

#include "compatibility/cutscene.h"
#include "entities/char_entity.h"
#include "event_info.h"
#include "map_session.h"

#include <algorithm>
#include <span>

namespace compatibility::legacy
{

namespace
{

// Legacy clients have 6 item containers of 81 slots each.
constexpr uint8 kContainers = 6;
constexpr uint8 kSlots      = 81;

// Size of legacy client's entity list.
constexpr uint16 kEntityCount = 0x800;

// Legacy client's trade window holds 10 items on each side.
constexpr uint8 kTradeSlots = 10;

// Legacy client's shop holds 16 items.
constexpr uint8 kShopSlots = 16;

// Legacy client's battle message tables have 0x400 entries.
constexpr uint16 kBattleMessages = 0x400;

// Legacy client's battle messages that name a weapon skill or a monster's move. All of them take it from the action,
// except "readies", which takes it from the message's first value.
constexpr uint16 kReadiesMessage = 43;

// clang-format off
constexpr uint16 kSkillMessages[] = {
    45, 101, 103, 109, 135, 142, 159, 185, 186, 187, 188, 189, 193, 194, 197, 221, 224, 225, 226, 231, 238, 242, 243,
    360, 362, 369, 370, 402, 405, 406, 409, 416, 418, 539, 590,
};

// Legacy client's battle messages that name a status effect, by the value they take it from.
// The third value is the additional effect's, and the fourth is the spikes'.
// 321 is left out, because it takes an ability from the same value.
constexpr uint16 kEffectFirst[] = {
    73, 74, 128, 130, 203, 204, 205, 206, 251, 531,
};
constexpr uint16 kEffectSecond[] = {
    64, 82, 83, 123, 127, 141, 159, 186, 194, 230, 236, 237, 242, 243, 266, 267, 268, 269, 270, 271, 272, 277, 278,
    279, 280, 319, 320, 322, 341, 342, 343, 344, 350, 375, 378, 412, 453, 546,
};
constexpr uint16 kEffectThird[] = {
    160, 164, 166, 168,
};
constexpr uint16 kEffectFourth[] = {
    374,
};
// clang-format on

// An empty slot in the status icon list
constexpr uint16 kNoIcon = 0xFF;

// Legacy clients have no "Incredibly Easy Prey", so their tier table is one entry shorter.
constexpr uint16 kCheckMessageFirst       = 170;
constexpr uint16 kCheckMessageLast        = 178;
constexpr uint32 kCheckIncrediblyEasyPrey = 0x41;
constexpr uint32 kCheckIncrediblyTough    = 0x47;

// True if the container and slot exist on legacy clients.
auto itemSlotValid(const uint8 container, const uint8 slot) -> bool
{
    return container < kContainers && slot < kSlots;
}

// 0x01C - GP_SERV_COMMAND_ITEM_MAX
// Legacy clients have 6 containers instead of 18, and no more than 81 slots in each.
auto itemMax(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    Rewrite rw(packet);
    rw.clear(0x18);

    for (uint8 i = 0; i < kContainers; ++i)
    {
        rw.out<uint8>(0x04 + i, std::min<uint8>(rw.in<uint8>(0x04 + i), kSlots));
        rw.out<uint16>(0x0A + i * 2, std::min<uint16>(rw.in<uint16>(0x24 + i * 2), kSlots));
    }

    return Result::Rewritten;
}

// 0x01E - GP_SERV_ITEM_NUM
// Bounds check the container and slot for legacy clients.
auto itemNum(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return itemSlotValid(packet.ref<uint8>(0x08), packet.ref<uint8>(0x09)) ? Result::Pass : Result::Drop;
}

// 0x01F - GP_SERV_ITEM_LIST
// Bounds check the container and slot for legacy clients.
auto itemList(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return itemSlotValid(packet.ref<uint8>(0x0A), packet.ref<uint8>(0x0B)) ? Result::Pass : Result::Drop;
}

// 0x020 - GP_SERV_ITEM_ATTR
// Bounds check the container and slot for legacy clients.
auto itemAttr(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return itemSlotValid(packet.ref<uint8>(0x0E), packet.ref<uint8>(0x0F)) ? Result::Pass : Result::Drop;
}

// 0x021 - GP_SERV_ITEM_TRADE_REQ
// Bounds check the entity list for legacy clients.
auto itemTradeReq(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return packet.ref<uint16>(0x08) < kEntityCount ? Result::Pass : Result::Drop;
}

// 0x022 - GP_SERV_ITEM_TRADE_RES
// Bounds check the entity list for legacy clients.
auto itemTradeRes(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return packet.ref<uint16>(0x0C) < kEntityCount ? Result::Pass : Result::Drop;
}

// 0x023 - GP_SERV_ITEM_TRADE_LIST
// Bounds check the trade slot for legacy clients.
auto itemTradeList(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return packet.ref<uint8>(0x0D) < kTradeSlots ? Result::Pass : Result::Drop;
}

// 0x025 - GP_SERV_ITEM_TRADE_MYLIST
// Bounds check the trade slot for legacy clients.
auto itemTradeMyList(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return packet.ref<uint8>(0x0A) < kTradeSlots ? Result::Pass : Result::Drop;
}

// 0x026 - GP_SERV_COMMAND_ITEM_UPDATE_ITEMBOX
// Mannequins don't exist on legacy clients. They use this id for a different item box packet.
auto itemSubcontainer(MapSession* /* PSession */, CBasicPacket& /* packet */) -> Result
{
    return Result::Drop;
}

auto namesSkill(const uint16 messageNum) -> bool
{
    return std::ranges::binary_search(kSkillMessages, messageNum);
}

// Changes a status effect to the legacy client's if the message is one that names it.
auto effectFor(const std::span<const uint16> messages, const uint16 messageNum, const uint32 value) -> uint32
{
    return std::ranges::binary_search(messages, messageNum) ? ids::effectName(value) : value;
}

// Changes a battle message and the move or status effect it names to the legacy client's.
// The two values follow each other at data. Returns false if the client doesn't have the message.
auto battleMessageToClient(CBasicPacket& packet, const size_t data) -> bool
{
    auto&      messageNum = packet.ref<uint16>(0x18);
    const auto legacy     = ids::battleMessage(messageNum);
    if (!legacy || *legacy >= kBattleMessages)
    {
        return false;
    }

    messageNum = *legacy;
    if (messageNum == kReadiesMessage || namesSkill(messageNum))
    {
        auto& skill = packet.ref<uint32>(messageNum == kReadiesMessage ? data + 4 : data);
        skill       = ids::skillName(skill);
    }

    auto& first  = packet.ref<uint32>(data);
    auto& second = packet.ref<uint32>(data + 4);
    first        = effectFor(kEffectFirst, messageNum, first);
    second       = effectFor(kEffectSecond, messageNum, second);
    return true;
}

// 0x029 - GP_SERV_BATTLE_MESSAGE.
auto battleMessage(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    if (!battleMessageToClient(packet, 0x0C))
    {
        return Result::Drop;
    }
    const uint16 messageNum = packet.ref<uint16>(0x18);

    // The 'Incredibly Easy Prey' and 'Very Easy Prey' values were added in Aug 6, 2013 and Dec 10, 2021.
    // Shift the /check tiers down one to match the pre-2013 tier table so that 'Incredibly Easy Prey'
    // shows up as 'Easy Prey', and the rest don't get off-by-1ed.
    if (messageNum >= kCheckMessageFirst && messageNum <= kCheckMessageLast)
    {
        auto& tier = packet.ref<uint32>(0x10);
        if (tier > kCheckIncrediblyEasyPrey && tier <= kCheckIncrediblyTough)
        {
            tier -= 1;
        }
    }

    return Result::Rewritten;
}

// 0x02D - BATTLE_MESSAGE2
// Some messages have another number on legacy clients. One they don't have is dropped.
auto battleMessage2(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return battleMessageToClient(packet, 0x10) ? Result::Rewritten : Result::Drop;
}

// Reads the BATTLE2 bit stream. Bits are LSB-first within each byte and within each field.
struct BitReader
{
    const uint8* data{ nullptr };
    size_t       pos{ 0 };
    size_t       end{ 0 };
    bool         ok{ true };

    auto get(const uint8 bits) -> uint32
    {
        uint32 v = 0;
        for (uint8 i = 0; i < bits; ++i)
        {
            if (pos >= end)
            {
                ok = false;
                return 0;
            }
            v |= static_cast<uint32>((data[pos >> 3] >> (pos & 7)) & 1) << i;
            ++pos;
        }
        return v;
    }
};

// Writes the BATTLE2 bit stream, in the same bit order as BitReader.
struct BitWriter
{
    uint8* data{ nullptr };
    size_t pos{ 0 };
    size_t end{ 0 };
    bool   ok{ true };

    void put(const uint32 v, const uint8 bits)
    {
        for (uint8 i = 0; i < bits; ++i)
        {
            if (pos >= end)
            {
                ok = false;
                return;
            }
            if ((v >> i) & 1)
            {
                data[pos >> 3] |= static_cast<uint8>(1 << (pos & 7));
            }
            ++pos;
        }
    }
};

// True if v fits in the given number of bits.
constexpr auto fits(const uint32 v, const uint8 bits) -> bool
{
    return v < (1u << bits);
}

// 0x028 - GP_SERV_BATTLE2
// Some result fields are narrower on legacy clients, so the bit stream is repacked.
// Values too big for the legacy field are capped, or cleared where a capped value would be wrong.
//
// The header and the target heads are the same. Each result, in bits:
//   field      today               legacy
//   miss       3                   3
//   kind       2                   2
//   sub_kind   12                  11
//   info       5                   4
//   scale      5                   5
//   value      17                  16
//   message    10                  10
//   bit        31                  32
//   proc       1 + (6, 4, 17, 10)  1 + (6, 4, 14, 10)
//   react      1 + (6, 4, 14, 10)  1 + (6, 4, 14, 10)
// The legacy stream is never longer than today's, so it fits in the same buffer.
//
// Messages and the monster's moves and status effects they name are changed to the legacy client's numbers.
// A message the client doesn't have becomes 0, no message, and the action still plays.
auto battle2(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    Rewrite rw(packet);

    const size_t inSize = packet.getSize();
    if (inSize <= 5)
    {
        return Result::Drop;
    }

    BitReader in{ rw.src, 5 * 8, inSize * 8 };

    rw.clear(4);
    BitWriter out{ static_cast<uint8*>(packet), 5 * 8, (PACKET_SIZE & ~3u) * 8 };

    // NPC and mob ids have been renumbered since the legacy clients shipped. If the caster or a target doesn't
    // exist on legacy clients, the action is dropped.
    const auto uid = [](const uint32 v)
    {
        return ids::uniqueNoToClient(v);
    };

    const auto caster = uid(in.get(32));
    if (!caster)
    {
        return Result::Drop;
    }
    out.put(*caster, 32);
    const uint32 trgSum = in.get(6);
    out.put(trgSum, 6);
    out.put(in.get(4), 4); // res_sum
    out.put(in.get(4), 4); // cmd_no

    // Whether cmd_arg is a skill depends on the messages, so it's written once they are known.
    const uint32 cmdArg = in.get(32);
    BitWriter    argOut = out;
    out.put(0, 32);
    out.put(in.get(32), 32); // info

    bool argIsSkill = false;

    const auto message = [&]() -> uint16
    {
        const auto legacy = ids::battleMessage(static_cast<uint16>(in.get(10))).value_or(0);
        argIsSkill |= namesSkill(legacy);
        return legacy;
    };

    for (uint32 t = 0; t < trgSum && in.ok; ++t)
    {
        const auto target = uid(in.get(32));
        if (!target)
        {
            return Result::Drop;
        }
        out.put(*target, 32);
        const uint32 resultSum = in.get(4);
        if (resultSum > 8)
        {
            return Result::Drop; // Legacy clients hold 8 results per target.
        }
        out.put(resultSum, 4);

        for (uint32 r = 0; r < resultSum && in.ok; ++r)
        {
            out.put(in.get(3), 3); // miss
            out.put(in.get(2), 2); // kind

            const uint32 subKind = in.get(12);
            out.put(fits(subKind, 11) ? subKind : 0, 11); // Animations legacy clients can't hold become none.

            const uint32 info = in.get(5);
            out.put(fits(info, 4) ? info : 0, 4);

            out.put(in.get(5), 5); // scale (hit distortion 2, knockback 3)

            uint32       value      = in.get(17);
            const uint16 messageNum = message();
            if (messageNum == kReadiesMessage)
            {
                value = ids::skillName(value);
            }
            value = effectFor(kEffectSecond, messageNum, value);
            out.put(std::min<uint32>(value, 0xFFFF), 16); // value, capped
            out.put(messageNum, 10);
            out.put(in.get(31), 32); // bit

            const uint32 hasProc = in.get(1);
            out.put(hasProc, 1);
            if (hasProc)
            {
                out.put(in.get(6), 6); // proc_kind
                out.put(in.get(4), 4); // proc_info

                const uint32 procValue   = in.get(17);
                const uint16 procMessage = message();
                out.put(std::min<uint32>(effectFor(kEffectThird, procMessage, procValue), 0x3FFF), 14); // proc_value, capped
                out.put(procMessage, 10);
            }

            const uint32 hasReact = in.get(1);
            out.put(hasReact, 1);
            if (hasReact)
            {
                out.put(in.get(6), 6); // react_kind
                out.put(in.get(4), 4); // react_info

                const uint32 reactValue   = in.get(14);
                const uint16 reactMessage = message();
                out.put(effectFor(kEffectFourth, reactMessage, reactValue), 14); // react_value
                out.put(reactMessage, 10);
            }
        }
    }

    if (!in.ok || !out.ok)
    {
        return Result::Drop;
    }
    argOut.put(argIsSkill ? ids::skillName(cmdArg) : cmdArg, 32);

    // Legacy clients don't read byte 4. Today's server puts the size there, so keep doing that.
    const size_t bytes = (out.pos + 7) / 8;
    rw.out<uint8>(0x04, static_cast<uint8>(bytes));
    packet.setSize(bytes);

    return Result::Rewritten;
}

// 0x037 - GP_SERV_SERVERSTATUS
// Legacy clients have 1 high bit per status icon instead of 2, and nothing after it.
// Newer effects get the icon of the same effect on legacy clients. Icons without one are cleared.
auto serverStatus(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    Rewrite rw(packet);

    const uint64 bits2 = rw.in<uint64>(0x4C);
    uint32       bits1 = 0;
    for (uint8 i = 0; i < 32; ++i)
    {
        const auto icon = static_cast<uint16>((((bits2 >> (i * 2)) & 3) << 8) | rw.in<uint8>(0x04 + i));
        if (icon == kNoIcon)
        {
            continue;
        }

        const auto legacy = ids::statusIcon(icon);
        if (!legacy || *legacy > 0x1FF)
        {
            rw.out<uint8>(0x04 + i, 0xFF);
            continue;
        }
        rw.out<uint8>(0x04 + i, static_cast<uint8>(*legacy & 0xFF));
        bits1 |= static_cast<uint32>(*legacy >> 8) << i;
    }

    // Byte 0x38 is sent as is. Its New Adventurer and Mentor bits set the same icons the 0x00D does,
    // and this packet overwrites them. Clearing them here used to remove those icons within seconds.
    std::memset(static_cast<uint8*>(packet) + 0x4C, 0, PACKET_SIZE - 0x4C);
    rw.out<uint32>(0x4C, bits1);
    packet.setSize(0x50);

    return Result::Rewritten;
}

// 0x03C - GP_SERV_SHOP_LIST
// Legacy client's shop entries are 8 bytes (price, item, shop slot). Today's add skill and guild info.
// Bounds check the shop slot for legacy clients.
auto shopList(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    Rewrite rw(packet);

    const size_t inSize  = packet.getSize();
    const size_t inCount = inSize > 8 ? (inSize - 8) / 12 : 0;

    rw.clear(4);

    size_t n = 0;
    for (size_t i = 0; i < inCount; ++i)
    {
        const size_t from  = 0x08 + i * 12;
        const uint8  index = rw.in<uint8>(from + 6);
        if (index >= kShopSlots)
        {
            continue;
        }

        const size_t to = 0x08 + n * 8;
        rw.out<uint32>(to, rw.in<uint32>(from));         // price
        rw.out<uint16>(to + 4, rw.in<uint16>(from + 4)); // item
        rw.out<uint8>(to + 6, index);                    // shop slot
        ++n;
    }

    // Legacy clients work out the item count from the size. An empty list would wrap around.
    if (n == 0)
    {
        return Result::Drop;
    }

    rw.move(0x04, 0x04, 4); // Offset and flags. Legacy clients don't read them.
    packet.setSize(0x08 + n * 8);

    return Result::Rewritten;
}

// 0x03D - GP_SERV_SHOP_SELL
// Bounds check the inventory slot for legacy clients.
auto shopSell(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return packet.ref<uint8>(0x08) < kSlots ? Result::Pass : Result::Drop;
}

// 0x03E - GP_SERV_SHOP_OPEN
// Legacy client's shop menu has 16 entries. Larger item counts are capped to that.
auto shopOpen(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    const uint16 num = packet.ref<uint16>(0x04);
    if (num <= kShopSlots)
    {
        return Result::Pass;
    }

    packet.ref<uint16>(0x04) = kShopSlots;
    return Result::Rewritten;
}

// 0x03F - GP_SERV_SHOP_BUY
// Bounds check the shop slot for legacy clients.
auto shopBuy(MapSession* /* PSession */, CBasicPacket& packet) -> Result
{
    return packet.ref<uint16>(0x04) < kShopSlots ? Result::Pass : Result::Drop;
}

// Today's map sellers (scripts/globals/maps.lua) send owned maps in params 0-2, one bit per mapInfo slot.
// The legacy event reads only param 0, where a set bit hides that menu option: bit 0 is Cancel, bit 1 the
// explanation, and bits 2 and up the seller's maps in menu order. It sets params 1-3 to its own prices.
// Returns false if the event is not a map seller's.
auto mapVendorParams(CBasicPacket& packet, const uint16 zone, const uint16 event) -> bool
{
    constexpr size_t kParams = 0x08; // 8 u32 params
    constexpr size_t kMasks  = 3;    // params 0-2: owned maps, 32 slots each

    const auto menu = ids::getMapVendorOptions(zone, event);
    if (menu.empty())
    {
        return false;
    }

    const uint32 owned[kMasks] = {
        packet.ref<uint32>(kParams),
        packet.ref<uint32>(kParams + 4),
        packet.ref<uint32>(kParams + 8),
    };

    uint32 hide = 0;
    for (size_t i = 0; i < menu.size(); ++i)
    {
        const auto slot = menu[i].slot;
        if (slot / 32 < kMasks && (owned[slot / 32] >> (slot % 32)) & 1)
        {
            hide |= 1u << (i + 2);
        }
    }

    packet.ref<uint32>(kParams) = hide;
    for (size_t i = 1; i < 8; ++i)
    {
        packet.ref<uint32>(kParams + i * 4) = 0;
    }
    return true;
}

// 0x032 - GP_SERV_EVENT
// 0x033 - GP_SERV_EVENTSTR
// 0x034 - GP_SERV_EVENTNUM
// Legacy clients can only run events that are in their own zone files. For a newer event they never
// send the end, and the player stays locked (Dkhaaya, zone 50). So the event isn't sent: the client
// gets a 0x052 release instead, and the server closes its side without the finish handler, as if the
// event never started (cutscene::skipMissingEvent). No quest progress, no reward.
// Zone-in events go out in the 0x00A instead and are checked there (s2c_00.cpp).
// The Home Point event (8700) is sent as the zone's legacy Home Point event.
// A map seller's params are rewritten for its legacy menu (0x034 only: the other two carry no params).
template <size_t kEventNumOffset>
auto eventGuard(MapSession* PSession, CBasicPacket& packet) -> Result
{
    const auto zone  = packet.ref<uint16>(kEventNumOffset);
    const auto event = packet.ref<uint16>(kEventNumOffset + 2);
    if (event == ids::kHomePointEvent)
    {
        if (const auto old = ids::homePointEvent(zone))
        {
            ShowInfoFmt("legacy: Home Point event {} -> {} in zone {}", event, *old, zone);
            packet.ref<uint16>(kEventNumOffset + 2) = *old;
            return Result::Rewritten;
        }
    }

    if (ids::hasEvent(zone, event))
    {
        if constexpr (kEventNumOffset == 0x2A)
        {
            if (mapVendorParams(packet, zone, event))
            {
                return Result::Rewritten;
            }
        }
        return Result::Pass;
    }

    cutscene::skipMissingEvent(PSession, "event", zone, event);

    packet.setType(0x052);
    packet.setSize(0x08);
    packet.ref<uint32>(0x04) = 0;
    return Result::Rewritten;
}

// 0x027 - TALKNUMWORK2
// 0x02A - GP_SERV_TALKNUMWORK
// 0x036 - GP_SERV_TALKNUM
// The message number is a line in the zone's dialog file, and lines have moved since the legacy clients shipped.
// It's remapped to the legacy line. A line added after the legacy clients shipped is dropped rather than shown as the wrong text.
template <size_t kMesNumOffset>
auto zoneDialog(MapSession* PSession, CBasicPacket& packet) -> Result
{
    if (!PSession->PChar)
    {
        return Result::Drop;
    }

    const auto mesNum = ids::mesNum(static_cast<uint16>(PSession->PChar->getZone()), packet.ref<uint16>(kMesNumOffset));
    if (!mesNum)
    {
        return Result::Drop;
    }

    packet.ref<uint16>(kMesNumOffset) = *mesNum;
    return Result::Rewritten;
}

} // namespace

void registerS2C_1C(compatibility::Protocol& p)
{
    p.s2c(0x027, zoneDialog<0x0A>);
    p.s2c(0x032, eventGuard<0x0A>);
    p.s2c(0x033, eventGuard<0x0A>);
    p.s2c(0x034, eventGuard<0x2A>);
    p.s2c(0x02A, zoneDialog<0x1A>);
    p.s2c(0x036, zoneDialog<0x0A>);

    p.s2c(0x01C, itemMax);
    p.s2c(0x01E, itemNum);
    p.s2c(0x01F, itemList);
    p.s2c(0x020, itemAttr);
    p.s2c(0x021, itemTradeReq);
    p.s2c(0x022, itemTradeRes);
    p.s2c(0x023, itemTradeList);
    p.s2c(0x025, itemTradeMyList);
    p.s2c(0x026, itemSubcontainer);
    p.s2c(0x028, battle2);
    p.s2c(0x029, battleMessage);
    p.s2c(0x02D, battleMessage2);
    p.s2c(0x037, serverStatus);
    p.s2c(0x03C, shopList);
    p.s2c(0x03D, shopSell);
    p.s2c(0x03E, shopOpen);
    p.s2c(0x03F, shopBuy);
}

} // namespace compatibility::legacy
