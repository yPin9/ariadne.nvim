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
  references = true,       -- 鏈斷掉時列出非呼叫的引用（函式指標、callback、Python decorator 註冊）
  expand_external = false, -- 專案外（標準庫、site-packages、系統標頭）也自動往下展開
  jump_to_call_site = true,-- 跳到呼叫點（而不是被呼叫函式的定義行）
  export_file = ".callchain.md",
  window = { position = "right", width = 64 },
  icons = { expanded = "\u{25be}", collapsed = "\u{25b8}", leaf = "\u{b7}", recursive = "\u{21ba}", ref = "\u{25c7}" },
  keymaps = false,         -- true = 套用預設 <leader>c* 鍵位
}

M.tree = nil               -- 目前這棵樹的 root

local function expand_opts()
  return { budget = { count = 0, max = M.config.max_nodes }, refs = M.config.references,
    external = M.config.expand_external }
end

--- 從游標建一棵樹並開側欄。direction = "incoming" | "outgoing"
function M.run(direction, depth)
  depth = depth or M.config.depth
  local bufnr, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  lsp.prepare(bufnr, win, function(err, item, client_id)
    if err then
      vim.notify("callchain: " .. err, vim.log.levels.WARN)
      return
    end
    lsp.for_direction(client_id, item, direction, function(start)
      local root = tree.node(start, client_id, direction, nil, nil)
      root.origin = item                -- 換方向時從游標那個符號重新開始（__init__ 不是 class）
      M.tree = root
      local ui = require("callchain.ui")
      ui.open(root)                     -- 先開視窗顯示「展開中」
      tree.expand(root, depth, expand_opts(), function()
        vim.schedule(function() ui.render(root) end)
      end)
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
  if node.recursive or node.ref then return cb and cb() end
  tree.expand(node, 1, expand_opts(), function()
    vim.schedule(function() if cb then cb() end end)
  end)
end

--- 手動查某個節點的非呼叫引用（樹視窗的 r 用）。有人直接呼叫的節點不會自動查。
function M.show_refs(node, cb)
  if node.ref or node.recursive then return end
  if node.direction ~= "incoming" then
    vim.notify("callchain: 引用只在「誰呼叫」方向有意義，先按 d 換方向")
    return
  end
  local function add()
    tree.add_refs(node, { count = 0, max = M.config.max_nodes }, function(err, n)
      vim.schedule(function()
        if err then
          vim.notify("callchain: 查不到引用 " .. err, vim.log.levels.WARN)
        else
          node.expanded = true
          if n == 0 then vim.notify("callchain: " .. node.name .. " 沒有其他引用") end
        end
        if cb then cb() end
      end)
    end)
  end
  if node.refs_loaded then
    node.expanded = true
    return cb and cb()
  end
  if node.children then return add() end
  -- 還沒展開過：先拉 caller，才分得出哪些引用其實是呼叫
  tree.expand(node, 1, { budget = { count = 0, max = M.config.max_nodes } }, add)
end

--- 反向：incoming <-> outgoing，重跑一次
function M.flip()
  if not M.tree then return end
  local dir = M.tree.direction == "incoming" and "outgoing" or "incoming"
  local origin, client_id = M.tree.origin or M.tree.item, M.tree.client_id
  lsp.for_direction(client_id, origin, dir, function(start)
    local root = tree.node(start, client_id, dir, nil, nil)
    root.origin = origin
    M.tree = root
    local ui = require("callchain.ui")
    ui.render(root)
    tree.expand(root, M.config.depth, expand_opts(), function()
      vim.schedule(function() ui.render(root) end)
    end)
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
      text = string.rep("  ", depth) .. (tree.is_ref(n) and M.config.icons.ref .. " " or "") .. tree.label(n) .. (n.recursive and " (遞迴)" or ""),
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
