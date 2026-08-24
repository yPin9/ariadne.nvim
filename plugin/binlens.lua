-- binlens.nvim 使用者命令
if vim.g.loaded_binlens then return end
vim.g.loaded_binlens = true

local cmd = vim.api.nvim_create_user_command

local function addr_or_name(s)
  s = vim.trim(s)
  if s:match("^0[xX]%x+$") then return tonumber(s:sub(3), 16) end
  return s
end

cmd("BinLens", function(o)
  local bl = require("binlens")
  local t = bl.attach(o.args ~= "" and o.args or nil)
  if t then bl.symbols_view() end
end, { nargs = "?", complete = "file", desc = "掛上一個 binary 並開符號表" })

cmd("BinSymbols", function(o)
  require("binlens").symbols_view(o.args ~= "" and o.args or nil)
end, { nargs = "?", desc = "符號表（可帶過濾字串）" })

cmd("BinDisasm", function(o)
  if o.args == "" then
    vim.notify("用法：BinDisasm <符號名 | 0x位址>", vim.log.levels.ERROR)
    return
  end
  require("binlens").disasm_view(addr_or_name(o.args))
end, { nargs = "?", desc = "反組譯某個符號或位址" })

cmd("BinSections", function() require("binlens").sections_view() end, { desc = "section 表" })
cmd("BinHeader", function() require("binlens").header_view() end, { desc = "ELF header" })

cmd("BinStrings", function(o)
  local n = require("binlens").strings_qf(tonumber(o.args))
  vim.notify(string.format("binlens: %d 條字串灌進 quickfix", n))
  if n > 0 then vim.cmd("copen") end
end, { nargs = "?", desc = "strings 灌進 quickfix（可帶最小長度）" })

cmd("BinXrefs", function(o)
  local bl = require("binlens")
  local what = addr_or_name(o.args)
  local addr = what
  if type(what) == "string" then
    local t = bl.require_target()
    local s = t and require("binlens.symbols").by_name(t.symbols, what)
    if not s then
      vim.notify("binlens: 找不到符號 " .. tostring(what), vim.log.levels.ERROR)
      return
    end
    addr = s.addr
  end
  local n = bl.xrefs_qf(addr)
  vim.notify(string.format("binlens: %d 個 xref", n))
  if n > 0 then vim.cmd("copen") end
end, { nargs = 1, desc = "誰 call/jmp 到這個符號或位址" })

cmd("BinHex", function(o)
  local what = addr_or_name(o.args)
  if type(what) ~= "number" then
    local t = require("binlens").require_target()
    local s = t and require("binlens.symbols").by_name(t.symbols, what)
    if not s then
      vim.notify("binlens: 用法 BinHex <0x位址 | 符號名>", vim.log.levels.ERROR)
      return
    end
    what = s.addr
  end
  require("binlens").hex_at(what)
end, { nargs = 1, desc = "位址 -> 檔案 offset，跳進 hexpeek" })
