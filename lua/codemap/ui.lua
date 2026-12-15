-- codemap.ui — 鳥瞰視窗
local cm = require("codemap")

local M = {}

M.win = nil
M.buf = nil
M.origin_win = nil
M.map = nil
M.items = {}          -- 畫面行號 -> 可以操作的項目
M.sections = {}       -- 段落標題所在的行號（]] / [[ 用）
M.expanded = {}       -- root -> { 目錄 path -> true }

local HELP = {
  " <CR> 開 · <Tab> 展開 · a 記進 readtrail · Q →qf · x 匯出",
  " R 重掃 · ]] / [[ 上下段落 · g? 全部鍵位 · q 關",
}

---------------------------------------------------------------- 排版小工具

function M.num(n)
  local s = tostring(math.floor(n))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

local function pad(s, width)
  return s .. string.rep(" ", math.max(1, width - vim.fn.strdisplaywidth(s)))
end

local function lpad(s, width)
  return string.rep(" ", math.max(0, width - vim.fn.strdisplaywidth(s))) .. s
end

--- 依顯示寬度折行（中文一個字佔兩格）
function M.wrap(s, width)
  local out, cur, w = {}, {}, 0
  for _, ch in ipairs(vim.fn.split(s, "\\zs")) do
    local cw = vim.fn.strdisplaywidth(ch)
    if w + cw > width and #cur > 0 then
      -- 優先斷在空白或標點後面（後半行裡找得到的話），英文單字與參數不被切開
      local cut = nil
      for i = #cur, math.floor(#cur / 2) + 1, -1 do
        if cur[i] == " " or cur[i] == "，" or cur[i] == "。" or cur[i] == "、" then cut = i break end
      end
      if cut and ch ~= " " then
        local rest = vim.list_slice(cur, cut + 1)
        out[#out + 1] = vim.trim(table.concat(vim.list_slice(cur, 1, cut)))
        cur, w = rest, vim.fn.strdisplaywidth(table.concat(rest))
      else
        out[#out + 1] = table.concat(cur)
        cur, w = {}, 0
        if ch == " " then goto continue end
      end
    end
    cur[#cur + 1], w = ch, w + cw
    ::continue::
  end
  if #cur > 0 then out[#out + 1] = table.concat(cur) end
  return out
end

local function bar(frac, width)
  local n = math.floor(frac * width + 0.5)
  if frac > 0 and n == 0 then n = 1 end
  return string.rep("\u{2588}", n) .. string.rep("\u{2591}", width - n)
end

local function expanded_set(map)
  local set = M.expanded[map.root]
  if not set then
    set = {}
    local function walk(d, depth)
      if depth < cm.config.depth then
        set[d.path] = true
        for _, c in ipairs(d.dirs) do walk(c, depth + 1) end
      end
    end
    set[""] = true
    walk(map.tree, 0)
    M.expanded[map.root] = set
  end
  return set
end

---------------------------------------------------------------- 純資料版渲染（測試用，不需要視窗）

--- 回傳 lines、items（行號 -> 項目）、sections（段落標題行號）
function M.build_lines(map)
  local lines, items, sections = {}, {}, {}
  local function put(s, item)
    lines[#lines + 1] = s
    if item then items[#lines] = item end
  end
  local function section(title)
    put("")
    put(" " .. title)
    sections[#sections + 1] = #lines
  end

  -- 標頭
  put(string.format(" codemap  %s", vim.fn.fnamemodify(map.root, ":t")))
  local summary = string.format(" %s 檔 · %s 行", M.num(map.total.files), M.num(map.total.lines))
  if map.git then
    summary = summary .. string.format(" · git %s 個 commit（%s ～ %s）", M.num(map.git.commits), map.git.first, map.git.last)
  end
  put(summary)
  local skipped = {}
  if map.skipped.binary > 0 then skipped[#skipped + 1] = map.skipped.binary .. " 個 binary" end
  if map.skipped.large > 0 then skipped[#skipped + 1] = map.skipped.large .. " 個太大的檔" end
  if #skipped > 0 then put(" （" .. table.concat(skipped, "、") .. " 只算檔數不算行數）") end
  for _, h in ipairs(HELP) do put(h) end

  -- 下一步
  if #map.hints > 0 then
    section("下一步")
    local width = math.max(20, cm.config.window.width - 7)
    for _, h in ipairs(map.hints) do
      local item = h.file and { kind = "file", file = h.file, lnum = h.lnum or 1 } or nil
      for i, part in ipairs(M.wrap(h.text, width)) do
        put((i == 1 and "   \u{2022} " or "     ") .. part, item)
      end
    end
  end

  -- 語言
  section("語言")
  if #map.langs == 0 then put("   （沒有認得的原始碼）") end
  local total = math.max(map.total.lines, 1)
  for i, l in ipairs(map.langs) do
    if i > 8 then
      local rest = 0
      for j = 9, #map.langs do rest = rest + map.langs[j].lines end
      put(string.format("   其他 %d 種%s%s 行", #map.langs - 8, string.rep(" ", 13), lpad(M.num(rest), 9)))
      break
    end
    put(string.format("   %s%s 檔 %s 行  %s %3d%%", pad(l.name, 14), lpad(M.num(l.files), 6),
      lpad(M.num(l.lines), 9), bar(l.lines / total, 12), math.floor(l.lines * 100 / total + 0.5)))
  end

  -- 入口點
  section("入口點（程式從哪裡進來）")
  if #map.entries == 0 then put("   （沒找到：可能是函式庫，或語言不在規則裡）") end
  for _, e in ipairs(map.entries) do
    put(string.format("   %s%s:%d", pad(e.label, 28), e.file, e.lnum),
      { kind = "entry", file = e.file, lnum = e.lnum, label = e.label })
  end

  -- 建置與說明
  section("建置與說明")
  if #map.build == 0 and #map.docs == 0 then put("   （沒找到）") end
  for _, b in ipairs(map.build) do
    put(string.format("   %s%s", pad(b.label, 20), b.file), { kind = "file", file = b.file, lnum = 1, label = b.label })
  end
  for _, d in ipairs(map.docs) do
    put(string.format("   %s%s", pad("說明", 20), d.file), { kind = "file", file = d.file, lnum = 1, label = "說明" })
  end

  -- 目錄
  section("目錄（依行數）")
  local set = expanded_set(map)
  local function dir_line(d, depth)
    local open = set[d.path]
    local icon = (#d.dirs > 0 or #d.file_list > 0) and (open and "\u{25be}" or "\u{25b8}") or "\u{b7}"
    local name = d.path == "" and "./" or (d.name .. "/")
    local left = string.rep("  ", depth) .. "   " .. icon .. " " .. name
    put(string.format("%s%s 檔 %s 行  %s", pad(left, 36), lpad(M.num(d.files), 6), lpad(M.num(d.lines), 9),
      d.main_lang or ""), { kind = "dir", path = d.path })
    if not open then return end
    for _, c in ipairs(d.dirs) do dir_line(c, depth + 1) end
    local shown = math.min(#d.file_list, cm.config.files_per_dir)
    for i = 1, shown do
      local f = d.file_list[i]
      local fleft = string.rep("  ", depth + 1) .. "     " .. (f.path:match("[^/]+$") or f.path)
      local right = f.skipped and (f.skipped == "binary" and "binary" or "太大") or (M.num(f.lines) .. " 行")
      put(string.format("%s%s", pad(fleft, 43), lpad(right, 12)), { kind = "file", file = f.path, lnum = 1 })
    end
    if #d.file_list > shown then
      put(string.rep("  ", depth + 1) .. string.format("     \u{2026} 還有 %d 個檔", #d.file_list - shown),
        { kind = "dir", path = d.path })
    end
  end
  dir_line(map.tree, 0)

  -- 熱點
  if map.git then
    section(string.format("最常改的程式碼（近 %d 個 commit）", cm.config.hot_commits))
    if #map.hot == 0 then put("   （沒有）") end
    for _, h in ipairs(map.hot) do
      put(string.format("   %s\u{d7}  %s", lpad(tostring(h.count), 4), h.file), { kind = "file", file = h.file, lnum = 1 })
    end
  end

  return lines, items, sections
end

---------------------------------------------------------------- 視窗

function M.render()
  if not (M.buf and vim.api.nvim_buf_is_valid(M.buf) and M.map) then return end
  local lines, items, sections = M.build_lines(M.map)
  M.items, M.sections = items, sections

  vim.bo[M.buf].modifiable = true
  vim.api.nvim_buf_set_lines(M.buf, 0, -1, false, lines)
  vim.bo[M.buf].modifiable = false

  local ns = vim.api.nvim_create_namespace("codemap_ui")
  vim.api.nvim_buf_clear_namespace(M.buf, ns, 0, -1)
  vim.api.nvim_buf_set_extmark(M.buf, ns, 0, 0, { end_row = 1, hl_group = "Title" })
  for row = 2, #lines do
    if vim.tbl_contains(HELP, lines[row]) or lines[row]:match("^ （") then
      vim.api.nvim_buf_set_extmark(M.buf, ns, row - 1, 0, { end_row = row, hl_group = "Comment" })
    end
  end
  vim.api.nvim_buf_set_extmark(M.buf, ns, 1, 0, { end_row = 2, hl_group = "Comment" })
  for _, row in ipairs(sections) do
    vim.api.nvim_buf_set_extmark(M.buf, ns, row - 1, 0, { end_row = row, hl_group = "Statement" })
  end
end

function M.item_at_cursor()
  if not (M.win and vim.api.nvim_win_is_valid(M.win)) then return nil end
  return M.items[vim.api.nvim_win_get_cursor(M.win)[1]]
end

local function goto_file(item, keep_focus)
  local win = (M.origin_win and vim.api.nvim_win_is_valid(M.origin_win)) and M.origin_win or nil
  if not win then
    vim.cmd(cm.config.window.position == "left" and "wincmd l" or "wincmd h")
    win = vim.api.nvim_get_current_win()
    if win == M.win then
      vim.cmd(cm.config.window.position == "left" and "rightbelow vsplit" or "leftabove vsplit")
      win = vim.api.nvim_get_current_win()
    end
    M.origin_win = win
  end
  vim.api.nvim_set_current_win(win)
  vim.cmd("normal! m'")
  vim.cmd.edit(vim.fn.fnameescape(cm.abspath(M.map, item.file)))
  local last = vim.api.nvim_buf_line_count(0)
  pcall(vim.api.nvim_win_set_cursor, 0, { math.min(item.lnum or 1, last), 0 })
  vim.cmd("normal! zz")
  if keep_focus and M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_set_current_win(M.win)
  end
end

--- 目錄開 / 關，游標留在同一個目錄上
function M.toggle_dir(path)
  local set = expanded_set(M.map)
  set[path] = not set[path] or nil
  M.render()
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    for row, it in pairs(M.items) do
      if it.kind == "dir" and it.path == path and not M.buf_line(row):find("\u{2026}") then
        pcall(vim.api.nvim_win_set_cursor, M.win, { row, 0 })
        break
      end
    end
  end
end

function M.buf_line(row)
  return vim.api.nvim_buf_get_lines(M.buf, row - 1, row, false)[1] or ""
end

local function jump_section(dir)
  local row = vim.api.nvim_win_get_cursor(M.win)[1]
  local target
  if dir > 0 then
    for _, r in ipairs(M.sections) do
      if r > row then target = r break end
    end
  else
    for i = #M.sections, 1, -1 do
      if M.sections[i] < row then target = M.sections[i] break end
    end
  end
  if target then vim.api.nvim_win_set_cursor(M.win, { target, 0 }) end
end

function M.close()
  if M.win and vim.api.nvim_win_is_valid(M.win) then vim.api.nvim_win_close(M.win, true) end
  M.win, M.buf = nil, nil
end

function M.open(map)
  M.map = map
  local cur = vim.api.nvim_get_current_win()
  if cur ~= M.win then M.origin_win = cur end

  if not (M.win and vim.api.nvim_win_is_valid(M.win)) then
    local cfg = cm.config.window
    vim.cmd((cfg.position == "left" and "topleft " or "botright ") .. cfg.width .. "vsplit")
    M.win = vim.api.nvim_get_current_win()
    M.buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_win_set_buf(M.win, M.buf)
    vim.bo[M.buf].bufhidden = "wipe"
    vim.bo[M.buf].filetype = "codemap"
    vim.wo[M.win].number = false
    vim.wo[M.win].relativenumber = false
    vim.wo[M.win].wrap = false
    vim.wo[M.win].cursorline = true
    vim.wo[M.win].signcolumn = "no"
    vim.wo[M.win].winfixwidth = true
    M.set_keymaps(M.buf)
  end

  M.render()
  vim.api.nvim_set_current_win(M.win)
  if M.sections[1] then pcall(vim.api.nvim_win_set_cursor, M.win, { M.sections[1] + 1, 0 }) end
  return M.win
end

function M.set_keymaps(buf)
  -- desc 一定要寫：keyhint.nvim 的 g? 就是靠它列出「這個視窗能按什麼」
  local function map(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end

  map("<CR>", function()
    local it = M.item_at_cursor()
    if not it then return end
    if it.kind == "dir" then return M.toggle_dir(it.path) end
    goto_file(it, false)
  end, "打開這個檔 / 展開這個目錄")
  map("p", function()
    local it = M.item_at_cursor()
    if it and it.kind ~= "dir" then goto_file(it, true) end
  end, "預覽（焦點留在鳥瞰視窗）")
  map("<Tab>", function()
    local it = M.item_at_cursor()
    if it and it.kind == "dir" then M.toggle_dir(it.path) end
  end, "展開 / 收合這個目錄")
  map("a", function()
    local it = M.item_at_cursor()
    if not it or it.kind == "dir" then
      vim.notify("codemap: 游標要在檔案或入口點上", vim.log.levels.WARN)
      return
    end
    local note = it.label and ("codemap：" .. it.label) or "codemap：從這裡開始讀"
    local i = cm.to_readtrail(M.map, it.file, it.lnum, note)
    if i then vim.notify(string.format("readtrail: #%d 已記下 %s:%d", i, it.file, it.lnum or 1)) end
  end, "記進 readtrail（tag = entry）")
  map("Q", function() cm.to_quickfix(M.map) end, "入口點、熱點、建置檔灌進 quickfix")
  map("x", function()
    local path = require("codemap.export").write(nil, M.map)
    if path then vim.notify("codemap: 已匯出 " .. path) end
  end, "匯出 markdown")
  map("R", function()
    M.map = cm.get(M.map.root, true)
    M.render()
    vim.notify("codemap: 已重掃")
  end, "重新掃描")
  map("]]", function() jump_section(1) end, "下一段")
  map("[[", function() jump_section(-1) end, "上一段")
  map("q", M.close, "關掉鳥瞰視窗")
  map("<Esc>", M.close, "關掉鳥瞰視窗")
end

return M
