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

// Messages, titles, monster moves, status icons and auto-translate phrases, as the 2010 PS2 client gets them.

#include "map/action/action.h"
#include "map/compatibility/profile.h"
#include "map/entities/char_entity.h"
#include "map/enums/four_cc.h"
#include "map/enums/msg_basic.h"
#include "map/map_session.h"
#include "map/packets/basic.h"
#include "map/packets/s2c/0x028_battle2.h"

#include <catch2/catch_test_macros.hpp>

#include <algorithm>
#include <string>
#include <string_view>
#include <vector>

namespace
{

using compatibility::Result;

auto profile(const std::string_view version) -> const compatibility::Profile*
{
    for (const auto& p : compatibility::profiles())
    {
        if (p->name() == version)
        {
            return p.get();
        }
    }
    return nullptr;
}

struct Client
{
    MapSession session;

    explicit Client(const std::string_view version = "20100904_2")
    {
        session.client.profile = profile(version);
        REQUIRE(session.client.profile != nullptr);
    }

    // A character saves itself to the database when it's deleted, and there is no database here. So it isn't deleted.
    ~Client()
    {
        static_cast<void>(session.PChar.release());
    }

    DISALLOW_COPY_AND_MOVE(Client);

    auto get(CBasicPacket& packet) -> Result
    {
        return compatibility::translateS2C(&session, packet);
    }

    auto send(CBasicPacket& packet) -> Result
    {
        return compatibility::translateC2S(&session, packet);
    }
};

void setup(CBasicPacket& packet, const uint16 id, const size_t size)
{
    packet.setType(id);
    packet.setSize(size);
}

void setText(CBasicPacket& packet, const size_t offset, const std::string_view text)
{
    std::copy(text.begin(), text.end(), static_cast<uint8*>(packet) + offset);
}

auto getText(CBasicPacket& packet, const size_t offset) -> std::string
{
    return reinterpret_cast<const char*>(static_cast<uint8*>(packet) + offset);
}

// An auto-translate phrase in English, as it is in a text
auto phrase(const uint8 group, const uint8 number) -> std::string
{
    return { '\xFD', 2, 2, static_cast<char>(group), static_cast<char>(number), '\xFD' };
}

// Reads a legacy BATTLE2 packet
struct Bits
{
    CBasicPacket& packet;
    size_t        pos = 5 * 8;

    auto get(const uint8 count) -> uint32
    {
        uint32 v = 0;
        for (uint8 i = 0; i < count; ++i, ++pos)
        {
            v |= static_cast<uint32>((packet.ref<uint8>(pos / 8) >> (pos % 8)) & 1) << i;
        }
        return v;
    }
};

struct Battle
{
    uint32 cmdArg;
    uint32 value;
    uint32 message;
};

// Sends an action with one target and one result to the client
auto sendAction(Client& client, const ActionCategory category, const uint32 actionId, const MsgBasic message, const int32 value) -> Battle
{
    action_t action{
        .actorId    = 1000,
        .actiontype = category,
        .actionid   = actionId,
        .targets    = { { .actorId = 1001, .results = { { .param = value, .messageID = message } } } },
    };
    GP_SERV_COMMAND_BATTLE2 packet(action);
    REQUIRE(client.get(packet) == Result::Rewritten);

    Bits   bits{ packet };
    Battle out{};
    CHECK(bits.get(32) == 1000);
    bits.get(6 + 4 + 4);
    out.cmdArg = bits.get(32);
    bits.get(32); // info
    CHECK(bits.get(32) == 1001);
    CHECK(bits.get(4) == 1);
    bits.get(3 + 2 + 11);
    bits.get(4 + 5);
    out.value   = bits.get(16);
    out.message = bits.get(10);
    return out;
}

} // namespace

