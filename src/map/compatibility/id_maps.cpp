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

#include "id_maps.h"

#include "compatibility/map_files.h"

#include "common/logging.h"

#include <algorithm>
#include <cstring>
#include <utility>

namespace compatibility
{

namespace
{

constexpr uint16 kNone              = 0xFFFF;
constexpr uint16 kFirstDynamicIndex = 0x400; // players from here, then pets/trusts

// A per-zone table: 8-byte magic, u32 zones, then per zone u16 zone, u32 n, u16 values[n]. Returns nothing when the
// file is anything else.
auto parseZoneTable(const std::span<const uint8> file, const char* magic) -> std::optional<std::unordered_map<uint16, std::vector<uint16>>>
{
    size_t     at   = 0;
    const auto take = [&](void* to, const size_t size) -> bool
    {
        if (file.size() - at < size)
        {
            return false;
        }
        if (size != 0)
        {
            std::memcpy(to, file.data() + at, size);
        }
        at += size;
        return true;
    };

    char   found[8] = {};
    uint32 count    = 0;
    if (!take(found, sizeof(found)) || std::memcmp(found, magic, sizeof(found)) != 0 || !take(&count, sizeof(count)))
    {
        return std::nullopt;
    }

    std::unordered_map<uint16, std::vector<uint16>> out;
    for (uint32 i = 0; i < count; ++i)
    {
        uint16 zone = 0;
        uint32 n    = 0;
        if (!take(&zone, sizeof(zone)) || !take(&n, sizeof(n)) || n > 0x10000)
        {
            return std::nullopt;
        }

        auto& values = out[zone];
        values.resize(n);
        if (!take(values.data(), values.size() * sizeof(uint16)))
        {
            return std::nullopt;
        }
    }
    if (at != file.size())
    {
        return std::nullopt;
    }
    return out;
}

// A file of id tables: 8-byte magic, then the tables back to back. A map that isn't there leaves the tables as they
// are, and they pass every id. Returns false when the file is anything else.
auto readIdTables(const MapFiles& files, const std::string_view name, const std::string_view magic, const std::initializer_list<IdTable*> tables) -> bool
{
    auto file = files.bytes(name);
    if (file.empty())
    {
        return true;
    }
    if (file.size() < magic.size() || std::memcmp(file.data(), magic.data(), magic.size()) != 0)
    {
        return false;
    }

    file = file.subspan(magic.size());
    for (auto* table : tables)
    {
        auto parsed = IdTable::parse(file);
        if (!parsed)
        {
            return false;
        }
        *table = std::move(*parsed);
    }
    return file.empty();
}

auto cutsceneKey(const uint16 zoneId, const uint16 eventId) -> uint32
{
    return (static_cast<uint32>(zoneId) << 16) | eventId;
}

} // namespace

auto IdTable::parse(std::span<const uint8>& file) -> std::optional<IdTable>
{
    uint32 header[2] = {}; // limit, count
    if (file.size() < sizeof(header))
    {
        return std::nullopt;
    }
    std::memcpy(header, file.data(), sizeof(header));
    file = file.subspan(sizeof(header));

    const auto [limit, count] = header;
    if (count > file.size() / (2 * sizeof(uint16)))
    {
        return std::nullopt;
    }

    IdTable out;
    out.limit_ = limit;
    for (uint32 i = 0; i < count; ++i)
    {
        uint16 pair[2] = {}; // id, the other client's id
        std::memcpy(pair, file.data(), sizeof(pair));
        file = file.subspan(sizeof(pair));
        out.ids_.emplace(pair[0], pair[1]);
    }
    return out;
}

auto IdTable::find(const uint16 id) const -> std::optional<uint16>
{
    if (const auto it = ids_.find(id); it != ids_.end())
    {
        return it->second == kNone ? std::nullopt : std::optional(it->second);
    }
    return id < limit_ ? std::optional(id) : std::nullopt;
}

IdMaps::IdMaps(const std::string& folder, const std::string_view version)
{
    const auto files = readMapFiles(folder, version, {
                                                         "dialog_map.bin",
                                                         "entity_map.bin",
                                                         "events.bin",
                                                         "items.bin",
                                                         "cutscene_map.bin",
                                                         "battle_messages.bin",
                                                         "system_messages.bin",
                                                         "titles.bin",
                                                         "monster_moves.bin",
                                                         "status_icons.bin",
                                                         "auto_translate.bin",
                                                     });
    problem_         = files.problem.empty() ? load(files) : files.problem;
}

auto IdMaps::load(const MapFiles& files) -> std::string
{
    auto dialog = parseZoneTable(files.bytes("dialog_map.bin"), "PS2DLG01");
    auto entity = parseZoneTable(files.bytes("entity_map.bin"), "PS2ENT01");
    auto events = parseZoneTable(files.bytes("events.bin"), "PS2EVT01");
    auto items  = ItemSet::parse(files.bytes("items.bin"));
    if (!dialog || !entity || !events || !items)
    {
        return fmt::format("{} is not a valid map", !dialog ? "dialog_map.bin" : !entity ? "entity_map.bin"
                                                                             : !events   ? "events.bin"
                                                                                         : "items.bin");
    }
    dialog_ = std::move(*dialog);
    entity_ = std::move(*entity);
    events_ = std::move(*events);
    items_  = std::move(*items);

    for (const auto& [zone, map] : entity_)
    {
        auto& rev = entityReverse_[zone];
        for (uint32 k = 0; k < map.size(); ++k)
        {
            if (map[k] == kNone)
            {
                continue;
            }
            if (rev.size() <= map[k])
            {
                rev.resize(map[k] + 1, kNone);
            }
            if (rev[map[k]] == kNone)
            {
                rev[map[k]] = static_cast<uint16>(k);
            }
        }
    }

    if (!readIdTables(files, "battle_messages.bin", "PS2BTL01", { &battleMessages_ }))
    {
        return "battle_messages.bin is not a valid map";
    }
    if (!readIdTables(files, "system_messages.bin", "PS2SYS01", { &systemMessages_ }))
    {
        return "system_messages.bin is not a valid map";
    }
    if (!readIdTables(files, "titles.bin", "PS2TTL01", { &titles_ }))
    {
        return "titles.bin is not a valid map";
    }
    if (!readIdTables(files, "monster_moves.bin", "PS2MOV01", { &monsterMoves_ }))
    {
        return "monster_moves.bin is not a valid map";
    }
    if (!readIdTables(files, "status_icons.bin", "PS2ICN01", { &statusIcons_ }))
    {
        return "status_icons.bin is not a valid map";
    }
    if (!readIdTables(files, "auto_translate.bin", "PS2ATR01", { &phrases_, &phrasesReverse_ }))
    {
        return "auto_translate.bin is not a valid map";
    }

    const auto cutsceneFile = files.bytes("cutscene_map.bin");
    if (cutsceneFile.empty())
    {
        return {};
    }

    // A zone's values are its events back to back: u16 event, u16 count, u16 actors[count].
    const auto cutscenes = parseZoneTable(cutsceneFile, "PS2CUT01");
    if (!cutscenes)
    {
        return "cutscene_map.bin is not a valid map";
    }
    for (const auto& [zone, values] : *cutscenes)
    {
        const std::span<const uint16> record(values);
        for (size_t i = 0; i < record.size();)
        {
            if (record.size() - i < 2 || record[i + 1] > record.size() - i - 2)
            {
                return fmt::format("cutscene_map.bin has a broken list for zone {}", zone);
            }
            const auto actors = record.subspan(i + 2, record[i + 1]);
            cutscenes_[cutsceneKey(zone, record[i])].assign(actors.begin(), actors.end());
            i += 2 + actors.size();
        }
    }
    return {};
}

auto IdMaps::lookup(const ZoneTable& maps, const uint16 zoneId, const uint16 id) -> std::optional<uint16>
{
    const auto it = maps.find(zoneId);
    if (it == maps.end() || id >= it->second.size() || it->second[id] == kNone)
    {
        return std::nullopt;
    }
    return it->second[id];
}

auto IdMaps::dialog(const uint16 zoneId, const uint16 messageId) const -> std::optional<uint16>
{
    return lookup(dialog_, zoneId, messageId);
}

auto IdMaps::hasZone(const uint16 zoneId) const -> bool
{
    return dialog_.contains(zoneId);
}

auto IdMaps::hasZoneData(const uint16 zoneId) const -> bool
{
    return dialog_.contains(zoneId) || entity_.contains(zoneId);
}

auto IdMaps::mesNum(const uint16 zoneId, const uint16 mesNum) const -> std::optional<uint16>
{
    const auto line = dialog(zoneId, mesNum & 0x7FFF);
    if (!line || *line > 0x7FFF)
    {
        return std::nullopt;
    }
    return static_cast<uint16>((mesNum & 0x8000) | *line);
}

auto IdMaps::hasItem(const uint16 itemId) const -> bool
{
    return items_.has(itemId);
}

auto IdMaps::hasEvent(const uint16 zoneId, const uint16 eventId) const -> bool
{
    const auto it = events_.find(zoneId);
    return it != events_.end() && std::binary_search(it->second.begin(), it->second.end(), eventId);
}

auto IdMaps::cutscene(const uint16 zoneId, const uint16 eventId) const -> std::span<const uint16>
{
    const auto it = cutscenes_.find(cutsceneKey(zoneId, eventId));
    if (it == cutscenes_.end())
    {
        return {};
    }
    return it->second;
}

auto IdMaps::battleMessage(const uint16 id) const -> std::optional<uint16>
{
    return battleMessages_.find(id);
}

auto IdMaps::systemMessage(const uint16 id) const -> std::optional<uint16>
{
    return systemMessages_.find(id);
}

auto IdMaps::title(const uint16 id) const -> std::optional<uint16>
{
    return titles_.find(id);
}

auto IdMaps::monsterMove(const uint16 id) const -> std::optional<uint16>
{
    return monsterMoves_.find(id);
}

auto IdMaps::statusIcon(const uint16 id) const -> std::optional<uint16>
{
    return statusIcons_.find(id);
}

auto IdMaps::statusIconFromOld(const uint16 icon, const std::span<const uint16> active) const -> uint16
{
    if (std::ranges::find(active, icon) != active.end())
    {
        return icon;
    }

    const auto shown = std::ranges::find_if(active, [&](const uint16 other)
                                            {
                                                return other != 0 && statusIcon(other) == icon;
                                            });
    return shown != active.end() ? *shown : icon;
}

auto IdMaps::phraseToOld(const uint16 phrase) const -> std::optional<uint16>
{
    return phrases_.find(phrase);
}

auto IdMaps::phraseFromOld(const uint16 phrase) const -> std::optional<uint16>
{
    return phrasesReverse_.find(phrase);
}

auto IdMaps::isStatic(const uint32 uniqueNo) -> bool
{
    return (uniqueNo >> 24) == 0x01 && (uniqueNo & 0xFFF) < kFirstDynamicIndex;
}

auto IdMaps::remapUniqueNo(const uint32 uniqueNo, const bool toOld) const -> std::optional<uint32>
{
    if (!isStatic(uniqueNo))
    {
        return uniqueNo;
    }
    const auto zone  = static_cast<uint16>((uniqueNo >> 12) & 0xFFF);
    const auto index = static_cast<uint16>(uniqueNo & 0xFFF);
    const auto other = toOld ? actIndexToOld(zone, index) : actIndexFromOld(zone, index);
    if (!other)
    {
        return std::nullopt;
    }
    return (uniqueNo & ~0xFFFu) | *other;
}

auto IdMaps::uniqueNoToOld(const uint32 uniqueNo) const -> std::optional<uint32>
{
    return remapUniqueNo(uniqueNo, true);
}

auto IdMaps::uniqueNoFromOld(const uint32 uniqueNo) const -> std::optional<uint32>
{
    return remapUniqueNo(uniqueNo, false);
}

auto IdMaps::actIndexToOld(const uint16 zoneId, const uint16 actIndex) const -> std::optional<uint16>
{
    if (actIndex >= kFirstDynamicIndex)
    {
        return actIndex;
    }
    return lookup(entity_, zoneId, actIndex);
}

auto IdMaps::actIndexFromOld(const uint16 zoneId, const uint16 actIndex) const -> std::optional<uint16>
{
    if (actIndex >= kFirstDynamicIndex)
    {
        return actIndex;
    }
    return lookup(entityReverse_, zoneId, actIndex);
}

} // namespace compatibility
