-- cheatsheet.ui — 速查表浮動視窗
local cs = require("cheatsheet")

local M = {}

M.win = nil
M.buf = nil
M.current = nil    -- { name, pattern }

function M.close()
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_win_close(M.win, true)
  end
  M.win, M.buf, M.current = nil, nil, nil
end

--- 下一份 / 上一份速查表（<Tab> / <S-Tab>）
function M.cycle(delta)
  local sheets = cs.list()
  if #sheets == 0 or not M.current then return end
  local idx = 1
  for i, s in ipairs(sheets) do
    if s.name == M.current.name then idx = i end
  end
  local nxt = sheets[((idx - 1 + delta) % #sheets) + 1]
  M.open(nxt.name)
end

function M.open(name, pattern)
  local sheet = cs.get(name)
  if not sheet then
    vim.notify("cheatsheet: 沒有這份速查表 " .. tostring(name), vim.log.levels.WARN)
    return nil
  end
  local lines = cs.filter(cs.lines(name), pattern)

  if not (M.buf and vim.api.nvim_buf_is_valid(M.buf)) then
    M.buf = vim.api.nvim_create_buf(false, true)
    vim.bo[M.buf].bufhidden = "hide"
    M.set_keymaps(M.buf)
  end
  vim.bo[M.buf].modifiable = true
  vim.api.nvim_buf_set_lines(M.buf, 0, -1, false, lines)
  vim.bo[M.buf].modifiable = false
  vim.bo[M.buf].filetype = "markdown"
  M.current = { name = name, pattern = pattern }

  local cfg = cs.config.window
  local width = math.max(40, math.floor(vim.o.columns * cfg.width))
  local height = math.max(5, math.floor(vim.o.lines * cfg.height))
  if not (M.win and vim.api.nvim_win_is_valid(M.win)) then
    M.win = vim.api.nvim_open_win(M.buf, true, {
      relative = "editor",
      width = width,
      height = height,
      row = math.floor((vim.o.lines - height) / 2) - 1,
      col = math.floor((vim.o.columns - width) / 2),
      style = "minimal",
      border = cfg.border,
    })
    vim.wo[M.win].wrap = false
    vim.wo[M.win].cursorline = true
    vim.wo[M.win].conceallevel = 2
  end
  vim.api.nvim_win_set_config(M.win, {
    title = string.format(" %s — %s%s ", sheet.name, sheet.title or "",
      pattern and pattern ~= "" and ("  [過濾: " .. pattern .. "]") or ""),
    title_pos = "center",
    footer = " f 過濾 · F 清除過濾 · <Tab> 換一份 · e 編輯 · q 關 ",
    footer_pos = "center",
  })
  pcall(vim.api.nvim_win_set_cursor, M.win, { 1, 0 })
  return M.win, M.buf
end

function M.set_keymaps(buf)
  local function map(lhs, fn)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true })
  end
  map("q", M.close)
  map("<Esc>", M.close)
  map("<Tab>", function() M.cycle(1) end)
  map("<S-Tab>", function() M.cycle(-1) end)
  map("f", function()
    vim.ui.input({ prompt = "過濾關鍵字: ", default = M.current and M.current.pattern or "" }, function(p)
      if p ~= nil and M.current then M.open(M.current.name, p) end
    end)
  end)
  map("F", function()
    if M.current then M.open(M.current.name, nil) end
  end)
  map("e", function()
    local sheet = M.current and cs.get(M.current.name)
    if not sheet then return end
    M.close()
    vim.cmd.edit(vim.fn.fnameescape(sheet.path))
  end)
end

return M
