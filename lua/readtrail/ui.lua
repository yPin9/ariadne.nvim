-- readtrail.ui — 軌跡清單浮動視窗
local rt = require("readtrail")

local M = {}

local KEYS = "<CR> 跳 · o 分割開 · dd 刪 · r 註記 · t tag · J/K 搬 · q 關 · Q quickfix · x 匯出"

local function fmt(i, e)
  local loc = string.format("%s:%d", e.file, e.lnum)
  local line = string.format("%2d  [%s] %s%s", i, e.tag, loc, rt.is_stale(e) and "  ⚠ 可能已失效" or "")
  if e.note ~= "" then
    line = line .. "  — " .. e.note
  elseif e.text ~= "" then
    line = line .. "  " .. e.text
  end
  return line
end

local function render(buf)
  local entries = rt.list()
  local lines = {}
  if #entries == 0 then
    lines = { "（還沒有軌跡點。游標放在關鍵行，按 :ReadtrailAdd 記第一個）" }
  else
    for i, e in ipairs(entries) do
      lines[i] = fmt(i, e)
    end
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false

  -- 上色：序號 / tag / 位置
  local ns = vim.api.nvim_create_namespace("readtrail_ui")
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for i = 1, #entries do
    local l = lines[i]
    vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = 4, hl_group = "Number" })
    local s, e2 = l:find("%[.-%]")
    if s then
      vim.api.nvim_buf_set_extmark(buf, ns, i - 1, s - 1, { end_col = e2, hl_group = "Type" })
    end
    local ns2, ne2 = l:find("—.*$")
    if ns2 then
      vim.api.nvim_buf_set_extmark(buf, ns, i - 1, ns2 - 1, { end_col = ne2, hl_group = "Comment" })
    end
  end
end

--- 這個清單的視窗（如果開著）
M.win = nil
M.buf = nil

function M.close()
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_win_close(M.win, true)
  end
  M.win, M.buf = nil, nil
end

function M.open()
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_set_current_win(M.win)
    return M.win
  end

  local cfgw = rt.config.window
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "readtrail"

  local width = math.max(40, math.floor(vim.o.columns * cfgw.width))
  local height = math.max(3, math.floor(vim.o.lines * cfgw.height))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = cfgw.border,
    title = " readtrail: " .. vim.fn.fnamemodify(rt.state().root, ":t") .. " ",
    title_pos = "center",
    footer = " " .. KEYS .. " ",
    footer_pos = "center",
  })
  vim.wo[win].cursorline = true
  M.win, M.buf = win, buf
  rt.check()
  render(buf)

  local function cur()
    local i = vim.api.nvim_win_get_cursor(win)[1]
    return rt.list()[i] and i or nil
  end

  -- desc 一定要寫：keyhint.nvim 的 g? 就是靠它列出「這個視窗能按什麼」
  local function map(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end

  map("q", M.close, "關掉清單")
  map("<Esc>", M.close, "關掉清單")
  map("<CR>", function()
    local i = cur()
    if not i then return end
    M.close()
    rt.jump(i)
  end, "跳到這個軌跡點")
  map("o", function()
    local i = cur()
    if not i then return end
    M.close()
    vim.cmd("split")
    rt.jump(i)
  end, "在分割視窗開這個點")
  map("dd", function()
    local i = cur()
    if not i then return end
    rt.remove(i)
    render(buf)
  end, "刪掉這一筆")
  map("r", function()
    local i = cur()
    if not i then return end
    vim.ui.input({ prompt = "註記: ", default = rt.list()[i].note }, function(note)
      if note then
        rt.set_note(i, note)
        render(buf)
      end
    end)
  end, "改這筆的註記")
  map("t", function()
    local i = cur()
    if not i then return end
    vim.ui.input({ prompt = "tag: ", default = rt.list()[i].tag }, function(tag)
      if tag and tag ~= "" then
        rt.set_tag(i, tag)
        render(buf)
      end
    end)
  end, "改這筆的 tag")
  map("K", function()
    local i = cur()
    if not i then return end
    local j = rt.move(i, -1)
    render(buf)
    if j then vim.api.nvim_win_set_cursor(win, { j, 0 }) end
  end, "往上搬一格")
  map("J", function()
    local i = cur()
    if not i then return end
    local j = rt.move(i, 1)
    render(buf)
    if j then vim.api.nvim_win_set_cursor(win, { j, 0 }) end
  end, "往下搬一格")
  map("Q", function()
    M.close()
    rt.to_quickfix()
  end, "整條軌跡灌進 quickfix")
  map("x", function()
    local path = require("readtrail.export").write()
    if path then vim.notify("readtrail: 已匯出 " .. path) end
  end, "匯出 markdown 讀碼筆記")

  return win
end

--- 給測試用：不開視窗，只要渲染後的文字
function M.lines()
  local entries = rt.list()
  local out = {}
  for i, e in ipairs(entries) do
    out[i] = fmt(i, e)
  end
  return out
end

return M
