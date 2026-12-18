-- callchain.lsp — 包住 LSP call hierarchy 的三個請求
--
-- 為什麼要包：vim.lsp.buf.incoming_calls() 只會把「一層」結果丟進 quickfix，
-- 追 call chain 時你要的是「遞迴展開成樹」。這層把請求抽象成 provider，
-- 好處是測試時可以塞假圖進來，不必真的跑 clangd。
local M = {}

M.methods = {
  prepare = "textDocument/prepareCallHierarchy",
  incoming = "callHierarchy/incomingCalls",
  outgoing = "callHierarchy/outgoingCalls",
  references = "textDocument/references",
}

--- 預設 provider：真的打 LSP。
--- 測試可以覆寫 M.provider，簽名一樣：(client_id, method, params, cb)
--- cb(err, result)
function M.provider(client_id, method, params, cb)
  local client = vim.lsp.get_client_by_id(client_id)
  if not client then
    cb("client " .. tostring(client_id) .. " 不在了")
    return
  end
  client:request(method, params, function(err, result)
    cb(err and (err.message or vim.inspect(err)) or nil, result)
  end)
end

--- 找出這個 buffer 上支援 call hierarchy 的第一個 client
function M.pick_client(bufnr)
  local clients = vim.lsp.get_clients({ bufnr = bufnr, method = M.methods.prepare })
  return clients[1]
end

