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

// The checks an older client's id maps go through before the map server uses them.

#include "compatibility/map_files.h"
#include "compatibility/releases.h"
#include "map/compatibility/id_maps.h"

#include <catch2/catch_test_macros.hpp>

#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>

namespace
{

namespace fs = std::filesystem;

using compatibility::IdMaps;

const std::string kVersion = "20100904_2";

// A copy of the PS2 maps that a test can break
class MapFolder
{
public:
    MapFolder()
    : path_(fs::temp_directory_path() / "xi_id_maps_tests")
    {
        fs::remove_all(path_);
        fs::copy("res/compatibility/" + kVersion, path_);
    }

    ~MapFolder()
    {
        std::error_code ignored;
        fs::remove_all(path_, ignored);
    }

    MapFolder(const MapFolder&)                    = delete;
    MapFolder(MapFolder&&)                         = delete;
    auto operator=(const MapFolder&) -> MapFolder& = delete;
    auto operator=(MapFolder&&) -> MapFolder&      = delete;

    auto file(const std::string& name) const -> fs::path
    {
        return path_ / name;
    }

    auto read(const std::string& name) const -> std::string
    {
        std::ifstream f(file(name), std::ios::binary);
        return { std::istreambuf_iterator<char>(f), std::istreambuf_iterator<char>() };
    }

    void write(const std::string& name, const std::string& data) const
    {
        std::ofstream f(file(name), std::ios::binary);
        f << data;
    }

    // Changes the first match of a text in maps.yaml
    void edit(const std::string& from, const std::string& to) const
    {
        auto       text = read("maps.yaml");
        const auto at   = text.find(from);
        REQUIRE(at != std::string::npos);
        write("maps.yaml", text.replace(at, from.size(), to));
    }

    auto problem(const std::string& version = kVersion) const -> std::string
    {
        return IdMaps(path_.string(), version).problem();
    }

private:
    fs::path path_;
};

} // namespace

TEST_CASE("id maps: every release's maps can be used", "[compatibility]")
{
    for (const auto& release : compatibility::releases())
    {
        const auto& version = release.version.text;
        INFO(version);
        CHECK(IdMaps("res/compatibility/" + version, version).problem().empty());
    }
}

TEST_CASE("id maps: good maps translate ids", "[compatibility]")
{
    const IdMaps maps("res/compatibility/" + kVersion, kVersion);

    // Port San d'Oria, Home Point #1
    CHECK(maps.actIndexToOld(232, 0x56) == 0x56);
    CHECK(maps.hasZoneData(232));
    CHECK_FALSE(maps.hasZoneData(299));
    CHECK(maps.hasItem(4096));
    CHECK_FALSE(maps.hasItem(29696));
}

TEST_CASE("id maps: broken maps are not used", "[compatibility]")
{
    const MapFolder folder;
    REQUIRE(folder.problem().empty());

    SECTION("a missing map")
    {
        fs::remove(folder.file("events.bin"));
        CHECK(folder.problem() == "events.bin is missing");
    }

    SECTION("one changed byte")
    {
        auto data = folder.read("dialog_map.bin");
        data[1000] ^= 1;
        folder.write("dialog_map.bin", data);
        CHECK(folder.problem() == "dialog_map.bin doesn't match maps.yaml");
    }

    SECTION("a map cut short")
    {
        fs::resize_file(folder.file("entity_map.bin"), 100000);
        CHECK(folder.problem() == "entity_map.bin doesn't match maps.yaml");
    }

    SECTION("a missing maps.yaml")
    {
        fs::remove(folder.file("maps.yaml"));
        CHECK(folder.problem() == "maps.yaml is missing");
    }

    SECTION("a maps.yaml that is not YAML")
    {
        folder.write("maps.yaml", "{ not: [ yaml");
        CHECK(folder.problem().starts_with("maps.yaml can't be read"));
    }

    SECTION("a newer maps.yaml format")
    {
        folder.edit("format_version: 1", "format_version: 2");
        CHECK(folder.problem() == "maps.yaml has format version 2, this server reads 1");
    }

    SECTION("another client version's maps")
    {
        CHECK(folder.problem("30100317_3") == "maps.yaml is for client version 20100904_2");
    }

    SECTION("a map that is not listed")
    {
        folder.edit("cutscene_map.bin:", "other_map.bin:");
        CHECK(folder.problem() == "cutscene_map.bin is not listed in maps.yaml");
    }

    SECTION("no cutscene map at all")
    {
        folder.edit("cutscene_map.bin:", "other_map.bin:");
        fs::remove(folder.file("cutscene_map.bin"));
        CHECK(folder.problem().empty());
    }

    SECTION("no titles map at all")
    {
        folder.edit("titles.bin:", "other_map.bin:");
        CHECK(folder.problem() == "titles.bin is not listed in maps.yaml");
        fs::remove(folder.file("titles.bin"));
        CHECK(folder.problem().empty());
    }
}
