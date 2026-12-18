-- ariadne.navigation — LSP 掛上就能 gd 跳定義、Ctrl-o 跳回來
--
-- 以前這些鍵只寫在 example-config.lua，用 install.sh 裝的人按 gd 只會跳到檔內第一次出現的地方。
-- 這裡的規則：
--   - LspAttach 時綁 buffer-local 的鍵；server 不支援的功能不綁（按下去才報錯不如一開始就沒有）
--   - 同一個 buffer 掛了好幾個 client：任何一個支援就綁；LspDetach 後剩下的都不支援才拿掉
--   - 鍵已經有人綁了（你的設定、別的外掛）就不動；override_existing = true 才蓋
--   - nvim 0.11+ 內建的 grr / gri / grt / K 已經是同一件事：不重綁，只登記成「這裡能用」
--   - 只拿掉自己綁的：鍵後來被別人換掉了就留著
--   - keyhint 的提示從這裡的 actions 長出來，提示和實際行為是同一份資料
local M = {}

local api = vim.api

local DEF = "textDocument/definition"

--- name 也是設定裡 keymaps 的 key。native = nvim 內建同功能鍵位的 desc（認得出來就不重綁）
M.actions = {
  { name = "definition", method = DEF, desc = "跳到定義（Ctrl-o 回來）",
    fn = function() vim.lsp.buf.definition() end },
  { name = "declaration", method = "textDocument/declaration", desc = "跳到宣告",
    fn = function() vim.lsp.buf.declaration() end },
  { name = "references", method = "textDocument/references", desc = "所有引用（進 quickfix）",
    native = "vim.lsp.buf.references()", fn = function() vim.lsp.buf.references() end },
  { name = "implementation", method = "textDocument/implementation", desc = "跳到實作",
    native = "vim.lsp.buf.implementation()", fn = function() vim.lsp.buf.implementation() end },
  { name = "type_definition", method = "textDocument/typeDefinition", desc = "跳到型別定義",
    native = "vim.lsp.buf.type_definition()", fn = function() vim.lsp.buf.type_definition() end },
  { name = "hover", method = "textDocument/hover", desc = "函式說明與型別（hover）",
    native = "vim.lsp.buf.hover()", fn = function() vim.lsp.buf.hover() end },
  { name = "vsplit_definition", method = DEF, desc = "右邊開垂直分割看定義",
    fn = function() M.split_definition("vsplit") end },
  { name = "split_definition", method = DEF, desc = "下面開水平分割看定義",
    fn = function() M.split_definition("split") end },
}

local by_name = {}
for _, a in ipairs(M.actions) do by_name[a.name] = a end

M.defaults = {
  enabled = true,
  override_existing = false,   -- true = 你或別的外掛綁過的鍵也蓋掉（只在有 LSP 的 buffer）
  keymaps = {                  -- 任一個設 false 就不綁
    definition = "gd",
    declaration = "gD",
    references = "grr",
    implementation = "gri",
    type_definition = "gy",
    hover = "K",
    vsplit_definition = "<leader>vd",
    split_definition = "<leader>sd",
  },
  -- 這些 filetype 不綁（就算有 LSP 掛上去）：說明文件與這套外掛自己的視窗
  exclude_filetypes = {
    "help", "qf", "hexpeek", "binlens", "asm", "callchain", "codemap", "readtrail",
    "cheatsheet", "keyhint", "keyhint-help", "keyhint-palette",
  },
}

M.config = vim.deepcopy(M.defaults)
M.configured = false

--- owned[buf][name] = 我們綁下去的 lhs（拿掉時只拿自己的）
M.owned = {}

local GROUP = "ariadne.navigation"

---------------------------------------------------------------- 判斷

function M.lhs(name)
  local l = M.config.keymaps[name]
  if type(l) ~= "string" or l == "" then return nil end
  return l
end

local function excluded(buf)
  if not api.nvim_buf_is_valid(buf) then return true end
  local bt = vim.bo[buf].buftype
  if bt ~= "" and bt ~= "acwrite" then return true end   -- help / terminal / nofile / prompt
  return vim.tbl_contains(M.config.exclude_filetypes, vim.bo[buf].filetype)
end
M.excluded = excluded

--- buf 上有沒有 client 支援 method；skip = 正在 detach 的那個 client id
function M.supports(buf, method, skip)
  for _, c in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    if c.id ~= skip and c:supports_method(method, buf) then return true end
  end
  return false
end

--- buf 裡 lhs 實際綁的是什麼（buffer-local 優先，否則全域）；沒綁回傳 nil
local function map_of(buf, lhs)
  local m = api.nvim_buf_call(buf, function() return vim.fn.maparg(lhs, "n", false, true) end)
  if type(m) == "table" and m.lhs then return m end
  return nil
end

local function is_ours(buf, a, m)
  local own = M.owned[buf]
  return own ~= nil and own[a.name] ~= nil and m ~= nil and m.buffer == 1 and m.desc == a.desc
