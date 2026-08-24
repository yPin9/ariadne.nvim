-- cheatsheet.nvim 使用者命令
if vim.g.loaded_cheatsheet then return end
vim.g.loaded_cheatsheet = true

local cmd = vim.api.nvim_create_user_command

-- :Cheat            選單
-- :Cheat gdb        直接開 gdb 那份
-- :Cheat gdb break  開 gdb 那份並過濾 break
cmd("Cheat", function(o)
  local cs = require("cheatsheet")
  local args = vim.split(vim.trim(o.args), "%s+", { trimempty = true })
  if #args == 0 then
    cs.pick()
  else
    cs.open(args[1], #args > 1 and table.concat(args, " ", 2) or nil)
  end
end, {
  nargs = "*",
  desc = "開速查表（可帶名稱與過濾字串）",
  complete = function(lead)
    local out = {}
    for _, s in ipairs(require("cheatsheet").list()) do
      if s.name:find(lead, 1, true) == 1 then out[#out + 1] = s.name end
    end
    return out
  end,
})

-- :CheatSide         常駐側欄，內容跟著情境自動換
-- :CheatSide gdb     釘住某一份
cmd("CheatSide", function(o)
  require("cheatsheet.side").toggle(vim.trim(o.args))
end, {
  nargs = "?",
  desc = "常駐速查側欄（跟著情境換）",
  complete = function(lead)
    local out = {}
    for _, s in ipairs(require("cheatsheet").list()) do
      if s.name:find(lead, 1, true) == 1 then out[#out + 1] = s.name end
    end
    return out
  end,
})

cmd("CheatSideClose", function()
  require("cheatsheet.side").close()
end, { desc = "關掉常駐速查側欄" })

cmd("CheatList", function()
  local lines = {}
  for _, s in ipairs(require("cheatsheet").list()) do
    lines[#lines + 1] = string.format("%-14s %s", s.name, s.title or "")
  end
  vim.notify(table.concat(lines, "\n"))
end, { desc = "列出所有速查表" })

cmd("CheatReload", function()
  local n = vim.tbl_count(require("cheatsheet").reload())
  vim.notify("cheatsheet: 重新掃到 " .. n .. " 份")
end, { desc = "重新掃描速查表資料夾" })

cmd("CheatEdit", function(o)
  local s = require("cheatsheet").get(o.args)
  if not s then
    vim.notify("cheatsheet: 沒有這份 " .. o.args, vim.log.levels.ERROR)
    return
  end
  vim.cmd.edit(vim.fn.fnameescape(s.path))
end, { nargs = 1, desc = "編輯某份速查表" })
