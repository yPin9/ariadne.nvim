-- readtrail.nvim 的使用者命令（載入時不 require 核心，保持啟動便宜）
if vim.g.loaded_readtrail then return end
vim.g.loaded_readtrail = true

local function rt() return require("readtrail") end

local cmd = vim.api.nvim_create_user_command

-- :ReadtrailAdd [+tag] [註記...]
--   :ReadtrailAdd                       記一個點
--   :ReadtrailAdd 這裡開始解析 header    記一個點並附註記
--   :ReadtrailAdd +entry main 的入口     指定 tag 為 entry
cmd("ReadtrailAdd", function(o)
  local args = vim.split(vim.trim(o.args), "%s+", { trimempty = true })
  local tag = nil
  if args[1] and args[1]:sub(1, 1) == "+" then
    tag = table.remove(args, 1):sub(2)
  end
  local i = rt().add({ note = table.concat(args, " "), tag = tag })
  if i then vim.notify(string.format("readtrail: #%d 已記下", i)) end
end, { nargs = "*", desc = "記一個讀碼軌跡點" })

cmd("ReadtrailList", function() require("readtrail.ui").open() end, { desc = "軌跡清單" })

cmd("ReadtrailNote", function(o)
  local r = rt()
  local i = r.current_index() or #r.list()
  if i == 0 then
    vim.notify("readtrail: 還沒有任何點", vim.log.levels.WARN)
    return
  end
  if o.args ~= "" then
    r.set_note(i, o.args)
  else
    vim.ui.input({ prompt = "註記: ", default = r.list()[i].note }, function(note)
      if note then r.set_note(i, note) end
    end)
  end
end, { nargs = "*", desc = "改游標所在（或最後一個）點的註記" })

cmd("ReadtrailQf", function() rt().to_quickfix() end, { desc = "整條軌跡灌進 quickfix" })

cmd("ReadtrailExport", function(o)
  local path = require("readtrail.export").write(o.args ~= "" and o.args or nil)
  if path then vim.notify("readtrail: 已匯出 " .. path) end
end, { nargs = "?", complete = "file", desc = "匯出 markdown 讀碼筆記" })

cmd("ReadtrailNext", function() rt().next() end, { desc = "下一個軌跡點" })
cmd("ReadtrailPrev", function() rt().prev() end, { desc = "上一個軌跡點" })

cmd("ReadtrailClear", function()
  local r = rt()
  local n = #r.list()
  if n == 0 then return end
  vim.ui.select({ "取消", "確定清掉 " .. n .. " 個點" }, { prompt = "readtrail: 清空這個專案的軌跡？" },
    function(choice, idx)
      if idx == 2 then
        r.clear()
        vim.notify("readtrail: 已清空")
      end
    end)
end, { desc = "清空這個專案的軌跡" })