end

--- 這個動作在 buf 裡現在按得到嗎（keyhint 用這個決定要不要顯示）
function M.available(buf, name)
  if buf == nil or buf == 0 then buf = api.nvim_get_current_buf() end
  local a, lhs = by_name[name], M.lhs(name)
  if not (M.config.enabled and a and lhs) or excluded(buf) then return false end
  if not M.supports(buf, a.method) then return false end
  local m = map_of(buf, lhs)
  return m ~= nil and (is_ours(buf, a, m) or (a.native ~= nil and m.desc == a.native))
end

---------------------------------------------------------------- 綁 / 拿掉

local function unmap(buf, a)
  local own = M.owned[buf]
  local lhs = own and own[a.name]
  if not lhs then return end
  own[a.name] = nil
  if not api.nvim_buf_is_valid(buf) then return end
  local m = map_of(buf, lhs)
  -- 還是我們那一條才拿掉；被別人換掉了就留著
  if m and m.buffer == 1 and m.desc == a.desc then pcall(vim.keymap.del, "n", lhs, { buffer = buf }) end
end

--- 依 buf 現在掛著的 client 重新決定每個鍵。skip = 正在 detach 的 client id
function M.refresh(buf, skip)
  if not api.nvim_buf_is_valid(buf) then
    M.owned[buf] = nil
    return
  end
  local off = not M.config.enabled or excluded(buf)
  M.owned[buf] = M.owned[buf] or {}
  local own = M.owned[buf]
  for _, a in ipairs(M.actions) do
    local lhs = M.lhs(a.name)
    if own[a.name] and own[a.name] ~= lhs then unmap(buf, a) end   -- 換了鍵
    -- 記著是我們的，但鍵已經被清掉或換掉了：不再算我們的（被換掉的就留給對方）
    if own[a.name] and not is_ours(buf, a, map_of(buf, own[a.name])) then own[a.name] = nil end
    local want = not off and lhs ~= nil and M.supports(buf, a.method, skip)
    if not want then
      unmap(buf, a)
    elseif not own[a.name] then
      local m = map_of(buf, lhs)
      local native = m and a.native and m.desc == a.native
      if not native and (m == nil or M.config.override_existing) then
        vim.keymap.set("n", lhs, a.fn, { buffer = buf, desc = a.desc, silent = true })
        own[a.name] = lhs
      end
    end
  end
  if next(own) == nil then M.owned[buf] = nil end
end

--- 拿掉所有我們綁的鍵（重新 setup 或關掉時）
function M.clear()
  for buf, own in pairs(M.owned) do
    for name in pairs(own) do unmap(buf, by_name[name]) end
  end
  M.owned = {}
end

---------------------------------------------------------------- 分割視窗看定義

