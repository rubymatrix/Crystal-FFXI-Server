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

#include "map_files.h"

#include "common/logging.h"

#include <glaze/glaze.hpp>
#include <glaze/yaml.hpp>
#include <openssl/evp.h>

#include <algorithm>
#include <array>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <optional>
#include <utility>

namespace compatibility
{

// The parts of maps.yaml the servers use. tools/compat/maps_yaml.py writes it.
namespace maps_yaml
{

struct Map
{
    uint64      size{};
    std::string sha256;
};

struct File
{
    uint32                     format_version{};
    std::string                client_version;
    std::string                data_version;
    std::map<std::string, Map> maps;
};

// The rest of the file is for people
inline constexpr glz::opts kOptions{
    .error_on_unknown_keys = false,
    .error_on_missing_keys = true,
};

} // namespace maps_yaml

namespace
{

constexpr uint32 kFormatVersion = 1;

auto isOptional(const std::string_view name) -> bool
{
    // Without one of these the client still works: it shows a wrong or empty text, or gets no cutscene actors early
    constexpr std::array<std::string_view, 7> kOptional = {
        "cutscene_map.bin",
        "battle_messages.bin",
        "system_messages.bin",
        "titles.bin",
        "monster_moves.bin",
        "status_icons.bin",
        "auto_translate.bin",
    };
    return std::ranges::find(kOptional, name) != kOptional.end();
}

auto readFile(const std::string& path) -> std::optional<std::vector<uint8>>
{
    std::ifstream f(path, std::ios::binary);
    if (!f.is_open())
    {
        return std::nullopt;
    }
    return std::vector<uint8>(std::istreambuf_iterator<char>(f), std::istreambuf_iterator<char>());
}

auto sha256(const std::vector<uint8>& data) -> std::string
{
    std::array<uint8, EVP_MAX_MD_SIZE> digest{};
    unsigned int                       length = 0;
    if (EVP_Digest(data.data(), data.size(), digest.data(), &length, EVP_sha256(), nullptr) != 1)
    {
        return {};
    }

    std::string out;
    for (unsigned int i = 0; i < length; ++i)
    {
        out += fmt::format("{:02x}", digest[i]);
    }
    return out;
}

// Reads the maps into out, and returns what is wrong or an empty string
auto readInto(MapFiles& out, const std::string& folder, const std::string_view version, const std::initializer_list<std::string_view> names) -> std::string
{
    const auto raw = readFile(folder + "/maps.yaml");
    if (!raw)
    {
        return "maps.yaml is missing";
    }

    const std::string text(raw->begin(), raw->end());
    maps_yaml::File   list;
    if (const auto error = glz::read_yaml<maps_yaml::kOptions>(list, text))
    {
        return fmt::format("maps.yaml can't be read: {}", glz::format_error(error, text));
    }
    if (list.format_version != kFormatVersion)
    {
        return fmt::format("maps.yaml has format version {}, this server reads {}", list.format_version, kFormatVersion);
    }
    if (list.client_version != version)
    {
        return fmt::format("maps.yaml is for client version {}", list.client_version);
    }

    for (const auto name : names)
    {
        const auto path  = fmt::format("{}/{}", folder, name);
        const auto entry = list.maps.find(std::string(name));
        if (entry == list.maps.end())
        {
            if (isOptional(name) && !std::filesystem::exists(path))
            {
                continue;
            }
            return fmt::format("{} is not listed in maps.yaml", name);
        }

        auto data = readFile(path);
        if (!data)
        {
            return fmt::format("{} is missing", name);
        }
        if (data->size() != entry->second.size || sha256(*data) != entry->second.sha256)
        {
            return fmt::format("{} doesn't match maps.yaml", name);
        }
        out.files.emplace(name, std::move(*data));
    }

    if (list.data_version != version)
    {
        ShowWarningFmt("compatibility: {}: the maps were made from the files of client version {}", folder, list.data_version);
    }
    return {};
}

} // namespace

auto MapFiles::bytes(const std::string_view name) const -> std::span<const uint8>
{
    const auto it = files.find(name);
    if (it == files.end())
    {
        return {};
    }
    return it->second;
}

auto readMapFiles(const std::string& folder, const std::string_view version, const std::initializer_list<std::string_view> names) -> MapFiles
{
    MapFiles out;
    out.problem = readInto(out, folder, version, names);
    if (!out.problem.empty())
    {
        out.files.clear();
    }
    return out;
}

} // namespace compatibility
