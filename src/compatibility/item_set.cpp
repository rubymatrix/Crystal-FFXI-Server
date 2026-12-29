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

#include "item_set.h"

#include <cstring>

namespace compatibility
{

namespace
{

constexpr size_t kMagicSize = 8;
constexpr size_t kBitsSize  = 0x2000;

} // namespace

auto ItemSet::parse(const std::span<const uint8> file) -> std::optional<ItemSet>
{
    if (file.size() != kMagicSize + kBitsSize || std::memcmp(file.data(), "PS2ITM01", kMagicSize) != 0)
    {
        return std::nullopt;
    }

    ItemSet    out;
    const auto bits = file.subspan(kMagicSize);
    out.bits_.assign(bits.begin(), bits.end());
    return out;
}

auto ItemSet::has(const uint16 itemId) const -> bool
{
    if (itemId == 0 || itemId == 0xFFFF)
    {
        return true;
    }
    return !bits_.empty() && (bits_[itemId >> 3] & (1u << (itemId & 7))) != 0;
}

} // namespace compatibility