local function dedupe(items)
  local seen, out = {}, {}
  for _, it in ipairs(items or {}) do
    local k = string.format("%s:%d:%d", it.filename or it.bufnr or "?", it.lnum or 0, it.col or 0)
    if not seen[k] then
      seen[k] = true
      out[#out + 1] = it
    end
  end
  return out
end
M._dedupe = dedupe

local function item_label(it)
  local name = it.filename and vim.fn.fnamemodify(it.filename, ":~:.") or ("buffer " .. tostring(it.bufnr))
  return string.format("%s:%d  %s", name, it.lnum or 0, vim.trim(it.text or ""))
end

--- 在 origin 視窗旁邊開 cmd（"vsplit" 開在右邊 / "split" 開在下面）並跳到 item。
--- 原本的視窗不動；新視窗的 jumplist 從原視窗複製過來，Ctrl-o 回到呼叫的地方。
function M.open_split(cmd, item, origin)
  if origin and api.nvim_win_is_valid(origin) then api.nvim_set_current_win(origin) end
  local before = api.nvim_get_current_win()
  vim.cmd("normal! m'")
  vim.cmd("rightbelow " .. cmd)
  local win = api.nvim_get_current_win()
  local ok, err = pcall(function()
    local target = item.bufnr
    if not (target and api.nvim_buf_is_valid(target)) then
      assert(item.filename and item.filename ~= "", "位置沒有檔名")
      vim.cmd.edit(vim.fn.fnameescape(item.filename))
    elseif target ~= api.nvim_win_get_buf(win) then
      vim.bo[target].buflisted = true
      api.nvim_win_set_buf(win, target)
    end
    local last = api.nvim_buf_line_count(api.nvim_win_get_buf(win))
    api.nvim_win_set_cursor(win, { math.min(math.max(item.lnum or 1, 1), last), math.max((item.col or 1) - 1, 0) })
    vim.cmd("normal! zv")
  end)
  if not ok then
    -- 打不開就把剛開的視窗收掉，不留一個空的分割
    if win ~= before and api.nvim_win_is_valid(win) then pcall(api.nvim_win_close, win, true) end
    vim.notify("ariadne: 打不開定義 " .. tostring(err), vim.log.levels.ERROR)
    return nil
  end
  return win
end

--- <leader>vd / <leader>sd：等 server 回來才開視窗，所以找不到定義時不會留下空的分割；
--- 有好幾個定義（或好幾個 client 回了同一個）時先去重，再讓你選一個
function M.split_definition(cmd)
  local buf, origin = api.nvim_get_current_buf(), api.nvim_get_current_win()
  if not M.supports(buf, DEF) then
    vim.notify("ariadne: 這個 buffer 沒有支援「跳到定義」的 LSP", vim.log.levels.WARN)
    return
  end
  local ok, err = pcall(vim.lsp.buf.definition, {
    on_list = function(what)
      local items = dedupe(what.items)
      if #items == 0 then
        vim.notify("ariadne: 找不到定義", vim.log.levels.INFO)
      elseif #items == 1 then
        M.open_split(cmd, items[1], origin)
      else
        vim.ui.select(items, { prompt = "有好幾個定義，選一個：", format_item = item_label }, function(it)
          if it then M.open_split(cmd, it, origin) end
        end)
      end
    end,
  })
  if not ok then vim.notify("ariadne: " .. tostring(err), vim.log.levels.WARN) end
end

---------------------------------------------------------------- keyhint

--- 中間層前綴（<leader>v、<leader>s）要有群組才會出現在提示裡
M.group_desc = {
  ["<leader>v"] = "垂直分割（右邊開）",
  ["<leader>s"] = "水平分割（下面開）",
}

--- 給 keyhint 的登錄項目。只顯示（keys），實際的鍵是上面 LspAttach 綁的；
--- cond 每次顯示時看目前的 buffer，所以沒 LSP / server 不支援 / 鍵被別人拿走時就不出現
function M.keyhint_spec()
  if not M.config.enabled then return {} end
  local out, groups = {}, {}
  for _, a in ipairs(M.actions) do
    local lhs = M.lhs(a.name)
    if lhs then
      out[#out + 1] = {
        lhs = lhs, desc = a.desc, keys = lhs, source = "navigation",
        cond = function() return M.available(0, a.name) end,
      }
      local tokens = require("keyhint.registry").split(lhs)
      for i = 2, #tokens - 1 do
        local prefix = table.concat(tokens, "", 1, i)
        groups[prefix] = groups[prefix] or {}
        table.insert(groups[prefix], a.name)
      end
    end
  end
  for prefix, names in pairs(groups) do
    out[#out + 1] = {
      lhs = prefix, group = true, source = "navigation", desc = M.group_desc[prefix] or "LSP 導航",
      cond = function()
        for _, n in ipairs(names) do
          if M.available(0, n) then return true end
        end
        return false
      end,
    }
  end
  return out
end

--- 加進 keyhint 的登錄表；已經有人登錄的群組（例如 <leader>c callchain）不要蓋掉
function M.register(reg)
  reg.remove(function(e) return e.source == "navigation" end)
  reg.add(vim.tbl_filter(function(e)
    return not (e.group and reg.find(e.lhs))
  end, M.keyhint_spec()))
end

--- keyhint 已經設定好了的話，把舊的導航項目換成新的
function M.sync_keyhint()
  local reg = package.loaded["keyhint.registry"]
  if not reg or #reg.entries == 0 then return end
  M.register(reg)
  local kh = package.loaded["keyhint"]
  if kh and kh.install_prefixes then kh.install_prefixes() end
end

---------------------------------------------------------------- setup

--- opts 見 M.defaults；false 等於 { enabled = false }。重複呼叫只會留一組 autocmd
function M.setup(opts)
  if opts == false then opts = { enabled = false } end
  M.clear()
  M.config = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  M.configured = true
  local group = api.nvim_create_augroup(GROUP, { clear = true })

  if M.config.enabled then
    api.nvim_create_autocmd("LspAttach", {
      group = group, desc = "ariadne: 綁 LSP 導航鍵",
      callback = function(ev) M.refresh(ev.buf) end,
    })
    api.nvim_create_autocmd("LspDetach", {
      group = group, desc = "ariadne: 拿掉不再支援的導航鍵",
      callback = function(ev) M.refresh(ev.buf, ev.data and ev.data.client_id) end,
    })
    -- 同一個 buffer 換成 hexpeek 之類的檢視時拿掉
    api.nvim_create_autocmd("FileType", {
      group = group,
      callback = function(ev)
        if M.owned[ev.buf] or #vim.lsp.get_clients({ bufnr = ev.buf }) > 0 then M.refresh(ev.buf) end
      end,
    })
    api.nvim_create_autocmd("BufWipeout", {
      group = group,
      callback = function(ev) M.owned[ev.buf] = nil end,
    })
    -- setup 之前就掛上的 client（lazy 晚載入、:Lazy reload）
    for _, c in ipairs(vim.lsp.get_clients()) do
      for buf in pairs(c.attached_buffers or {}) do M.refresh(buf) end
    end
  end

  M.sync_keyhint()
  return M
end

return M
