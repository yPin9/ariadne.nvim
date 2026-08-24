-- keyhint.nvim 使用者命令
if vim.g.loaded_keyhint then return end
vim.g.loaded_keyhint = true

local cmd = vim.api.nvim_create_user_command

cmd("KeyHint", function(o)
  require("keyhint").show(o.args ~= "" and o.args or "<leader>")
end, { nargs = "?", desc = "彈出某個前綴的鍵位提示（預設 <leader>）" })

cmd("KeyHelp", function()
  require("keyhint").help()
end, { desc = "這個視窗現在能按什麼" })

cmd("KeyPalette", function()
  require("keyhint").palette()
end, { desc = "可搜尋、可執行的指令面板" })

cmd("KeyList", function()
  local registry = require("keyhint.registry")
  local lines = {}
  for _, e in ipairs(registry.entries) do
    if registry.enabled(e) and not e.group then
      lines[#lines + 1] = string.format("%-16s %s", e.lhs, e.desc or "")
    end
  end
  table.sort(lines)
  vim.notify(table.concat(lines, "\n"))
end, { desc = "列出所有登錄的鍵位" })
