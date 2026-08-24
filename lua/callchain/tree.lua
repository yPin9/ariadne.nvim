-- callchain.tree — call hierarchy 的樹模型與遞迴展開
local lsp = require("callchain.lsp")

local M = {}

local function key_of(pos, name)
  return string.format("%s:%d:%s", pos.file, pos.lnum, name)
end

--- 祖先裡出現過同一個函式 = 遞迴，停在這裡不再展開（不然無限迴圈）
local function is_recursive(node, key)
  local p = node
  while p do
    if p.key == key then return true end
    p = p.parent
  end
  return false
end

function M.node(item, client_id, direction, parent, call)
  local pos = lsp.item_pos(item)
  local n = {
    name = item.name,
    detail = item.detail,
    kind = vim.lsp.protocol.SymbolKind[item.kind] or "",
    item = item,
    client_id = client_id,
    direction = direction,
    def = pos,
    call = call,
    parent = parent,
    depth = parent and (parent.depth + 1) or 0,
    children = nil,     -- nil = 還沒展開過
    expanded = false,
  }
  n.key = key_of(pos, n.name)
  n.recursive = parent ~= nil and is_recursive(parent, n.key) or false
  return n
end

local function child_of(parent, edge)
  local pos = lsp.item_pos(edge.item)
  local first = edge.ranges[1]
  local call = nil
  if first then
    -- incoming：呼叫點在 caller（edge.item）自己的檔案裡
    -- outgoing：呼叫點在 parent（正在呼叫別人的那個函式）的檔案裡
    local file = parent.direction == "incoming" and pos.file or parent.def.file
    call = { file = file, lnum = first.lnum, col = first.col }
  end
  return M.node(edge.item, parent.client_id, parent.direction, parent, call)
end

--- 遞迴展開 node 底下 depth 層。opts.budget 控制節點總數上限。
--- done() 在整棵子樹都拉完後呼叫（非同步）。
function M.expand(node, depth, opts, done)
  opts = opts or {}
  local budget = opts.budget or { count = 0, max = 200 }
  done = done or function() end

  if depth <= 0 or node.recursive then
    return done()
  end

  lsp.calls(node.client_id, node.direction, node.item, function(err, edges)
    node.expanded = true
    if err then
      node.error = err
      node.children = {}
      return done()
    end
    node.children = {}
    local pending, finished = 0, false
    local function maybe_done()
      if finished and pending == 0 then done() end
    end
    for _, e in ipairs(edges or {}) do
      if budget.count >= budget.max then
        node.truncated = true
        break
      end
      budget.count = budget.count + 1
      local c = child_of(node, e)
      node.children[#node.children + 1] = c
      if depth > 1 and not c.recursive then
        pending = pending + 1
        M.expand(c, depth - 1, { budget = budget }, function()
          pending = pending - 1
          maybe_done()
        end)
      end
    end
    finished = true
    maybe_done()
  end)
end

--- 把樹壓成畫面上的行（只走展開過的節點）
function M.flatten(root)
  local out = {}
  local function walk(n)
    out[#out + 1] = n
    if n.expanded and n.children then
      for _, c in ipairs(n.children) do walk(c) end
    end
  end
  walk(root)
  return out
end

--- 走訪整棵樹（不管有沒有展開），給匯出用
function M.walk(root, fn, depth)
  depth = depth or 0
  fn(root, depth)
  for _, c in ipairs(root.children or {}) do
    M.walk(c, fn, depth + 1)
  end
end

--- 從 root 到某節點的路徑（追一條 call chain 的「線」）
function M.path_to(node)
  local path = {}
  local p = node
  while p do
    table.insert(path, 1, p)
    p = p.parent
  end
  return path
end

--- 節點要跳去哪：優先跳呼叫點（追鏈時你想看的是那一行），沒有就跳定義
function M.target(node)
  return node.call or node.def
end

return M
