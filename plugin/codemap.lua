-- codemap.nvim 使用者命令（載入時不 require 核心，保持啟動便宜）
if vim.g.loaded_codemap then return end
vim.g.loaded_codemap = true

local cmd = vim.api.nvim_create_user_command

-- :Codemap [dir]     打開鳥瞰（預設是目前專案；有快取就用快取）
-- :Codemap! [dir]    重新掃描
cmd("Codemap", function(o)
  require("codemap").open(o.args, o.bang)
end, { nargs = "?", bang = true, complete = "dir", desc = "專案鳥瞰：語言、入口點、建置檔、目錄、熱點" })

cmd("CodemapQf", function()
  local cm = require("codemap")
  local n = cm.to_quickfix(cm.get(cm.current))
  if n == 0 then vim.notify("codemap: 沒有入口點、熱點或建置檔") end
end, { desc = "入口點、熱點、建置檔灌進 quickfix" })

cmd("CodemapExport", function(o)
  local path = require("codemap.export").write(o.args ~= "" and o.args or nil)
  if path then vim.notify("codemap: 已匯出 " .. path) end
end, { nargs = "?", complete = "file", desc = "鳥瞰匯出成 markdown" })