--- 找不到 client 時告訴使用者要裝什麼：pylsp、jedi 有起來但不支援 call hierarchy 是常見的坑
function M.no_client_reason(bufnr)
  local ft = vim.bo[bufnr].filetype
  local hint
  if ft == "python" then
    hint = "Python 請用 pyright 或 basedpyright（pylsp、jedi-language-server、ruff 都不支援 call hierarchy）"
  elseif ft == "c" or ft == "cpp" then
    hint = "C/C++ 請用 clangd"
  else
    hint = "需要支援 textDocument/prepareCallHierarchy 的 server"
  end
  local names = {}
  for _, c in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do names[#names + 1] = c.name end
  if #names == 0 then return "這個 buffer 沒有 LSP client。" .. hint end
  return table.concat(names, "、") .. " 不支援 call hierarchy。" .. hint
end

local function uri_to_path(uri)
  return vim.uri_to_fname(uri)
end

--- 檔案內容：開著的 buffer 優先（可能還沒存檔），否則讀檔
function M.lines(file)
  local b = vim.fn.bufnr(file)
  if b ~= -1 and vim.api.nvim_buf_is_loaded(b) then
    return vim.api.nvim_buf_get_lines(b, 0, -1, false)
  end
  local ok, lines = pcall(vim.fn.readfile, file)
  return ok and lines or {}
end

function M.is_python(file)
  return file:match("%.pyi?$") ~= nil
end

---------------------------------------------------------------- 專案外的程式碼
--
-- 往下追時 pyright 會一路鑽進 threading.py、typeshed，clangd 會鑽進 libc 標頭。
-- 那些節點照樣列出來，但不自動往下展開（要看就按 <Tab>）。

local VENDORED = { "site-packages", "dist-packages", "typeshed", "node_modules" }

--- 這個 client 認定的專案根目錄
function M.roots(client_id)
  local client = vim.lsp.get_client_by_id(client_id)
  local out = {}
  if client then
    for _, f in ipairs(client.workspace_folders or {}) do out[#out + 1] = uri_to_path(f.uri) end
    if #out == 0 and client.root_dir then out[1] = client.root_dir end
  end
  if #out == 0 then out[1] = vim.fn.getcwd() end
  return out
end

function M.is_external(client_id, file)
  local f = vim.fs.normalize(file)
  for _, seg in ipairs(VENDORED) do
    if f:find("/" .. seg .. "/", 1, true) then return true end
  end
  for _, r in ipairs(M.roots(client_id)) do
    if vim.fs.relpath(vim.fs.normalize(r), f) then return false end
  end
  return true
end

---------------------------------------------------------------- 游標不在名字上

local DEF_TYPES = {
  function_definition = true, class_definition = true,
  function_declaration = true, method_definition = true, method_declaration = true,
  function_item = true, class_specifier = true, struct_specifier = true,
}

local function ts_name(node)
  local name = node:field("name")[1]
  if name then return name end
  local d = node:field("declarator")[1]
  while d do
    local t = d:type()
    if t == "qualified_identifier" then
      d = d:field("name")[1]
    elseif t:match("identifier$") or t == "destructor_name" or t == "operator_name" then
      return d
    else
      d = d:field("declarator")[1]
    end
  end
end

--- 有 treesitter parser 時（C 是內建的）用語法樹找外層的函式
local function ts_enclosing(bufnr, row, col)
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr, nil, { error = false })
  if not ok or not parser then return nil end
  parser:parse()
  local node = vim.treesitter.get_node({ bufnr = bufnr, pos = { row, col }, ignore_injections = true })
  while node do
    if DEF_TYPES[node:type()] then
      local name = ts_name(node)
      if name then
        local r, c = name:start()
        return { row = r, col = c }
      end
    end
    node = node:parent()
  end
end

local function py_def(line)
  local ind, s = line:match("^(%s*)def%s+()[%a_]")
  if not ind then ind, s = line:match("^(%s*)async%s+def%s+()[%a_]") end
  if not ind then ind, s = line:match("^(%s*)class%s+()[%a_]") end
  return ind, s
end

--- 沒有 Python parser（nvim 沒內建）時看縮排：往上找第一個縮排比較淺的 def / class
local function py_enclosing(lines, row)
  -- 在 decorator 上：往下找它裝飾的那個 def
  if (lines[row] or ""):match("^%s*@") then
    for i = row + 1, math.min(#lines, row + 20) do
      local _, s = py_def(lines[i])
      if s then return { row = i - 1, col = s - 1 } end
    end
  end
  local limit = math.huge
  for i = row, 1, -1 do
    local l = lines[i]
    local ind, s = py_def(l)
    if ind and (i == row or #ind < limit) then return { row = i - 1, col = s - 1 } end
    if not l:match("^%s*$") and not l:match("^%s*#") then
      limit = math.min(limit, #l:match("^%s*"))
    end
    if limit == 0 then return nil end   -- 已經在模組層級
  end
end

--- 游標所在的函式 / class 名字的位置（0-based）
function M.enclosing(bufnr, row, col)
  local pos = ts_enclosing(bufnr, row, col)
  if pos then return pos end
  if vim.bo[bufnr].filetype == "python" or M.is_python(vim.api.nvim_buf_get_name(bufnr)) then
    return py_enclosing(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), row + 1)
  end
end

local function position_params(client, uri, lines, pos)
  local line = lines[pos.row + 1] or ""
  local ok, ch = pcall(vim.str_utfindex, line, client.offset_encoding or "utf-16", pos.col, false)
  return { textDocument = { uri = uri }, position = { line = pos.row, character = ok and ch or pos.col } }
end

--- LSP CallHierarchyItem -> 這個 plugin 的位置表示
function M.item_pos(item)
  local r = item.selectionRange or item.range or { start = { line = 0, character = 0 } }
  return {
    file = uri_to_path(item.uri),
    lnum = r.start.line + 1,
    col = r.start.character + 1,
  }
end

--- 在游標處建立 call hierarchy 起點；cb(err, item, client_id)
--- 游標不在名字上（在 def 關鍵字、decorator、函式內部）時，改追外層的那個函式：
--- pyright 只認名字，游標停在 def 上會什麼都拿不到。
function M.prepare(bufnr, win, cb)
  local client = M.pick_client(bufnr)
  if not client then
    cb(M.no_client_reason(bufnr))
    return
  end
  local params = vim.lsp.util.make_position_params(win or 0, client.offset_encoding)
  local cursor = vim.api.nvim_win_get_cursor(win or 0)   -- 回應回來時目前視窗可能已經換了
  M.provider(client.id, M.methods.prepare, params, function(err, result)
    if err then return cb(err) end
    if result and result[1] then return cb(nil, result[1], client.id) end

    local pos = M.enclosing(bufnr, cursor[1] - 1, cursor[2])
    if not pos then return cb("游標下沒有可以追的符號") end
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    M.provider(client.id, M.methods.prepare, position_params(client, params.textDocument.uri, lines, pos),
      function(err2, r2)
        if err2 then return cb(err2) end
        if not (r2 and r2[1]) then return cb("游標下沒有可以追的符號") end
        cb(nil, r2[1], client.id)
      end)
  end)
end

--- Python 的建構子：`Store(path)` 這個呼叫 pyright 算在 class 身上，不算在 __init__。
--- 往上追 __init__ / __new__ 時改追它所屬的 class，不然永遠是空的。
--- cb(item)：換得到就是 class 的 item，換不到就原樣奉還
function M.for_direction(client_id, item, direction, cb)
  local file = uri_to_path(item.uri)
  if direction ~= "incoming" or not M.is_python(file) or (item.name ~= "__init__" and item.name ~= "__new__") then
    return cb(item)
  end
  local lines = M.lines(file)
  local row = (item.selectionRange or item.range).start.line + 1
  local def_indent = #((lines[row] or ""):match("^%s*"))
  for i = row - 1, 1, -1 do
    local ind, s = lines[i]:match("^(%s*)class%s+()[%a_]")
    if ind and #ind < def_indent then
      local client = vim.lsp.get_client_by_id(client_id) or {}
      M.provider(client_id, M.methods.prepare, position_params(client, item.uri, lines, { row = i - 1, col = s - 1 }),
        function(err, r)
          cb((not err and r and r[1]) or item)
        end)
      return
    end
  end
  cb(item)
end

--- 拿某個 item 的上游/下游；cb(err, edges)
--- edges = { { item = <CallHierarchyItem>, ranges = { {lnum, col}, ... } }, ... }
--- ranges 是「呼叫點」的位置：
---   incoming 時呼叫點在 caller（也就是 item）的檔案裡
---   outgoing 時呼叫點在你目前這個函式的檔案裡
function M.calls(client_id, direction, item, cb)
  local method = direction == "incoming" and M.methods.incoming or M.methods.outgoing
  M.provider(client_id, method, { item = item }, function(err, result)
    if err then return cb(err) end
    local edges = {}
    for _, c in ipairs(result or {}) do
      local target = direction == "incoming" and c.from or c.to
      if target then
        local ranges = {}
        for _, r in ipairs(c.fromRanges or {}) do
          ranges[#ranges + 1] = { lnum = r.start.line + 1, col = r.start.character + 1 }
        end
        edges[#edges + 1] = { item = target, ranges = ranges }
      end
    end
    cb(nil, edges)
  end)
end

---------------------------------------------------------------- 非呼叫的引用

local opened = {}   -- "client_id uri" -> 還有幾個請求在用

--- clangd 只對 didOpen 過的檔案回答 references，但鏈上的函式多半在你沒開的檔案裡。
--- 這裡只對 server 暫時開檔（不建 nvim buffer），回傳用完要呼叫的關檔函式。
local function ensure_open(client_id, uri)
  local client = vim.lsp.get_client_by_id(client_id)
  local path = uri_to_path(uri)
  local function attached()
    local b = vim.fn.bufnr(path)
    return b ~= -1 and client.attached_buffers[b] ~= nil
  end
  if not client or attached() then return function() end end

  local key = client_id .. " " .. uri
  if not opened[key] then
    local fd = io.open(path, "rb")
    if not fd then return function() end end
    local text = fd:read("*a")
    fd:close()
    client:notify("textDocument/didOpen", { textDocument = {
      uri = uri, languageId = vim.filetype.match({ filename = path }) or "", version = 0, text = text,
    } })
  end
  opened[key] = (opened[key] or 0) + 1

  return function()
    opened[key] = opened[key] - 1
    if opened[key] > 0 then return end
    opened[key] = nil
    -- 等待期間使用者自己開了這個檔的話就不能關，不然那個 buffer 的 LSP 會壞掉
    if not client:is_stopped() and not attached() then
      client:notify("textDocument/didClose", { textDocument = { uri = uri } })
    end
  end
end

--- 所有提到這個函式的地方（不含宣告與定義）；cb(err, { { file, lnum, col }, ... })
function M.references(client_id, item, cb)
  local release = ensure_open(client_id, item.uri)
  M.provider(client_id, M.methods.references, {
    textDocument = { uri = item.uri },
    position = (item.selectionRange or item.range).start,
    context = { includeDeclaration = false },
  }, function(err, result)
    release()
    if err then return cb(err) end
    local out = {}
    for _, r in ipairs(result or {}) do
      out[#out + 1] = {
        file = uri_to_path(r.uri),
        lnum = r.range.start.line + 1,
        col = r.range.start.character + 1,
      }
    end
    cb(nil, out)
  end)
end

return M
