-- hexpeek.dump — hex dump 的排版與「游標欄位 <-> 位元組」對應
--
-- 一行長這樣（width=16, group=8）：
--   00000010  7f 45 4c 46 02 01 01 00  00 00 00 00 00 00 00 00  |.ELF............|
--   ^offset   ^bytes                                            ^ascii
local M = {}

M.defaults = { width = 16, group = 8, offset_digits = 8 }

local function opt(o)
  o = o or {}
  return {
    width = o.width or M.defaults.width,
    group = o.group or M.defaults.group,
    offset_digits = o.offset_digits or M.defaults.offset_digits,
  }
end

--- 第 i 個位元組（0-based）在行內的起始欄（0-based）
function M.col_of_byte(i, o)
  o = opt(o)
  local gaps = o.group > 0 and math.floor(i / o.group) or 0
  return o.offset_digits + 2 + i * 3 + gaps
end

--- ascii 區段的起始欄（0-based，指向左邊那個 '|'）
--- 排版對齊 `hexdump -C`：最後一個位元組後面兩個空白才接 '|'，
--- 這樣你可以直接把 hexpeek 的畫面跟 hexdump 的輸出對 diff。
function M.ascii_col(o)
  o = opt(o)
  return M.col_of_byte(o.width - 1, o) + 4
end

--- 游標欄（0-based）落在第幾個位元組（0-based）；不在任何位元組上回 nil
function M.byte_at_col(col, o)
  o = opt(o)
  local acol = M.ascii_col(o)
  if col >= acol + 1 and col <= acol + o.width then
    return col - acol - 1        -- ascii 區
  end
  for i = 0, o.width - 1 do
    local c = M.col_of_byte(i, o)
    if col >= c and col <= c + 2 then return i end
  end
  if col < M.col_of_byte(0, o) then return 0 end
  return nil
end

local function printable(b)
  return (b >= 0x20 and b <= 0x7e) and string.char(b) or "."
end

--- 一行 dump。data 是這一行的位元組（可能不足 width）
function M.line(offset, data, o)
  o = opt(o)
  local hex, ascii = {}, {}
  for i = 0, o.width - 1 do
    local b = data:byte(i + 1)
    hex[#hex + 1] = b and string.format("%02x", b) or "  "
    ascii[#ascii + 1] = b and printable(b) or " "
    if o.group > 0 and (i + 1) % o.group == 0 and i ~= o.width - 1 then
      hex[#hex + 1] = ""   -- 產生額外空白（下面 concat 用單一空白接）
    end
  end
  local hexstr = table.concat(hex, " ")
  local prefix = string.format("%0" .. o.offset_digits .. "x  ", offset)
  local pad = M.ascii_col(o) - (#prefix + #hexstr)
  return prefix .. hexstr .. string.rep(" ", math.max(pad, 1)) .. "|" .. table.concat(ascii) .. "|"
end

--- 一整頁：base 是這頁第一個位元組的檔案 offset
function M.lines(base, data, o)
  o = opt(o)
  local out = {}
  for i = 0, math.max(#data - 1, 0), o.width do
    out[#out + 1] = M.line(base + i, data:sub(i + 1, i + o.width), o)
  end
  if #out == 0 then out[1] = string.format("%0" .. o.offset_digits .. "x  （空檔案）", base) end
  return out
end

--- 從 (行索引 0-based, 欄 0-based) 換算檔案 offset
function M.offset_at(base, row, col, o)
  o = opt(o)
  local i = M.byte_at_col(col, o)
  if not i then return nil end
  return base + row * o.width + i
end

--- 反過來：offset 在這一頁的第幾行第幾欄（0-based）
function M.pos_of_offset(base, offset, o)
  o = opt(o)
  local rel = offset - base
  if rel < 0 then return nil end
  local row = math.floor(rel / o.width)
  local col = M.col_of_byte(rel % o.width, o)
  return row, col
end

return M