TEST_CASE("legacy ids: battle messages", "[compatibility]")
{
    Client client;
    client.session.PChar = std::make_unique<CCharEntity>();

    const auto translate = [&](const uint16 id, const uint16 message, const size_t data, const uint32 first, const uint32 second)
    {
        CBasicPacket packet;
        setup(packet, id, 0x1C);
        packet.ref<uint32>(data)     = first;
        packet.ref<uint32>(data + 4) = second;
        packet.ref<uint16>(0x18)     = message;
        const auto result            = client.get(packet);
        return std::tuple(result != Result::Drop, packet.ref<uint16>(0x18), packet.ref<uint32>(data), packet.ref<uint32>(data + 4));
    };

    CHECK(translate(0x029, 2, 0x0C, 5, 6) == std::tuple(true, 2, 5, 6));
    CHECK(translate(0x029, 655, 0x0C, 5, 6) == std::tuple(true, 85, 5, 6));
    CHECK(translate(0x02D, 797, 0x10, 5, 6) == std::tuple(true, 9, 5, 6));
    CHECK_FALSE(std::get<0>(translate(0x029, 700, 0x0C, 0, 0)));
    CHECK_FALSE(std::get<0>(translate(0x02D, 1100, 0x10, 0, 0)));

    // "Readies" takes the move from the second value, "uses" from the first
    CHECK(translate(0x029, 43, 0x0C, 256 + 1573, 256 + 1573) == std::tuple(true, 43, 256 + 1573, 256 + 1575));
    CHECK(translate(0x02D, 185, 0x10, 256 + 1573, 256 + 1573) == std::tuple(true, 185, 256 + 1575, 256 + 1573));

    // Status effects: "gains the effect of" takes one from the second value, "effect wears off" from the first.
    // Attack Boost is 91 in the older client, Contradance isn't in it, and 321 has an ability in its first value.
    CHECK(translate(0x029, 280, 0x0C, 549, 549) == std::tuple(true, 280, 549, 91));
    CHECK(translate(0x029, 206, 0x0C, 549, 549) == std::tuple(true, 206, 91, 549));
    CHECK(translate(0x02D, 280, 0x10, 549, 549) == std::tuple(true, 280, 549, 91));
    CHECK(translate(0x029, 280, 0x0C, 40, 40) == std::tuple(true, 280, 40, 40));
    CHECK(translate(0x029, 280, 0x0C, 582, 582) == std::tuple(true, 280, 582, 582));
    CHECK(translate(0x029, 321, 0x0C, 549, 549) == std::tuple(true, 321, 549, 549));
    CHECK(translate(0x029, 2, 0x0C, 549, 549) == std::tuple(true, 2, 549, 549));

    // The check tiers still move down by one
    CHECK(translate(0x029, 174, 0x0C, 30, 66) == std::tuple(true, 174, 30, 65));
}

TEST_CASE("legacy ids: actions", "[compatibility]")
{
    Client client;

    // Polar and Pyric Bulwark trade places
    auto battle = sendAction(client, ActionCategory::MobSkillFinish, 256 + 1573, static_cast<MsgBasic>(185), 120);
    CHECK(battle.cmdArg == 256 + 1575);
    CHECK(battle.value == 120);
    CHECK(battle.message == 185);

    // A move that is new, but has the name of an older one
    battle = sendAction(client, ActionCategory::MobSkillFinish, 256 + 2449, static_cast<MsgBasic>(185), 1);
    CHECK(battle.cmdArg == 256 + 1468);

    // A move past the end of the client's list
    battle = sendAction(client, ActionCategory::MobSkillFinish, 256 + 4863, static_cast<MsgBasic>(185), 1);
    CHECK(battle.cmdArg == 0);

    // Readying a move: the action is a code, and the move is the value
    battle = sendAction(client, ActionCategory::SkillStart, static_cast<uint32>(FourCC::SkillUse), MsgBasic::ReadiesWeaponskill, 256 + 1575);
    CHECK(battle.cmdArg == static_cast<uint32>(FourCC::SkillUse));
    CHECK(battle.value == 256 + 1573);

    // A spell or ability with the same number is left alone
    battle = sendAction(client, ActionCategory::PetSkillFinish, 256 + 1573, static_cast<MsgBasic>(110), 5);
    CHECK(battle.cmdArg == 256 + 1573);

    // A weapon skill too
    battle = sendAction(client, ActionCategory::SkillFinish, 32, static_cast<MsgBasic>(185), 5);
    CHECK(battle.cmdArg == 32);

    // A status effect in the value, and damage of the same size
    battle = sendAction(client, ActionCategory::MagicFinish, 58, static_cast<MsgBasic>(230), 549);
    CHECK(battle.value == 91);
    battle = sendAction(client, ActionCategory::MagicFinish, 58, static_cast<MsgBasic>(2), 549);
    CHECK(battle.value == 549);

    // Messages: one with a close older one, and one without
    battle = sendAction(client, ActionCategory::MagicFinish, 58, MsgBasic::MagicCompleteResist, 0);
    CHECK(battle.message == 85);
    battle = sendAction(client, ActionCategory::AbilityFinish, 58, static_cast<MsgBasic>(670), 7);
    CHECK(battle.message == 0);
    CHECK(battle.value == 7);
}

