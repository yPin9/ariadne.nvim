-- callchain.nvim — 把 LSP call hierarchy 展開成一棵可以走的樹
--
-- 內建的 vim.lsp.buf.incoming_calls() 只給你「一層」丟進 quickfix，
-- 但讀碼時你要問的是「這個函式最後是誰觸發的」——那是一條鏈，不是一層。
-- 這個 plugin 遞迴展開 caller / callee，畫成側欄樹，可以按 Tab 逐節點深挖、
-- 跳到真正的呼叫點、把整條鏈灌進 quickfix 或匯出成 markdown。
local lsp = require("callchain.lsp")
local tree = require("callchain.tree")

local M = {}

M.config = {
  depth = 3,               -- 一次展開幾層
  max_nodes = 200,         -- 節點總數上限，避免打爆 LSP
  jump_to_call_site = true,-- 跳到呼叫點（而不是被呼叫函式的定義行）
  export_file = ".callchain.md",
  window = { position = "right", width = 64 },
  icons = { expanded = "\u{25be}", collapsed = "\u{25b8}", leaf = "\u{b7}", recursive = "\u{21ba}" },
  keymaps = false,         -- true = 套用預設 <leader>c* 鍵位
}

M.tree = nil               -- 目前這棵樹的 root

--- 從游標建一棵樹並開側欄。direction = "incoming" | "outgoing"
function M.run(direction, depth)
  depth = depth or M.config.depth
  local bufnr, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  lsp.prepare(bufnr, win, function(err, item, client_id)
    if err then
      vim.notify("callchain: " .. err, vim.log.levels.WARN)
      return
    end
    local root = tree.node(item, client_id, direction, nil, nil)
    M.tree = root
    local ui = require("callchain.ui")
    ui.open(root)                       -- 先開視窗顯示「展開中」
    tree.expand(root, depth, { budget = { count = 0, max = M.config.max_nodes } }, function()
      vim.schedule(function() ui.render(root) end)
    end)
  end)
end

function M.incoming(depth) M.run("incoming", depth) end
function M.outgoing(depth) M.run("outgoing", depth) end

--- 把某節點再往下挖一層（樹視窗的 <Tab> 用）
function M.expand_node(node, cb)
  if node.children and #node.children > 0 then
    node.expanded = not node.expanded
    return cb and cb()
  end
  if node.recursive then return cb and cb() end
  tree.expand(node, 1, { budget = { count = 0, max = M.config.max_nodes } }, function()
    vim.schedule(function() if cb then cb() end end)
  end)
end

--- 反向：incoming <-> outgoing，重跑一次
function M.flip()
  if not M.tree then return end
  local dir = M.tree.direction == "incoming" and "outgoing" or "incoming"
  local root = tree.node(M.tree.item, M.tree.client_id, dir, nil, nil)
  M.tree = root
  local ui = require("callchain.ui")
  ui.render(root)
  tree.expand(root, M.config.depth, { budget = { count = 0, max = M.config.max_nodes } }, function()
    vim.schedule(function() ui.render(root) end)
  end)
end

--- 整棵樹灌 quickfix（每個節點一筆，text 帶縮排看得出層級）
function M.to_quickfix(root, open)
  root = root or M.tree
  if not root then return 0 end
  local items = {}
  tree.walk(root, function(n, depth)
    local t = tree.target(n)
    items[#items + 1] = {
      filename = t.file,
      lnum = t.lnum,
      col = t.col,
      text = string.rep("  ", depth) .. n.name .. (n.recursive and " (遞迴)" or ""),
    }
  end)
  vim.fn.setqflist({}, " ", { title = "callchain: " .. root.name .. " (" .. root.direction .. ")", items = items })
  if open ~= false then vim.cmd("copen") end
  return #items
end

--- 一條鏈（root -> node）灌 quickfix，追到底之後最有用的東西
function M.path_to_quickfix(node, open)
  local items = {}
  for _, n in ipairs(tree.path_to(node)) do
    local t = tree.target(n)
    items[#items + 1] = { filename = t.file, lnum = t.lnum, col = t.col, text = n.name }
  end
  vim.fn.setqflist({}, " ", { title = "callchain path: " .. node.name, items = items })
  if open ~= false then vim.cmd("copen") end
  return #items
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  if M.config.keymaps then
    vim.keymap.set("n", "<leader>ci", function() M.incoming() end, { desc = "callchain: 誰呼叫我" })
    vim.keymap.set("n", "<leader>co", function() M.outgoing() end, { desc = "callchain: 我呼叫誰" })
    vim.keymap.set("n", "<leader>cc", function() require("callchain.ui").toggle() end, { desc = "callchain: 開關樹視窗" })
  end
  return M
end

return M
