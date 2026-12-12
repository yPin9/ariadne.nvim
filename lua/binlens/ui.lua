-- binlens.ui — 結果 buffer 與導航鍵位
local bl = require("binlens")
local disasm = require("binlens.disasm")
local symbols = require("binlens.symbols")

local M = {}

M.bufs = {}     -- kind -> bufnr
M.meta = {}     -- bufnr -> { kind, list }

local function ensure_win(buf)
  local win = vim.fn.bufwinid(buf)
  if win ~= -1 then
    vim.api.nvim_set_current_win(win)
    return win
  end
  vim.cmd(bl.config.window.split)
  win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = true
  return win
end

--- 開（或重用）某一類 buffer
function M.open(kind, header, lines, opts)
  opts = opts or {}
  local buf = M.bufs[kind]
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    buf = vim.api.nvim_create_buf(false, true)
    M.bufs[kind] = buf
    pcall(vim.api.nvim_buf_set_name, buf, "binlens://" .. kind)
    vim.bo[buf].buftype = "nofile"
    vim.bo[buf].swapfile = false
    vim.bo[buf].bufhidden = "hide"
    if bl.config.keymaps then M.set_keymaps(buf, kind) end
  end
  vim.bo[buf].filetype = opts.filetype or "binlens"
  M.meta[buf] = { kind = kind, list = opts.list, header = header }

  vim.bo[buf].modifiable = true
  local body = vim.list_extend({ header, string.rep("─", math.min(#header + 8, 100)) }, lines)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, body)
  vim.bo[buf].modifiable = false

  local ns = vim.api.nvim_create_namespace("binlens")
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { end_row = 1, hl_group = "Title" })

  local win = ensure_win(buf)
  pcall(vim.api.nvim_win_set_cursor, win, { 3, 0 })
  return buf, win
end

M.HEADER_LINES = 2

--- 填滿 binlens://asm/<from>-<to>/<path>（xrefs 的 quickfix 跳過來時由 BufReadCmd 呼叫）
function M.load_asm(buf)
  local from, to, path = vim.api.nvim_buf_get_name(buf):match("^binlens://asm/0x(%x+)%-0x(%x+)/(.+)$")
  if not from then return end
  from, to = tonumber(from, 16), tonumber(to, 16)

  -- 清單可能是換 binary 之前留下的：掛回它所屬的那個，<CR> / x / X 才不會查錯檔案
  if not bl.target or vim.fn.fnamemodify(bl.target.path, ":p") ~= path then bl.attach(path) end

  local lines, err = disasm.of_range(path, from, to, bl.config.objdump_args)
  if not lines then
    vim.notify("binlens: " .. tostring(err), vim.log.levels.ERROR)
    lines = {}
  end
  local header = string.format("%s  ·  0x%x .. 0x%x  ·  <CR> 跟著 call 走 · x hex · X xrefs · q 關",
    vim.fn.fnamemodify(path, ":t"), from, to)

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false,
    vim.list_extend({ header, string.rep("─", 100) }, lines))
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false
  vim.bo[buf].bufhidden = "unload"   -- 回來時重新載入，patch 過的內容才會是新的
  vim.bo[buf].filetype = "asm"
  if bl.config.keymaps then M.set_keymaps(buf, "disasm") end
end

--- 游標那一行（扣掉標頭）
function M.cursor_line(buf)
  local win = vim.fn.bufwinid(buf or vim.api.nvim_get_current_buf())
  if win == -1 then return nil, nil end
  local row = vim.api.nvim_win_get_cursor(win)[1]
  if row <= M.HEADER_LINES then return nil, row end
  local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
  return line, row
end

--- symbols buffer：游標所在的符號
function M.symbol_at_cursor(buf)
  local meta = M.meta[buf]
  local _, row = M.cursor_line(buf)
  if not (meta and meta.list and row) then return nil end
  return meta.list[row - M.HEADER_LINES]
end

function M.set_keymaps(buf, kind)
  local function map(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end

  map("q", "<cmd>close<cr>", "關掉這個視窗")

  if kind == "symbols" then
    map("<CR>", function()
      local s = M.symbol_at_cursor(buf)
      if s then bl.disasm_view(s.name) end
    end, "反組譯這個符號")
    map("x", function()
      local s = M.symbol_at_cursor(buf)
      if s then bl.hex_at(s.addr) end
    end, "跳到這個符號的位元組")
    map("X", function()
      local s = M.symbol_at_cursor(buf)
      if not s then return end
      local n = bl.xrefs_qf(s.addr)
      vim.notify(string.format("binlens: %d 個地方 call/jmp 到 %s", n, s.name))
      if n > 0 then vim.cmd("copen") end
    end, "誰呼叫這個符號")
    map("f", function()
      vim.ui.input({ prompt = "過濾符號: " }, function(p)
        if p ~= nil then bl.symbols_view(p) end
      end)
    end, "過濾")
    map("y", function()
      local s = M.symbol_at_cursor(buf)
      if s then
        vim.fn.setreg("+", s.name)
        vim.notify("binlens: 已複製 " .. s.name)
      end
    end, "複製符號名")

  elseif kind == "disasm" then
    map("<CR>", function()
      local line = M.cursor_line(buf)
      if not line then return end
      local t = disasm.target_of(line)
      if not t then
        vim.notify("binlens: 這一行沒有 call/jmp 目標")
        return
      end
      bl.disasm_view(t.name or t.addr)
    end, "跟著 call/jmp 走")
    map("<BS>", function() bl.back() end, "退回上一個")
    map("x", function()
      local line = M.cursor_line(buf)
      local addr = line and disasm.addr_of(line)
      if addr then bl.hex_at(addr) end
    end, "這一行的位元組")
    map("X", function()
      local line = M.cursor_line(buf)
      local addr = line and disasm.addr_of(line)
      if not addr then return end
      local n = bl.xrefs_qf(addr)
      vim.notify(string.format("binlens: %d 個地方跳到 0x%x", n, addr))
      if n > 0 then vim.cmd("copen") end
    end, "誰跳到這一行")
    map("s", function()
      local t = bl.require_target()
      if t then bl.symbols_view() end
    end, "回符號表")

  elseif kind == "sections" then
    map("x", function()
      local line = M.cursor_line(buf)
      if not line then return end
      local addr = line:match("0x(%x+)")
      if addr then bl.hex_at(tonumber(addr, 16)) end
    end, "跳到這個 section")
  end
end

return M
