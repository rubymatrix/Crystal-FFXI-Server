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

#include <initializer_list>
#include <map>
#include <span>
#include <string>
#include <string_view>
#include <vector>

// The files of a client version's id maps: the .bin files in res/compatibility/<version>/, checked against the
// maps.yaml beside them. A missing, damaged or unlisted map would send an older client ids it doesn't know, which can
// lock it up, so the servers don't use a version's maps at all when something is wrong with them.

namespace compatibility
{

struct MapFiles
{
    std::string                                            problem; // what is wrong, empty when all is well
    std::map<std::string, std::vector<uint8>, std::less<>> files;   // by file name, empty when there is a problem

    // The bytes of one map, empty if this version has no such map
    auto bytes(std::string_view name) const -> std::span<const uint8>;
};

// Reads the named maps from a version's folder. cutscene_map.bin is the only one a version can do without.
auto readMapFiles(const std::string& folder, std::string_view version, std::initializer_list<std::string_view> names) -> MapFiles;

} // namespace compatibility
