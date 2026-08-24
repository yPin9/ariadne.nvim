-- hexpeek.inspect — 游標那個位元組的多重解讀
-- 逆向時最常問的是「這 4 個 byte 是長度？offset？還是浮點數？」——一次全列出來自己判斷。
local B = require("hexpeek.bytes")

local M = {}

local function fmt_num(v)
  if not v then return "-" end
  if v == math.floor(v) and math.abs(v) < 2 ^ 53 then
    return string.format("%d", v)
  end
  return string.format("%.6g", v)
end

--- 回傳一組 { label, value } 的解讀清單
function M.at(path, offset)
  local data = B.read(path, offset, 16)
  if not data or data == "" then return {} end

  local rows = {}
  local function add(label, value) rows[#rows + 1] = { label, value } end

  local b = data:byte(1)
  add("offset", string.format("0x%x  (%d)", offset, offset))
  add("u8", string.format("%d  0x%02x  %s", b, b,
    (b >= 0x20 and b <= 0x7e) and ("'" .. string.char(b) .. "'") or "非可列印"))
  add("i8", tostring(B.int(data, 1, 1, true)))
  add("bits", (function()
    local s = {}
    for k = 7, 0, -1 do
      s[#s + 1] = math.floor(b / 2 ^ k) % 2
      if k == 4 then s[#s + 1] = " " end
    end
    return table.concat(s)
  end)())

  local u16le, h16le = B.uint(data, 1, 2, true)
  local u16be, h16be = B.uint(data, 1, 2, false)
  if u16le then
    add("u16 LE", fmt_num(u16le) .. "  " .. h16le)
    add("u16 BE", fmt_num(u16be) .. "  " .. h16be)
    add("i16 LE", tostring(B.int(data, 1, 2, true)))
  end

  local u32le, h32le = B.uint(data, 1, 4, true)
  local u32be, h32be = B.uint(data, 1, 4, false)
  if u32le then
    add("u32 LE", fmt_num(u32le) .. "  " .. h32le)
    add("u32 BE", fmt_num(u32be) .. "  " .. h32be)
    add("i32 LE", tostring(B.int(data, 1, 4, true)))
    add("f32 LE", fmt_num(B.float(data, 1, 4, true)))
  end

  local u64le, h64le = B.uint(data, 1, 8, true)
  if u64le then
    local _, h64be = B.uint(data, 1, 8, false)
    add("u64 LE", h64le .. (u64le < 2 ^ 53 and ("  " .. fmt_num(u64le)) or "  (超過精確範圍，看 hex)"))
    add("u64 BE", h64be)
    add("f64 LE", fmt_num(B.float(data, 1, 8, true)))
  end

  -- 從這裡開始的可列印字串（判斷是不是字串表）
  local str = data:match("^[%g ]+")
  if str and #str >= 2 then
    local more = #str == #data and "…" or ""
    add("字串", '"' .. str .. more .. '"')
  end

  return rows
end

--- 排版成可以直接丟進浮動視窗的行
function M.render(path, offset)
  local rows = M.at(path, offset)
  local lines = {}
  for _, r in ipairs(rows) do
    lines[#lines + 1] = string.format("%-8s %s", r[1], r[2])
  end
  return lines
end

return M
