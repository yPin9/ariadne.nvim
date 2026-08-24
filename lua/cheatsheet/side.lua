-- cheatsheet.side — 常駐速查側欄，內容跟著情境自動換
--
-- 浮動視窗（cheatsheet.ui）解決的是「查得到」，但你一按 q 它就沒了。
-- 讀反組譯讀到一半想確認 rdi 是第幾個參數，查完回去，三行之後又忘了——
-- 側欄解決的是這個：它一直在，而且游標移到哪個視窗，它就換成那個視窗該看的東西。
--
-- 每個情境疊兩份：原生 nvim / 外部工具那份排前面，這套外掛自己的（myplugins）排後面。
local cs = require("cheatsheet")

local M = {}

M.win = nil
M.buf = nil
M.pinned = nil      -- 使用者手動選過就釘住，不再跟著情境換
M.pattern = nil     -- 過濾字串
M.current = nil     -- 目前顯示的速查表名稱清單
M.augroup = nil

---------------------------------------------------------------- 情境判斷

--- 這個 buffer 該看哪幾份
function M.sheets_for(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local side = cs.config.side

  if vim.bo[buf].buftype == "terminal" then
    local hay = (vim.api.nvim_buf_get_name(buf) .. " " .. (vim.b[buf].term_title or "")):lower()
    for _, rule in ipairs(side.terminal or {}) do
      if hay:find(rule.match, 1, true) then return rule.sheets end
    end
    return side.default
  end

  return side.context[vim.bo[buf].filetype] or side.default
end

---------------------------------------------------------------- 內容

local function build(names)
  local out = {}
  for _, name in ipairs(names) do
    local lines = cs.lines(name)
    if lines then
      if #out > 0 then
        out[#out + 1] = ""
        out[#out + 1] = string.rep("─", math.max(10, cs.config.side.width - 4))
        out[#out + 1] = ""
      end
      vim.list_extend(out, cs.filter(lines, M.pattern))
    end
  end
  if #out == 0 then out = { "（找不到速查表，:CheatList 看有哪些）" } end
  return out
end

local function render(names)
  if not (M.buf and vim.api.nvim_buf_is_valid(M.buf)) then return end
  M.current = names
  vim.bo[M.buf].modifiable = true
  vim.api.nvim_buf_set_lines(M.buf, 0, -1, false, build(names))
  vim.bo[M.buf].modifiable = false
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    pcall(vim.api.nvim_win_set_cursor, M.win, { 1, 0 })
    local label = table.concat(names, " + "):gsub("%%", "%%%%")
    vim.wo[M.win].winbar = string.format(" %s  ·  %s%s", label,
      M.pinned and "釘住" or "自動",
      M.pattern and (" · /" .. M.pattern:gsub("%%", "%%%%")) or "")
  end
end

---------------------------------------------------------------- 視窗

local function set_keymaps(buf)
  local function map(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  map("q", function() M.close() end, "關側欄")
  map("<Esc>", function() M.close() end, "關側欄")
  map("a", function()
    M.pinned = nil
    M.refresh(true)
  end, "回到自動跟著情境換")
  map("<Tab>", function() M.cycle(1) end, "下一份速查表")
  map("<S-Tab>", function() M.cycle(-1) end, "上一份速查表")
  map("f", function()
    vim.ui.input({ prompt = "過濾關鍵字: ", default = M.pattern or "" }, function(p)
      if p == nil then return end
      M.pattern = p ~= "" and p or nil
      render(M.current)
    end)
  end, "過濾")
  map("F", function()
    M.pattern = nil
    render(M.current)
  end, "清除過濾")
  map("]]", function() vim.fn.search("^##\\+ ", "W") end, "下一個章節")
  map("[[", function() vim.fn.search("^##\\+ ", "bW") end, "上一個章節")
  map("e", function()
    local sheet = M.current and cs.get(M.current[1])
    if not sheet then return end
    M.close()
    vim.cmd.edit(vim.fn.fnameescape(sheet.path))
  end, "編輯這一份")
end

local function install_autocmds()
  M.augroup = vim.api.nvim_create_augroup("cheatsheet-side", { clear = true })
  vim.api.nvim_create_autocmd({ "WinEnter", "BufWinEnter", "TermOpen" }, {
    group = M.augroup,
    callback = function() vim.schedule(function() M.refresh(false) end) end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = M.augroup,
    callback = function(ev)
      if M.win and tonumber(ev.match) == M.win then M.forget() end
    end,
  })
end

local function open_win()
  local back = vim.api.nvim_get_current_win()
  local side = cs.config.side

  vim.cmd(string.format("%s %dvsplit", side.position == "left" and "topleft" or "botright", side.width))
  M.win = vim.api.nvim_get_current_win()
  -- :Nvsplit 在不同視窗配置下不保證剛好 N（分隔線、equalalways），明確再設一次
  pcall(vim.api.nvim_win_set_width, M.win, side.width)
  M.buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(M.win, M.buf)

  vim.bo[M.buf].buftype = "nofile"
  vim.bo[M.buf].swapfile = false
  vim.bo[M.buf].filetype = "markdown"
  vim.b[M.buf].cheatsheet_side = true

  local wo = vim.wo[M.win]
  wo.number, wo.relativenumber = false, false
  wo.signcolumn, wo.foldcolumn = "no", "0"
  wo.wrap, wo.linebreak, wo.breakindent = true, true, true
  wo.cursorline, wo.list, wo.spell = true, false, false
  wo.winfixwidth = true

  set_keymaps(M.buf)
  install_autocmds()
  vim.api.nvim_set_current_win(back)
end

---------------------------------------------------------------- API

function M.is_open()
  return M.win ~= nil and vim.api.nvim_win_is_valid(M.win)
end

--- 視窗已經沒了（別人關掉的），把狀態清乾淨
function M.forget()
  if M.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, M.augroup)
    M.augroup = nil
  end
  M.win, M.buf, M.current = nil, nil, nil
end

function M.close()
  local win = M.win
  M.forget()
  if win and vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
end

--- 情境要看哪個視窗：焦點在側欄裡（例如剛在側欄按了 a）就看上一個視窗，
--- 否則側欄會拿自己的 markdown buffer 當情境，等於什麼都不換。
local function target_win()
  local cur = vim.api.nvim_get_current_win()
  if cur ~= M.win then return cur end

  local prev = vim.fn.win_getid(vim.fn.winnr("#"))
  if prev ~= 0 and prev ~= M.win and vim.api.nvim_win_is_valid(prev) then return prev end

  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if w ~= M.win and vim.api.nvim_win_get_config(w).relative == "" then return w end
  end
  return nil
end

--- 重算情境，需要時重畫；force = 即使沒變也重畫
function M.refresh(force)
  if not M.is_open() then return end
  if M.pinned then
    if force then render(M.pinned) end
    return
  end
  local win = target_win()
  if not win then return end
  local names = M.sheets_for(vim.api.nvim_win_get_buf(win))
  if force or not M.current or table.concat(names, ",") ~= table.concat(M.current, ",") then
    render(names)
  end
end

--- <Tab>：在所有速查表之間輪流（會釘住）
function M.cycle(delta)
  local all = cs.list()
  if #all == 0 then return end
  local now = M.current and M.current[1]
  local idx = 1
  for i, s in ipairs(all) do
    if s.name == now then
      idx = i
      break
    end
  end
  M.pinned = { all[((idx - 1 + delta) % #all) + 1].name }
  render(M.pinned)
end

--- name 給了就釘住那一份，沒給就跟著情境
function M.open(name)
  if not M.is_open() then open_win() end
  if name and name ~= "" then
    if not cs.get(name) then
      vim.notify("cheatsheet: 沒有這份速查表 " .. name, vim.log.levels.WARN)
      return M.win
    end
    M.pinned = { name }
    render(M.pinned)
  else
    M.pinned = nil
    M.refresh(true)
  end
  return M.win
end

function M.toggle(name)
  if name == "" then name = nil end
  if M.is_open() and not name then
    M.close()
  else
    M.open(name)
  end
end

return M
