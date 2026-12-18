-- callchain.ui — 側欄樹視窗
local cc = require("callchain")
local tree = require("callchain.tree")

local M = {}

M.win = nil
M.buf = nil
M.origin_win = nil
M.lines_map = {}   -- 畫面行號 -> node

local HEADER_LINES = 2

local function relpath(file)
  return vim.fn.fnamemodify(file, ":.")
end

local function icon_for(n)
  local ic = cc.config.icons
  if n.recursive then return ic.recursive end
  if tree.is_ref(n) then return ic.ref end
  if n.children == nil then return ic.collapsed end
  if #n.children == 0 then return ic.leaf end
  return n.expanded and ic.expanded or ic.collapsed
end

--- 一個節點畫成一行
function M.line_of(n)
  local t = tree.target(n)
  local indent = string.rep("  ", n.depth)
  local name = tree.label(n)
  if tree.is_ref(n) and vim.fn.strchars(name) > 40 then name = vim.fn.strcharpart(name, 0, 39) .. "\u{2026}" end
  local left = string.format("%s%s %s", indent, icon_for(n), name)
  local right = string.format("%s:%d", relpath(t.file), t.lnum)
  local pad = math.max(1, 46 - vim.fn.strdisplaywidth(left))
  return left .. string.rep(" ", pad) .. right
end

--- 純資料版渲染（測試用，不需要視窗）
function M.buffer_lines(root)
  local nodes = tree.flatten(root)
  local out = {}
  for i, n in ipairs(nodes) do out[i] = M.line_of(n) end
  return out, nodes
end