TEST_CASE("legacy ids: status effects in additional effects and spikes", "[compatibility]")
{
    Client client;

    // Returns the additional effect's value and the spikes' value
    const auto send = [&](const uint16 addMessage, const uint16 spikesMessage)
    {
        action_t action{
            .actorId    = 1000,
            .actiontype = ActionCategory::BasicAttack,
            .targets    = { { .actorId = 1001, .results = { { .param = 5, .messageID = static_cast<MsgBasic>(1) } } } },
        };
        auto& result            = action.targets[0].results[0];
        result.additionalEffect = static_cast<ActionProcAddEffect>(1);
        result.addEffectParam   = 549;
        result.addEffectMessage = static_cast<MsgBasic>(addMessage);
        result.spikesEffect     = static_cast<ActionReactKind>(1);
        result.spikesParam      = 549;
        result.spikesMessage    = static_cast<MsgBasic>(spikesMessage);

        GP_SERV_COMMAND_BATTLE2 packet(action);
        REQUIRE(client.get(packet) == Result::Rewritten);

        // Skip the header, the target and the result up to the additional effect
        Bits bits{ packet, 5 * 8 + 32 + 6 + 4 + 4 + 32 + 32 + 32 + 4 + 3 + 2 + 11 + 4 + 5 + 16 + 10 + 32 };
        REQUIRE(bits.get(1) == 1);
        bits.get(6 + 4);
        const auto add = bits.get(14);
        CHECK(bits.get(10) == addMessage);
        REQUIRE(bits.get(1) == 1);
        bits.get(6 + 4);
        const auto spikes = bits.get(14);
        CHECK(bits.get(10) == spikesMessage);
        return std::pair(add, spikes);
    };

    CHECK(send(160, 374) == std::pair(91u, 91u));
    CHECK(send(163, 44) == std::pair(549u, 549u)); // Damage
}

TEST_CASE("legacy ids: system messages", "[compatibility]")
{
    Client client;

    for (const auto& [id, offset] : { std::pair<uint16, size_t>(0x009, 0x0A), std::pair<uint16, size_t>(0x053, 0x0C) })
    {
        for (const auto& [message, kept] : { std::pair<uint16, bool>(12, true), std::pair<uint16, bool>(13, false), std::pair<uint16, bool>(255, true), std::pair<uint16, bool>(256, false) })
        {
            INFO(id << " " << message);
            CBasicPacket packet;
            setup(packet, id, 0x10);
            packet.ref<uint16>(offset) = message;
            CHECK((client.get(packet) != Result::Drop) == kept);
            CHECK(packet.ref<uint16>(offset) == message);
        }
    }
}

TEST_CASE("legacy ids: titles", "[compatibility]")
{
    Client client;

    for (const auto& [today, legacy] : { std::pair<uint16, uint16>(1, 1), std::pair<uint16, uint16>(573, 574), std::pair<uint16, uint16>(575, 573), std::pair<uint16, uint16>(700, 0), std::pair<uint16, uint16>(1000, 0) })
    {
        INFO(today);
        CBasicPacket own;
        setup(own, 0x061, 0x70);
        own.ref<uint16>(0x44) = today;
        CHECK(client.get(own) == Result::Rewritten);
        CHECK(own.ref<uint16>(0x44) == legacy);

        CBasicPacket other;
        setup(other, 0x0CA, 0x94);
        other.ref<uint32>(0x90) = today;
        CHECK(client.get(other) == Result::Rewritten);
        CHECK(other.ref<uint32>(0x90) == legacy);
    }
}

TEST_CASE("legacy ids: status icons", "[compatibility]")
{
    Client client;

    CBasicPacket packet;
    setup(packet, 0x037, 0x5C);
    std::fill_n(static_cast<uint8*>(packet) + 0x04, 32, uint8{ 0xFF });

    // Protect, a Boost that is new, Embrava, Enlight and a Geomancer effect
    const uint16 icons[] = { 40, 549, 228, 274, 612 };
    uint64       high    = 0;
    for (size_t i = 0; i < std::size(icons); ++i)
    {
        packet.ref<uint8>(0x04 + i) = static_cast<uint8>(icons[i] & 0xFF);
        high |= static_cast<uint64>(icons[i] >> 8) << (i * 2);
    }
    packet.ref<uint64>(0x4C) = high;

    CHECK(client.get(packet) == Result::Rewritten);
    CHECK(packet.ref<uint8>(0x04) == 40);
    CHECK(packet.ref<uint8>(0x05) == 91);
    CHECK(packet.ref<uint8>(0x06) == 0xFF);
    CHECK(packet.ref<uint8>(0x07) == (274 & 0xFF));
    CHECK(packet.ref<uint8>(0x08) == 0xFF);
    CHECK(packet.ref<uint8>(0x09) == 0xFF);
    CHECK(packet.ref<uint32>(0x4C) == 1u << 3);
}

