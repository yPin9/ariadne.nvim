-- binlens.disasm — objdump 反組譯與「跟著 call 走」的解析
local tools = require("binlens.tools")

local M = {}

M.args = { "-C", "-M", "intel", "-w" }   -- 預設 Intel 語法；AT&T 的話拿掉 -M intel

--- 反組譯某個符號
function M.of_symbol(path, name, extra)
  local args = { "-d", "--disassemble=" .. name }
  vim.list_extend(args, extra or M.args)
  args[#args + 1] = path
  return tools.run("objdump", args)
end

--- 反組譯一段位址範圍
function M.of_range(path, from, to, extra)
  local args = {
    "-d",
    string.format("--start-address=0x%x", from),
    string.format("--stop-address=0x%x", to),
  }
  vim.list_extend(args, extra or M.args)
  args[#args + 1] = path
  return tools.run("objdump", args)
end

--- 解析一行反組譯：
---   "  1234ab:\t e8 75 ff ff ff       \tcall   401130 <foo>"
--- 回傳 { addr, bytes, text, target = { addr, name } }
function M.parse_line(line)
  local addr, rest = line:match("^%s*(%x+):\t(.*)$")
  if not addr then return nil end
  local bytes, text = rest:match("^([%x%s]-)\t(.*)$")
  if not text then
    bytes, text = "", rest
  end
  local item = {
    addr = tonumber(addr, 16),
    bytes = vim.trim(bytes or ""),
    text = vim.trim(text or ""),
  }
  -- 跳轉/呼叫目標：  call   401130 <foo>   /   jmp    401050 <bar+0x10>
  local taddr, tname = item.text:match("(%x+)%s+<([^>]+)>")
  if taddr then
    local base = tname:match("^([^+%-]+)")
    item.target = { addr = tonumber(taddr, 16), name = base, label = tname }
  else
    -- 沒有符號時只有裸位址：  call   0x401130
    local bare = item.text:match("^%a+%s+0x(%x+)$")
    if bare then item.target = { addr = tonumber(bare, 16) } end
  end
  return item
end

--- 整段輸出解析成指令陣列（跳過 objdump 的檔頭與空行）
function M.parse(lines)
  local out = {}
  for _, l in ipairs(lines or {}) do
    local item = M.parse_line(l)
    if item then out[#out + 1] = item end
  end
  return out
end

--- 這一行的 call/jmp 目標（樹視窗按 <CR> 用）
function M.target_of(line)
  local item = M.parse_line(line)
  return item and item.target or nil
end

--- 這一行的指令位址
function M.addr_of(line)
  local item = M.parse_line(line)
  return item and item.addr or nil
end

return M
