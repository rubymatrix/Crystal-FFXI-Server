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

#include "search_layout.h"

#include "compatibility/map_files.h"

#include "common/logging.h"

#include <memory>
#include <tuple>
#include <unordered_map>
#include <utility>

namespace compatibility
{

namespace
{

// Every protocol with a search layout of its own. Add an extension's layout here beside its base.
auto layoutsByProtocol() -> const std::unordered_map<std::string, const SearchLayout*>&
{
    static const std::unordered_map<std::string, const SearchLayout*> all = {
        { "legacy", &protocols::legacySearchLayout() },
    };
    return all;
}

// The items in a release's items.bin. Without a good file the set is empty, so its auction lists are too: the map
// server refuses that client version anyway.
auto readItems(const Release& release) -> ItemSet
{
    const auto files = readMapFiles("res/compatibility/" + release.version.text, release.version.text, { "items.bin" });
    if (!files.problem.empty())
    {
        ShowErrorFmt("compatibility: auction lists for client version {} are empty, its item map can't be used: {}", release.version.text, files.problem);
        return {};
    }

    auto items = ItemSet::parse(files.bytes("items.bin"));
    if (!items)
    {
        ShowErrorFmt("compatibility: auction lists for client version {} are empty, its items.bin is not a valid map", release.version.text);
        return {};
    }
    return std::move(*items);
}

// Each release's items, loaded once (only for releases whose layout filters items)
auto itemsByRelease() -> const std::unordered_map<const Release*, std::unique_ptr<ItemSet>>&
{
    static const auto all = []
    {
        std::unordered_map<const Release*, std::unique_ptr<ItemSet>> out;
        for (const auto& r : releases())
        {
            if (searchLayoutFor(r.protocol).filterItems)
            {
                out.emplace(&r, std::make_unique<ItemSet>(readItems(r)));
            }
        }
        return out;
    }();
    return all;
}

} // namespace

auto todaysSearchLayout() -> const SearchLayout&
{
    static const SearchLayout today;
    return today;
}

auto searchLayoutFor(const std::string_view protocol) -> const SearchLayout&
{
    const auto& all = layoutsByProtocol();
    if (const auto it = all.find(std::string(protocol)); it != all.end())
    {
        return *it->second;
    }
    return todaysSearchLayout();
}

void loadSearchItems()
{
    std::ignore = itemsByRelease();
}

auto searchClient(const std::string_view version) -> SearchClient
{
    SearchClient client;
    client.release = findRelease(platformOf(version), 0, version);
    if (client.release == nullptr)
    {
        return client;
    }

    client.layout = &searchLayoutFor(client.release->protocol);
    if (const auto it = itemsByRelease().find(client.release); it != itemsByRelease().end())
    {
        client.items = it->second.get();
    }
    return client;
}

} // namespace compatibility