TEST_CASE("legacy ids: cancelling a status effect", "[compatibility]")
{
    const auto& maps = profile("20100904_2")->maps();

    // Attack Boost is 91, and the newer 549 is shown as 91
    CHECK(maps.statusIconFromOld(91, std::vector<uint16>{ 40, 91 }) == 91);
    CHECK(maps.statusIconFromOld(91, std::vector<uint16>{ 549, 91 }) == 91);
    CHECK(maps.statusIconFromOld(91, std::vector<uint16>{ 40, 0, 549 }) == 549);
    CHECK(maps.statusIconFromOld(91, std::vector<uint16>{ 40 }) == 91);
    CHECK(maps.statusIconFromOld(91, std::vector<uint16>{}) == 91);
}

TEST_CASE("legacy ids: auto-translate", "[compatibility]")
{
    Client client;

    // 1/1 is the same in both clients, today's 13/149 is new, and the older 8/89 is something else today.
    const auto same = phrase(1, 1);

    SECTION("chat to the client")
    {
        CBasicPacket packet;
        const auto   text = "a" + same + phrase(13, 149) + "b" + phrase(13, 149) + "c";
        setup(packet, 0x017, 0x17 + text.size() + 1);
        setText(packet, 0x17, text);
        CHECK(client.get(packet) == Result::Rewritten);
        CHECK(getText(packet, 0x15) == "a" + same + "[?]b[?]c");
    }

    SECTION("chat from the client")
    {
        CBasicPacket packet;
        const auto   text = same + phrase(8, 89) + "!";
        setup(packet, 0x0B5, 0x06 + text.size() + 1);
        setText(packet, 0x06, text);
        CHECK(client.send(packet) == Result::Rewritten);
        CHECK(getText(packet, 0x06) == same + "[?]!");
    }

    SECTION("a tell from the client")
    {
        CBasicPacket packet;
        const auto   text = "hi " + phrase(8, 89);
        setup(packet, 0x0B6, 0x14 + text.size() + 1);
        setText(packet, 0x14, text);
        CHECK(client.send(packet) == Result::Rewritten);
        CHECK(getText(packet, 0x15) == "hi [?]");
    }

    SECTION("texts without a phrase, or with half of one, are not changed")
    {
        for (const auto& text : { std::string("hello"), phrase(8, 89).substr(0, 5), std::string("\xFD") })
        {
            CBasicPacket packet;
            setup(packet, 0x0B5, 0x06 + text.size() + 1);
            setText(packet, 0x06, text);
            CHECK(client.send(packet) == Result::Pass);
            CHECK(getText(packet, 0x06) == text);
        }
    }

    SECTION("an item is not a phrase")
    {
        CBasicPacket packet;
        const auto   text = std::string{ '\xFD', 7, 2, 8, 89, '\xFD' } + same;
        setup(packet, 0x0B5, 0x06 + text.size() + 1);
        setText(packet, 0x06, text);
        CHECK(client.send(packet) == Result::Pass);
        CHECK(getText(packet, 0x06) == text);
    }
}

TEST_CASE("legacy ids: a version without these maps keeps today's ids", "[compatibility]")
{
    Client client("30100317_3");
    client.session.PChar = std::make_unique<CCharEntity>();

    CBasicPacket message;
    setup(message, 0x029, 0x1C);
    message.ref<uint16>(0x18) = 655;
    CHECK(client.get(message) != Result::Drop);
    CHECK(message.ref<uint16>(0x18) == 655);

    CBasicPacket title;
    setup(title, 0x061, 0x70);
    title.ref<uint16>(0x44) = 573;
    CHECK(client.get(title) == Result::Rewritten);
    CHECK(title.ref<uint16>(0x44) == 573);

    const auto battle = sendAction(client, ActionCategory::MobSkillFinish, 256 + 1573, static_cast<MsgBasic>(185), 1);
    CHECK(battle.cmdArg == 256 + 1573);
}
