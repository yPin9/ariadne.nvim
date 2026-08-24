-- callchain.nvim 使用者命令
if vim.g.loaded_callchain then return end
vim.g.loaded_callchain = true

local cmd = vim.api.nvim_create_user_command

cmd("CallchainIn", function(o)
  require("callchain").incoming(tonumber(o.args))
end, { nargs = "?", desc = "誰呼叫游標下這個函式（可給深度）" })

cmd("CallchainOut", function(o)
  require("callchain").outgoing(tonumber(o.args))
end, { nargs = "?", desc = "游標下這個函式呼叫了誰（可給深度）" })

cmd("CallchainToggle", function()
  require("callchain.ui").toggle()
end, { desc = "開關 call chain 側欄" })

cmd("CallchainQf", function()
  require("callchain").to_quickfix()
end, { desc = "整棵 call 樹灌進 quickfix" })

cmd("CallchainExport", function(o)
  local path = require("callchain.export").write(o.args ~= "" and o.args or nil)
  if path then vim.notify("callchain: 已匯出 " .. path) end
end, { nargs = "?", complete = "file", desc = "匯出 call 樹成 markdown" })