function M.render(root)
  root = root or cc.tree
  if not root then return end
  if not (M.buf and vim.api.nvim_buf_is_valid(M.buf)) then return end

  local arrow = root.direction == "incoming" and "\u{2190} 誰呼叫" or "\u{2192} 呼叫誰"
  local header = {
    string.format(" %s  [%s]", root.name, arrow),
    " <CR> 跳 · <Tab> 展開/收合 · r 引用 · d 換方向 · Q 整棵→qf · P 這條鏈→qf · x 匯出 · q 關",
  }
  local body, nodes = M.buffer_lines(root)

  M.lines_map = {}
  for i, n in ipairs(nodes) do M.lines_map[i + HEADER_LINES] = n end

  vim.bo[M.buf].modifiable = true
  vim.api.nvim_buf_set_lines(M.buf, 0, -1, false, vim.list_extend(header, body))
  vim.bo[M.buf].modifiable = false

  local ns = vim.api.nvim_create_namespace("callchain_ui")
  vim.api.nvim_buf_clear_namespace(M.buf, ns, 0, -1)
  vim.api.nvim_buf_set_extmark(M.buf, ns, 0, 0, { end_row = 1, hl_group = "Title" })
  vim.api.nvim_buf_set_extmark(M.buf, ns, 1, 0, { end_row = 2, hl_group = "Comment" })
  for i, n in ipairs(nodes) do
    local line = body[i]
    local s = line:find(":%d+$")
    if s then
      vim.api.nvim_buf_set_extmark(M.buf, ns, i + HEADER_LINES - 1, 0,
        { end_col = #line, hl_group = "Comment", hl_mode = "combine", priority = 90 })
    end
    if n.external then
      -- 專案外：淡一點，看得出這裡不是你要讀的程式碼（要鑽進去就 <Tab>）
      vim.api.nvim_buf_set_extmark(M.buf, ns, i + HEADER_LINES - 1, 0,
        { end_col = #line, hl_group = "Comment", priority = 95 })
    end
    if n.recursive then
      vim.api.nvim_buf_set_extmark(M.buf, ns, i + HEADER_LINES - 1, 0,
        { end_col = math.min(#line, 40), hl_group = "WarningMsg", priority = 100 })
    end
  end
end

function M.node_at_cursor()
  if not (M.win and vim.api.nvim_win_is_valid(M.win)) then return nil end
  return M.lines_map[vim.api.nvim_win_get_cursor(M.win)[1]]
end

local function goto_node(n, keep_focus)
  local t = cc.config.jump_to_call_site and tree.target(n) or n.def
  local win = (M.origin_win and vim.api.nvim_win_is_valid(M.origin_win)) and M.origin_win or nil
  if not win then
    -- 原本那個視窗沒了：在樹左邊開一個
    vim.cmd("wincmd h")
    win = vim.api.nvim_get_current_win()
    M.origin_win = win
  end
  vim.api.nvim_set_current_win(win)
  vim.cmd("normal! m'")
  vim.cmd.edit(vim.fn.fnameescape(t.file))
  local last = vim.api.nvim_buf_line_count(0)
  vim.api.nvim_win_set_cursor(0, { math.min(t.lnum, last), math.max(t.col - 1, 0) })
  vim.cmd("normal! zz")
  if keep_focus and M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_set_current_win(M.win)
  end
end
M.goto_node = goto_node

function M.close()
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_win_close(M.win, true)
  end
  M.win, M.buf = nil, nil
end

function M.toggle()
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    M.close()
  elseif cc.tree then
    M.open(cc.tree)
  end
end

function M.open(root)
  root = root or cc.tree
  if not root then return end
  M.origin_win = vim.api.nvim_get_current_win()

  if not (M.win and vim.api.nvim_win_is_valid(M.win)) then
    local cfg = cc.config.window
    vim.cmd((cfg.position == "left" and "topleft " or "botright ") .. cfg.width .. "vsplit")
    M.win = vim.api.nvim_get_current_win()
    M.buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_win_set_buf(M.win, M.buf)
    vim.bo[M.buf].bufhidden = "wipe"
    vim.bo[M.buf].filetype = "callchain"
    vim.wo[M.win].number = false
    vim.wo[M.win].relativenumber = false
    vim.wo[M.win].wrap = false
    vim.wo[M.win].cursorline = true
    vim.wo[M.win].signcolumn = "no"
    M.set_keymaps(M.buf)
  end

  M.render(root)
  if vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_set_current_win(M.win)
    pcall(vim.api.nvim_win_set_cursor, M.win, { HEADER_LINES + 1, 0 })
  end
  return M.win
end

function M.set_keymaps(buf)
  -- desc 一定要寫：keyhint.nvim 的 g? 就是靠它列出「這個視窗能按什麼」
  local function map(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end

  map("<CR>", function()
    local n = M.node_at_cursor()
    if n then goto_node(n, false) end
  end, "跳到這個節點的呼叫點")
  map("p", function()
    local n = M.node_at_cursor()
    if n then goto_node(n, true) end
  end, "預覽（焦點留在樹上）")
  map("<Tab>", function()
    local n = M.node_at_cursor()
    if not n then return end
    local row = vim.api.nvim_win_get_cursor(M.win)[1]
    cc.expand_node(n, function()
      M.render()
      pcall(vim.api.nvim_win_set_cursor, M.win, { row, 0 })
    end)
  end, "展開 / 收合這個節點")
  map("r", function()
    local n = M.node_at_cursor()
    if not n then return end
    local row = vim.api.nvim_win_get_cursor(M.win)[1]
    cc.show_refs(n, function()
      M.render()
      pcall(vim.api.nvim_win_set_cursor, M.win, { row, 0 })
    end)
  end, "列出非呼叫的引用（函式指標、callback 註冊）")
  map("d", function() cc.flip() end, "反轉方向（誰呼叫我 ↔ 我呼叫誰）")
  map("Q", function() cc.to_quickfix() end, "整棵樹灌進 quickfix")
  map("P", function()
    local n = M.node_at_cursor()
    if n then cc.path_to_quickfix(n) end
  end, "這一條鏈灌進 quickfix")
  map("y", function()
    local n = M.node_at_cursor()
    if not n then return end
    local names = {}
    for _, x in ipairs(tree.path_to(n)) do names[#names + 1] = x.name end
    local sep = n.direction == "incoming" and " <- " or " -> "
    local s = table.concat(names, sep)
    vim.fn.setreg("+", s)
    vim.fn.setreg('"', s)
    vim.notify("callchain: 已複製 " .. s)
  end, "複製整條鏈（a <- b <- c）")
  map("x", function()
    local path = require("callchain.export").write()
    if path then vim.notify("callchain: 已匯出 " .. path) end
  end, "匯出 markdown")
  map("q", M.close, "關掉樹視窗")
  map("<Esc>", M.close, "關掉樹視窗")
end

return M
