-- hexpeek.nvim 使用者命令
if vim.g.loaded_hexpeek then return end
vim.g.loaded_hexpeek = true

local cmd = vim.api.nvim_create_user_command

cmd("HexPeek", function(o)
  require("hexpeek").open(o.args ~= "" and o.args or nil)
end, { nargs = "?", complete = "file", desc = "用 hex 檢視開啟檔案（省略 = 目前 buffer）" })

cmd("HexGoto", function(o)
  local s = vim.trim(o.args)
  local off = s:match("^0[xX]") and tonumber(s:sub(3), 16) or tonumber(s, 10)
  if not off then
    vim.notify("hexpeek: 看不懂的 offset " .. s, vim.log.levels.ERROR)
    return
  end
  require("hexpeek").goto_offset(off)
end, { nargs = 1, desc = "跳到 offset（0x1234 或 4660）" })

cmd("HexFind", function(o)
  require("hexpeek").find(o.args)
end, { nargs = "+", desc = "搜尋位元組樣式（支援 ?? 萬用與 \"字串\"）" })

cmd("HexFindAll", function(o)
  local n = require("hexpeek").find_all_qf(o.args)
  vim.notify(string.format("hexpeek: %d 個命中已灌進 quickfix", n))
  if n > 0 then vim.cmd("copen") end
end, { nargs = "+", desc = "所有命中灌進 quickfix" })

cmd("HexInfo", function()
  require("hexpeek.ui").info_float()
end, { desc = "檔案格式資訊（ELF header 等）" })

cmd("HexInspect", function()
  require("hexpeek.ui").inspect_float()
end, { desc = "解讀游標所在位元組" })

cmd("HexReload", function()
  require("hexpeek").reload()
end, { desc = "重新讀檔（patch 之後用）" })

-- :HexPatch 0x1f6 90 90    把 0x1f6 起兩個 byte 改成 nop nop
cmd("HexPatch", function(o)
  local args = vim.split(vim.trim(o.args), "%s+", { trimempty = true })
  local s = table.remove(args, 1) or ""
  local off = s:match("^0[xX]") and tonumber(s:sub(3), 16) or tonumber(s, 10)
  if not off or #args == 0 then
    vim.notify("用法：HexPatch <offset> <bytes...>", vim.log.levels.ERROR)
    return
  end
  require("hexpeek").patch(off, table.concat(args, " "))
end, { nargs = "+", desc = "改寫位元組（預設先備份 .bak）" })
