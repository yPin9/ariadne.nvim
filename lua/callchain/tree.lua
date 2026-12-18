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
  n.external = lsp.is_external(client_id, pos.file)
  return n
end

---------------------------------------------------------------- 非呼叫的引用
--
-- static struct file_operations ops = { .read = my_read };
-- 沒有人直接呼叫 my_read，call hierarchy 追到這裡就斷了，看起來像沒人用。
-- 把「提到它但不是呼叫」的地方列成 ref 節點，至少知道下一步要查 ops.read。

local function pos_key(p)
  return string.format("%s:%d:%d", vim.fs.normalize(p.file), p.lnum, p.col)
end

local function source_line(pos)
  local b = vim.fn.bufnr(pos.file)
  if b ~= -1 and vim.api.nvim_buf_is_loaded(b) then
    return vim.api.nvim_buf_get_lines(b, pos.lnum - 1, pos.lnum, false)[1] or ""
  end
  local ok, lines = pcall(vim.fn.readfile, pos.file, "", pos.lnum)
  return ok and lines[pos.lnum] or ""
end

local function squeeze(text)
  return (vim.trim(text):gsub("%s+", " "))
end

--- clangd 的 incomingCalls 把取函式位址也算成呼叫，這裡看原始碼分出來：
---   .read = my_read,    set_cb(my_read)    名字後面不是 "(" 而是 , ) ; } ]
--- 只認這幾種明確的情況，其他（巨集、樣板、換行）一律當成呼叫。回傳那一行或 nil。
local function address_taken(parent, call)
  local kind = parent.kind
  if kind == "Constructor" or kind == "Class" or kind == "Struct" then return nil end  -- new Foo;
  local ft = vim.filetype.match({ filename = call.file })
  if ft ~= "c" and ft ~= "cpp" then return nil end
  local line = source_line(call)
  local name = parent.name:match("[%w_]+$")
  if not name or line:sub(call.col, call.col + #name - 1) ~= name then return nil end
  return line:sub(call.col + #name):match("^%s*[,);}%]]") and squeeze(line) or nil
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
  local n = M.node(edge.item, parent.client_id, parent.direction, parent, call)
  if call and parent.direction == "incoming" then n.note = address_taken(parent, call) end
  return n
end

--- 這個節點不是「呼叫」，只是提到函式（ref 節點，或 clangd 算成 caller 的取位址）
function M.is_ref(node)
  return node.ref == true or node.note ~= nil
end

--- 顯示用的文字；取位址的節點帶上那一行原始碼，看得出註冊到哪
function M.label(node)
  return node.note and (node.name .. ": " .. node.note) or node.name
end

--- import 那一行只是把名字帶進來，不算用到
local function is_import(pos, text)
  return lsp.is_python(pos.file) and (text:match("^import%s") or text:match("^from%s.+%simport%s")) ~= nil
end

--- Python 的 class 會在型別標註裡被提到一大堆次（def f(s: Store) -> Store），
--- 那不是註冊也不是建構，列出來只是雜訊。函式不濾：{"load": handle_load} 長得跟標註很像。
local function is_annotation(node, pos)
  if node.kind ~= "Class" or not lsp.is_python(pos.file) then return false end
  local before = source_line(pos):sub(1, pos.col - 1)
  return before:match(":%s*$") ~= nil or before:match("%->%s*$") ~= nil
    or before:match("[%w_]%[[^%]]*$") ~= nil or before:match("|%s*$") ~= nil
end

--- 這些 decorator 只是改變函式的性質，不會把它交給別人去呼叫
local PLAIN_DECORATORS = {
  property = true, setter = true, getter = true, deleter = true, cached_property = true,
  staticmethod = true, classmethod = true, abstractmethod = true, override = true, overload = true,
  final = true, wraps = true, cache = true, lru_cache = true, dataclass = true, contextmanager = true,
  asynccontextmanager = true, total_ordering = true, singledispatch = true, unique = true,
}

--- def 上面的 decorator：@app.route("/x")、@register("load") 這種是「註冊」，
--- 函式之後會被框架叫起來，但沒有任何一行程式碼直接呼叫它，鏈到這裡會無聲無息斷掉。
--- 回傳 { { file, lnum, col, text }, ... }
function M.decorators(node)
  local file = node.def.file
  if not lsp.is_python(file) then return {} end
  local lines = lsp.lines(file)
  local def_line = lines[node.def.lnum] or ""
  if not (def_line:match("^%s*def%s") or def_line:match("^%s*async%s+def%s") or def_line:match("^%s*class%s")) then
    return {}
  end
  local indent = #def_line:match("^%s*")
  local out = {}
  for i = node.def.lnum - 1, 1, -1 do
    local l = lines[i]
    if l:match("^%s*$") then break end
    local ind = #l:match("^%s*")
    local dec = l:match("^%s*@%s*([%w_%.]+)")
    if dec and ind == indent then
      if not PLAIN_DECORATORS[dec:match("([%w_]+)$")] then
        table.insert(out, 1, { file = file, lnum = i, col = ind + 1, text = squeeze(l) })
      end
    elseif ind <= indent and not l:match("^%s*[%)%]}]") and not l:match("^%s*#") then
      break   -- 上一個敘述了（比 def 縮排深的、右括號開頭的是多行 decorator 的續行）
    end
  end
  return out
end

local function ref_node(node, pos, name)
  return {
    name = name,
    ref = true,
    def = { file = pos.file, lnum = pos.lnum, col = pos.col },
    direction = node.direction,
    parent = node,
    depth = node.depth + 1,
    children = {},
    expanded = false,
  }
end

--- 在 node 底下補上 ref 節點。done(err, 新增幾個)
function M.add_refs(node, budget, done)
  node.children = node.children or {}
  local added = 0
  local function push(pos, name)
    if budget.count >= budget.max then
      node.truncated = true
      return false
    end
    budget.count = budget.count + 1
    added = added + 1
    node.children[#node.children + 1] = ref_node(node, pos, name)
    return true
  end

  -- decorator 不靠 server，先放（就算 references 失敗也看得到）
  if not node.decorators_loaded then
    node.decorators_loaded = true
    for _, d in ipairs(M.decorators(node)) do
      if not push(d, d.text) then break end
    end
  end

  lsp.references(node.client_id, node.item, function(err, refs)
    node.refs_loaded = err == nil
    if err then return done(err, added) end

    local skip = { [pos_key(node.def)] = true }
    for _, k in ipairs(node.call_sites or {}) do skip[k] = true end

    for _, pos in ipairs(refs) do
      local key = pos_key(pos)
      if not skip[key] then
        skip[key] = true
        local text = squeeze(source_line(pos))
        if not is_import(pos, text) and not is_annotation(node, pos) then
          if not push(pos, text ~= "" and text or node.name) then break end
        end
      end
    end
    done(nil, added)
  end)
end

--- 遞迴展開 node 底下 depth 層。opts.budget 控制節點總數上限。
--- opts.refs = true 時，往上追的 root 與「沒有人呼叫」的節點會多查一次非呼叫的引用；
--- 其他節點不查，因為每查一個就可能要 server 多解析一個檔案。
--- done() 在整棵子樹都拉完後呼叫（非同步）。
function M.expand(node, depth, opts, done)
  opts = opts or {}
  local budget = opts.budget or { count = 0, max = 200 }
  done = done or function() end

  if depth <= 0 or node.recursive or node.ref then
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
    node.call_sites = {}
    if node.direction == "incoming" then
      for _, e in ipairs(edges) do
        local file = lsp.item_pos(e.item).file
        for _, r in ipairs(e.ranges) do
          node.call_sites[#node.call_sites + 1] = pos_key({ file = file, lnum = r.lnum, col = r.col })
        end
      end
    end
    -- 同一個呼叫點只留一個：pyright 對多載（print、property 的 getter/setter）會回好幾筆
    local seen, uniq = {}, {}
    for _, e in ipairs(edges or {}) do
      local r = e.ranges[1]
      local k = r and string.format("%s@%s:%d:%d", e.item.name,
        node.direction == "incoming" and lsp.item_pos(e.item).file or "", r.lnum, r.col)
        or key_of(lsp.item_pos(e.item), e.item.name)
      if not seen[k] then
        seen[k] = true
        uniq[#uniq + 1] = e
      end
    end
    edges = uniq
    -- 專案外的（標準庫、site-packages、系統標頭）列出來但不往下鑽，不然整棵樹都是 threading.py
    local stop_external = not opts.external and not M.path_to(node)[1].external
    for _, e in ipairs(edges) do
      if budget.count >= budget.max then
        node.truncated = true
        break
      end
      budget.count = budget.count + 1
      local c = child_of(node, e)
      node.children[#node.children + 1] = c
      if depth > 1 and not c.recursive and not (c.external and stop_external) then
        pending = pending + 1
        M.expand(c, depth - 1, { budget = budget, refs = opts.refs, external = opts.external }, function()
          pending = pending - 1
          maybe_done()
        end)
      end
    end
    if opts.refs and node.direction == "incoming" and (not node.parent or #edges == 0) then
      pending = pending + 1
      -- 查不到（server 不支援之類）就當作沒有，呼叫樹本身還是好的
      M.add_refs(node, budget, function()
        pending = pending - 1
        maybe_done()
      end)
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
