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

#include "phrases.h"

#include "ids.h"

#include "packets/basic.h"

#include <algorithm>
#include <cstring>
#include <optional>
#include <string_view>

namespace compatibility::legacy
{

namespace
{

// In a text, a phrase is this mark, 2, the language, the group, the number, and the mark again.
// No Shift-JIS character uses the mark. Items and key items are written the same way with another number than 2.
constexpr uint8  kMark       = 0xFD;
constexpr uint8  kPhrase     = 2;
constexpr size_t kPhraseSize = 6;

constexpr std::string_view kUnknown = "[?]";

auto convert(CBasicPacket& packet, const size_t offset, const size_t length, std::optional<uint16> (*find)(uint16)) -> Result
{
    const size_t size = packet.getSize();
    if (offset >= size)
    {
        return Result::Pass;
    }

    auto*  text    = static_cast<uint8*>(packet) + offset;
    size_t left    = std::min(length, size - offset);
    bool   changed = false;

    while (left >= kPhraseSize)
    {
        if (text[0] != kMark)
        {
            ++text;
            --left;
            continue;
        }

        if (text[1] == kPhrase && text[5] == kMark)
        {
            const auto phrase = static_cast<uint16>((text[3] << 8) | text[4]);
            const auto other  = find(phrase);
            if (!other)
            {
                // The rest of the text moves up, and the bytes that are left over are cleared.
                const size_t shorter = kPhraseSize - kUnknown.size();
                std::memcpy(text, kUnknown.data(), kUnknown.size());
                std::memmove(text + kUnknown.size(), text + kPhraseSize, left - kPhraseSize);
                std::memset(text + left - shorter, 0, shorter);
                text += kUnknown.size();
                left -= kPhraseSize;
                changed = true;
                continue;
            }
            if (*other != phrase)
            {
                text[3] = static_cast<uint8>(*other >> 8);
                text[4] = static_cast<uint8>(*other & 0xFF);
                changed = true;
            }
        }

        // The end mark must not be taken for the start of the next one.
        text += kPhraseSize;
        left -= kPhraseSize;
    }

    return changed ? Result::Rewritten : Result::Pass;
}

} // namespace

auto phrasesToClient(CBasicPacket& packet, const size_t offset, const size_t length) -> Result
{
    return convert(packet, offset, length, ids::phraseToClient);
}

auto phrasesFromClient(CBasicPacket& packet, const size_t offset, const size_t length) -> Result
{
    return convert(packet, offset, length, ids::phraseFromClient);
}

} // namespace compatibility::legacy
