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

local function uri_to_path(uri)
  return vim.uri_to_fname(uri)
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
function M.prepare(bufnr, win, cb)
  local client = M.pick_client(bufnr)
  if not client then
    cb("這個 buffer 沒有支援 call hierarchy 的 LSP client（clangd 起來了嗎？）")
    return
  end
  local params = vim.lsp.util.make_position_params(win or 0, client.offset_encoding)
  M.provider(client.id, M.methods.prepare, params, function(err, result)
    if err then return cb(err) end
    if not result or vim.tbl_isempty(result) then
      return cb("游標下沒有可以追的符號")
    end
    cb(nil, result[1], client.id)
  end)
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
