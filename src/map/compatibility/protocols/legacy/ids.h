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

#include "common/cbasetypes.h"

#include <optional>
#include <span>

// These utilities provide a way for our translators to properly remap modern client data to legacy client data
// Each of these refer to a different client resource type
namespace compatibility::legacy::ids
{

// Modern Home Point event (post Dec 2013). The npc named "Home Point #1".
constexpr uint16 kHomePointEvent = 8700;

auto homePointEvent(uint16 zoneId) -> std::optional<uint16>;

auto dialog(uint16 zoneId, uint16 messageId) -> std::optional<uint16>;
auto hasZone(uint16 zoneId) -> bool;
auto mesNum(uint16 zoneId, uint16 mesNum) -> std::optional<uint16>;
auto hasItem(uint16 itemId) -> bool;
auto hasEvent(uint16 zoneId, uint16 eventId) -> bool;

// Ids that are the same in every zone. Nothing means that the legacy client doesn't have it.
auto battleMessage(uint16 messageNum) -> std::optional<uint16>;
auto systemMessage(uint16 messageNum) -> std::optional<uint16>;
auto title(uint16 titleId) -> std::optional<uint16>;
auto statusIcon(uint16 icon) -> std::optional<uint16>;

// The icon a legacy client means, given the icons of the effects the player has
auto statusIconFromClient(uint16 icon, std::span<const uint16> active) -> uint16;

// The skill in a battle message: below 256 a weapon skill, from there on a monster's move.
// A move that legacy clients don't have becomes 0, which has no name.
auto skillName(uint32 skillId) -> uint32;

// The status effect a battle message names. An effect that legacy clients don't have keeps its number.
auto effectName(uint32 effectId) -> uint32;

// Auto-translate phrases, as group << 8 | number
auto phraseToClient(uint16 phrase) -> std::optional<uint16>;
auto phraseFromClient(uint16 phrase) -> std::optional<uint16>;

// legacy map vendor utils
struct MapOption
{
    uint16 keyItem;
    uint8  slot;
};

auto isMapVendorEvent(uint16 zoneId, uint16 eventId) -> bool;
auto getMapVendorOptions(uint16 zoneId, uint16 eventId) -> std::span<const MapOption>;

// Static entities are NPCs, mobs and doors: UniqueNo is 0x01000000 | zone << 12 | index, and ActIndex is the index.
auto isStatic(uint32 uniqueNo) -> bool;

// Convert today's IDs to legacy client IDs
auto uniqueNoToClient(uint32 uniqueNo) -> std::optional<uint32>;
auto actIndexToClient(uint16 zoneId, uint16 actIndex) -> std::optional<uint16>;

// Convert legacy client IDs to today's IDs
auto uniqueNoFromClient(uint32 uniqueNo) -> std::optional<uint32>;
auto actIndexFromClient(uint16 zoneId, uint16 actIndex) -> std::optional<uint16>;

} // namespace compatibility::legacy::ids
