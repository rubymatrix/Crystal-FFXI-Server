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

#pragma once

#include "compatibility/item_set.h"

#include "common/cbasetypes.h"

#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

// Id remapping for one older client build. The server's ids come from today's DATs; an older client
// indexes its own, where most tables have shifted. Each profile has its own set, generated on a machine
// with both installs (tools/compat/: dialog_map.py, entity_map.py, item_map.py, event_map.py, cutscene_map.py)
// and read from res/compatibility/<version>/:
//
//     dialog_map.bin    "PS2DLG01"  zone dialog line, today -> old
//     entity_map.bin    "PS2ENT01"  static entity index, today -> old (and back)
//     items.bin         "PS2ITM01"  bitset of the item ids the old install has
//     events.bin        "PS2EVT01"  event numbers each zone's old event files carry
//     cutscene_map.bin  "PS2CUT01"  old event -> the actors it uses, as old indexes (compatibility/cutscene.h)
//
// and, for the ids that are the same in every zone, today -> old (tools/compat/id_tables.py):
//
//     battle_messages.bin  "PS2BTL01"
//     system_messages.bin  "PS2SYS01"
//     titles.bin           "PS2TTL01"
//     monster_moves.bin    "PS2MOV01"
//     status_icons.bin     "PS2ICN01"
//     auto_translate.bin   "PS2ATR01"  (and back)
//
// maps.yaml lists them with their checksums (compatibility/map_files.h). If a map is missing or damaged, none of them
// are used: problem() says what is wrong, and the map server refuses the version's logins.
// cutscene_map.bin is optional (only clients that request cutscene actors one by one need it): without it, no
// actors are sent ahead. The maps in the second list are optional too: without one, its ids are sent as they are.

namespace compatibility
{

struct MapFiles;

// Ids that mean the same thing in every zone. Only the ones that differ are listed.
class IdTable
{
public:
    // Reads one table and moves the file forward to what follows it. Returns nothing when the data is anything else.
    static auto parse(std::span<const uint8>& file) -> std::optional<IdTable>;

    // The other client's id, or nothing if that client doesn't have it
    auto find(uint16 id) const -> std::optional<uint16>;

private:
    uint32                             limit_ = 0x10000; // ids from here on don't exist, unless they are listed
    std::unordered_map<uint16, uint16> ids_;
};

class IdMaps
{
public:
    IdMaps(const std::string& folder, std::string_view version);

    // What is wrong with the maps, empty when they can be used
    auto problem() const -> const std::string&
    {
        return problem_;
    }

    auto dialog(uint16 zoneId, uint16 messageId) const -> std::optional<uint16>;
    auto hasZone(uint16 zoneId) const -> bool;
    auto hasZoneData(uint16 zoneId) const -> bool;
    auto mesNum(uint16 zoneId, uint16 mesNum) const -> std::optional<uint16>;
    auto hasItem(uint16 itemId) const -> bool;
    auto hasEvent(uint16 zoneId, uint16 eventId) const -> bool;

    // The actors an old event uses, as the old client's indexes in the order it checks them; empty when the event
    // has no list.
    auto cutscene(uint16 zoneId, uint16 eventId) const -> std::span<const uint16>;

    // Today's id -> the older client's
    auto battleMessage(uint16 id) const -> std::optional<uint16>;
    auto systemMessage(uint16 id) const -> std::optional<uint16>;
    auto title(uint16 id) const -> std::optional<uint16>;
    auto monsterMove(uint16 id) const -> std::optional<uint16>;
    auto statusIcon(uint16 id) const -> std::optional<uint16>;

    // Several of today's icons can look the same on the older client. Of the icons the player has, this gives the one
    // the client means: the icon itself, or else the first that the client shows as it.
    auto statusIconFromOld(uint16 icon, std::span<const uint16> active) const -> uint16;

    // An auto-translate phrase is its group << 8 | its number in the group.
    auto phraseToOld(uint16 phrase) const -> std::optional<uint16>;
    auto phraseFromOld(uint16 phrase) const -> std::optional<uint16>;

    // Static entities (UniqueNo 0x01000000 | zone << 12 | index, ActIndex = index < 0x400).
    static auto isStatic(uint32 uniqueNo) -> bool;

    auto uniqueNoToOld(uint32 uniqueNo) const -> std::optional<uint32>;
    auto uniqueNoFromOld(uint32 uniqueNo) const -> std::optional<uint32>;
    auto actIndexToOld(uint16 zoneId, uint16 actIndex) const -> std::optional<uint16>;
    auto actIndexFromOld(uint16 zoneId, uint16 actIndex) const -> std::optional<uint16>;

private:
    using ZoneTable = std::unordered_map<uint16, std::vector<uint16>>;

    auto load(const MapFiles& files) -> std::string;

    static auto lookup(const ZoneTable& maps, uint16 zoneId, uint16 id) -> std::optional<uint16>;
    auto        remapUniqueNo(uint32 uniqueNo, bool toOld) const -> std::optional<uint32>;

    std::string problem_;
    ZoneTable   dialog_;
    ZoneTable   entity_;
    ZoneTable   entityReverse_;
    ZoneTable   events_;
    ItemSet     items_;

    std::unordered_map<uint32, std::vector<uint16>> cutscenes_; // by zone << 16 | event

    IdTable battleMessages_;
    IdTable systemMessages_;
    IdTable titles_;
    IdTable monsterMoves_;
    IdTable statusIcons_;
    IdTable phrases_;
    IdTable phrasesReverse_;
};

} // namespace compatibility
