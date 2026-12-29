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

#include "common.h"

namespace compatibility::legacy
{

// Auto-translate phrases inside a text that players typed. The two clients number some phrases differently, so
// each is changed to the number the reader's side uses. A phrase that side doesn't have becomes "[?]".
// The text starts at offset and has room for length bytes, but never reaches past the packet's end.
auto phrasesToClient(CBasicPacket& packet, size_t offset, size_t length) -> Result;
auto phrasesFromClient(CBasicPacket& packet, size_t offset, size_t length) -> Result;

} // namespace compatibility::legacy
