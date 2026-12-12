-- hexpeek.ui — hex buffer、winbar 即時 offset、解讀浮動視窗
local hp = require("hexpeek")
local B = require("hexpeek.bytes")
local inspect = require("hexpeek.inspect")
local magic = require("hexpeek.magic")

local M = {}

--- winbar：游標移到哪就顯示哪個 offset（%{% %} 會即時求值）
function M.winbar()
  local st = hp.state()
  if not st then return "" end
  local off = hp.cursor_offset() or st.base
  return string.format(" %s  %d bytes  |  offset 0x%x (%d)  |  %s",
    vim.fn.fnamemodify(st.path, ":t"), st.size, off, off, st.info and st.info.desc or "")
end

function M.render(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local st = hp.states[buf]
  if not (st and vim.api.nvim_buf_is_valid(buf)) then return end
  local lines = hp.page_lines(st)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
end

local function set_win_options(win)
  vim.wo[win].wrap = false
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].cursorline = true
  vim.wo[win].winbar = "%{%v:lua.require'hexpeek.ui'.winbar()%}"
end

function M.open(st)
  local buf = vim.api.nvim_create_buf(true, true)
  local name = "hexpeek://" .. st.path
  pcall(vim.api.nvim_buf_set_name, buf, name)
  hp.states[buf] = st

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "hexpeek"
  vim.bo[buf].bufhidden = "hide"

  vim.api.nvim_set_current_buf(buf)
  M.render(buf)
  set_win_options(vim.api.nvim_get_current_win())

  if hp.config.keymaps then M.set_keymaps(buf) end
  vim.api.nvim_buf_set_extmark(buf, vim.api.nvim_create_namespace("hexpeek"), 0, 0, {})
  return buf
end

--- 填滿 hexpeek-at://0x<頁首>/<path>（quickfix 跳過來時由 BufReadCmd 呼叫）
function M.load_page(buf)
  local base, path = vim.api.nvim_buf_get_name(buf):match("^hexpeek%-at://0x(%x+)/(.+)$")
  local size = path and B.size(path)
  if not size then
    vim.notify("hexpeek: 讀不到 " .. tostring(path), vim.log.levels.ERROR)
    return
  end
  hp.states[buf] = {
    path = path, size = size, base = tonumber(base, 16), info = magic.detect(path), fixed = true,
  }
  M.render(buf)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false
  vim.bo[buf].bufhidden = "unload"   -- 回來時重讀，patch 過的內容才會是新的
  vim.bo[buf].filetype = "hexpeek"
  local win = vim.fn.bufwinid(buf)
  if win ~= -1 then set_win_options(win) end
  if hp.config.keymaps then M.set_keymaps(buf) end
end

--- 游標位元組的多型別解讀（浮動視窗）
function M.inspect_float()
  local st = hp.state()
  if not st then return end
  local off = hp.cursor_offset()
  if not off then return end
  local lines = inspect.render(st.path, off)
  local width = 0
  for _, l in ipairs(lines) do width = math.max(width, vim.fn.strdisplaywidth(l)) end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "cursor",
    row = 1,
    col = 0,
    width = width + 2,
    height = #lines,
    style = "minimal",
    border = "rounded",
    title = string.format(" 0x%x ", off),
  })
  vim.api.nvim_create_autocmd({ "CursorMoved", "BufLeave", "InsertEnter" }, {
    once = true,
    callback = function()
      if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
    end,
  })
  return win, buf
end

function M.info_float()
  local st = hp.state()
  if not st then return end
  local lines = hp.info_lines(st)
  local width = 0
  for _, l in ipairs(lines) do width = math.max(width, vim.fn.strdisplaywidth(l)) end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = math.floor(vim.o.lines / 2) - #lines,
    col = math.floor((vim.o.columns - width) / 2),
    width = width + 2,
    height = #lines,
    style = "minimal",
    border = "rounded",
    title = " 檔案資訊 ",
  })
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, nowait = true })
  vim.keymap.set("n", "<Esc>", "<cmd>close<cr>", { buffer = buf, nowait = true })
  return win, buf
end

function M.set_keymaps(buf)
  local function map(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  map("K", M.inspect_float, "解讀游標位元組")
  map("gi", M.info_float, "檔案資訊")
  map("]p", function() hp.page(1) end, "下一頁")
  map("[p", function() hp.page(-1) end, "上一頁")
  map("go", function()
    vim.ui.input({ prompt = "跳到 offset (0x… 或十進位): " }, function(s)
      if not s or s == "" then return end
      local off = tonumber(s, s:match("^0[xX]") and 16 or 10) or tonumber(s:gsub("^0[xX]", ""), 16)
      if off then hp.goto_offset(off) else vim.notify("hexpeek: 看不懂的 offset " .. s) end
    end)
  end, "跳到 offset")
  map("s", function()
    vim.ui.input({ prompt = "搜尋 bytes (7f 45 / e8 ?? ?? / \"str\"): " }, function(s)
      if s and s ~= "" then hp.find(s) end
    end)
  end, "搜尋位元組")
  map("n", function() hp.find_next() end, "下一個命中")
  map("G", function()
    local st = hp.state()
    if st then hp.goto_offset(st.size - 1) end
  end, "跳到檔尾")
  map("gg", function() hp.goto_offset(0) end, "跳到檔頭")
  map("q", "<cmd>bdelete<cr>", "關掉")
end

return M
