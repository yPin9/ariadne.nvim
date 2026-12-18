-- keyhint.palette — 「這裡能做什麼」指令面板
--
-- 三種來源混在一起，用中文描述搜尋：
--   action  登錄表裡的動作（按 Enter 直接執行）
--   excmd   速查表裡的 nvim 命令（按 Enter 直接執行）
--   shell   速查表裡的終端指令（按 Enter 丟進 :terminal 的命令列讓你改參數再跑）
local registry = require("keyhint.registry")

local M = {}

M.config = {
  shell_sheets = { "gdb", "binutils", "radare2", "tags" },
  max_results = 200,
}

M.win, M.buf = nil, nil          -- 結果視窗
M.pwin, M.pbuf = nil, nil        -- 輸入列
M.items_cache = nil
M.shown = {}
M.sel = 1

---------------------------------------------------------------- 來源

--- 從速查表的 markdown 撈出「- `指令`  說明」這種行
function M.parse_sheet(name, lines)
  local out = {}
  for _, l in ipairs(lines or {}) do
    local body = l:match("^%s*%-%s+(.*)$")
    if body then
      local cmd = body:match("^`([^`]+)`")
      if cmd and #cmd > 1 then
        local desc = body:gsub("^`[^`]+`", ""):gsub("`", ""):gsub("^%s*[/|·]?%s*", "")
        desc = vim.trim(desc)
        if desc ~= "" then
          out[#out + 1] = {
            kind = cmd:sub(1, 1) == ":" and "excmd" or "shell",
            cmd = cmd,
            desc = desc,
            source = name,
          }
        end
      end
    end
  end
  return out
end

--- 所有可選項目
function M.items(force)
  if M.items_cache and not force then return M.items_cache end
  local out = {}

  for _, e in ipairs(registry.actions()) do
    out[#out + 1] = {
      kind = "action",
      -- 純 lua 函式的項目沒有命令可顯示，就把鍵位當成它的「名字」
      cmd = e.cmd and (":" .. e.cmd) or e.keys or e.lhs,
      desc = e.desc or e.lhs,
      keys = e.lhs,
      entry = e,
      source = "nvim",
    }
  end

  local ok, cs = pcall(require, "cheatsheet")
  if ok then
    for _, name in ipairs(M.config.shell_sheets) do
      local lines = cs.lines(name)
      if lines then vim.list_extend(out, M.parse_sheet(name, lines)) end
    end
  end

  M.items_cache = out
  return out
end

---------------------------------------------------------------- 過濾

--- 空白分隔的關鍵字，每個都要命中（cmd / 說明 / 來源 / 鍵位 任一）
function M.filter(items, query)
  query = vim.trim(query or "")
  if query == "" then return items end
  local words = vim.split(query:lower(), "%s+", { trimempty = true })
  local out = {}
  for _, it in ipairs(items) do
    local hay = table.concat({ it.cmd, it.desc, it.source or "", it.keys or "" }, " "):lower()
    local ok = true
    for _, w in ipairs(words) do
      if not hay:find(w, 1, true) then
        ok = false
        break
      end
    end
    if ok then
      -- 指令開頭就命中的排前面
      it._score = it.cmd:lower():find(words[1], 1, true) == 1 and 0 or 1
      out[#out + 1] = it
    end
  end
  table.sort(out, function(a, b)
    if a._score ~= b._score then return a._score < b._score end
    return #a.cmd < #b.cmd
  end)
  return out
end

M.icons = { action = "\u{25b8}", excmd = ":", shell = "$" }

function M.render_line(it, selected)
  local mark = selected and "\u{276f} " or "  "
  local key = it.keys and (" [" .. it.keys .. "]") or ""
  return string.format("%s%s %-28s %s%s", mark, M.icons[it.kind] or " ",
    it.cmd:sub(1, 28), it.desc, key)
end

---------------------------------------------------------------- 執行

--- 送字到命令列。測試會換掉它。
function M.feed(s)
  vim.api.nvim_feedkeys(s, "n", false)
end

--- action / excmd 直接跑；shell 丟進命令列讓你改參數（不會偷偷執行）
function M.execute(it)
  if not it then return nil end
  if it.kind == "action" then
    require("keyhint.popup").execute(it.entry)
    return "action"
  elseif it.kind == "excmd" then
    local cmd = it.cmd:sub(2)
    -- 有 {參數} 佔位就先放進命令列不要跑
    if cmd:find("[{<]") then
      M.feed(":" .. cmd)
      return "cmdline"
    end
    local ok, err = pcall(vim.cmd, cmd)
    if not ok then vim.notify("keyhint: " .. tostring(err), vim.log.levels.ERROR) end
    return "excmd"
  else
    M.feed(":terminal " .. it.cmd)
    return "terminal"
  end
end

function M.yank(it)
  if not it then return end
  vim.fn.setreg("+", it.cmd)
  vim.fn.setreg('"', it.cmd)
  vim.notify("keyhint: 已複製 " .. it.cmd)
end

---------------------------------------------------------------- 視窗

function M.close()
  for _, w in ipairs({ M.pwin, M.win }) do
    if w and vim.api.nvim_win_is_valid(w) then vim.api.nvim_win_close(w, true) end
  end
  M.win, M.buf, M.pwin, M.pbuf = nil, nil, nil, nil
end

function M.refresh(query)
  if not (M.buf and vim.api.nvim_buf_is_valid(M.buf)) then return end
  M.shown = M.filter(M.items(), query)
  if #M.shown > M.config.max_results then
    M.shown = vim.list_slice(M.shown, 1, M.config.max_results)
  end
  M.sel = math.min(math.max(M.sel, 1), math.max(#M.shown, 1))

  local lines = {}
  for i, it in ipairs(M.shown) do lines[i] = M.render_line(it, i == M.sel) end
  if #lines == 0 then lines = { "  （沒有符合的）" } end
  vim.bo[M.buf].modifiable = true
  vim.api.nvim_buf_set_lines(M.buf, 0, -1, false, lines)
  vim.bo[M.buf].modifiable = false

  if M.win and vim.api.nvim_win_is_valid(M.win) then
    pcall(vim.api.nvim_win_set_cursor, M.win, { math.min(M.sel, math.max(#lines, 1)), 0 })
    vim.api.nvim_win_set_config(M.win, {
      title = string.format(" 這裡能做什麼  ·  %d 項 ", #M.shown),
      title_pos = "center",
    })
  end
end

function M.move(delta)
  if #M.shown == 0 then return end
  M.sel = ((M.sel - 1 + delta) % #M.shown) + 1
  M.refresh(M.query())
end

function M.query()
  if not (M.pbuf and vim.api.nvim_buf_is_valid(M.pbuf)) then return "" end
  local line = vim.api.nvim_buf_get_lines(M.pbuf, 0, 1, false)[1] or ""
  return (line:gsub("^" .. vim.pesc(M.prompt or ""), ""))
end

M.prompt = "\u{1f50e} "

function M.selected()
  return M.shown[M.sel]
end

function M.open()
  M.close()
  M.sel = 1
  -- 每次打開都在原本的 buffer 重新算：LSP 導航那些要看這個 buffer 的 server 支援什麼
  M.items(true)

  local width = math.min(96, vim.o.columns - 6)
  local height = math.min(18, vim.o.lines - 8)
  local col = math.floor((vim.o.columns - width) / 2)
  local row = math.max(math.floor((vim.o.lines - height) / 2) - 2, 1)

  M.buf = vim.api.nvim_create_buf(false, true)
  vim.bo[M.buf].bufhidden = "wipe"
  vim.bo[M.buf].filetype = "keyhint-palette"
  M.win = vim.api.nvim_open_win(M.buf, false, {
    relative = "editor", width = width, height = height, row = row, col = col,
    style = "minimal", border = "rounded", title = " 這裡能做什麼 ", title_pos = "center",
    footer = " <CR> 執行 · <C-y> 複製 · <C-n>/<C-p> 上下 · <Esc> 關 ", footer_pos = "center",
  })
  vim.wo[M.win].cursorline = true

  M.pbuf = vim.api.nvim_create_buf(false, true)
  vim.bo[M.pbuf].bufhidden = "wipe"
  vim.bo[M.pbuf].buftype = "prompt"
  vim.fn.prompt_setprompt(M.pbuf, M.prompt)
  M.pwin = vim.api.nvim_open_win(M.pbuf, true, {
    relative = "editor", width = width, height = 1, row = row + height + 2, col = col,
    style = "minimal", border = "rounded",
  })

  vim.fn.prompt_setcallback(M.pbuf, function()
    local it = M.selected()
    M.close()
    vim.cmd("stopinsert")   -- 回到原本的視窗再執行（gd 之類的跳轉不要停在插入模式）
    M.execute(it)
  end)

  local function map(mode, lhs, fn)
    vim.keymap.set(mode, lhs, fn, { buffer = M.pbuf, nowait = true, silent = true })
  end
  map({ "i", "n" }, "<C-n>", function() M.move(1) end)
  map({ "i", "n" }, "<C-p>", function() M.move(-1) end)
  map({ "i", "n" }, "<Down>", function() M.move(1) end)
  map({ "i", "n" }, "<Up>", function() M.move(-1) end)
  map({ "i", "n" }, "<C-y>", function() M.yank(M.selected()) end)
  map({ "i", "n" }, "<Esc>", M.close)
  map("n", "q", M.close)

  vim.api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, {
    buffer = M.pbuf,
    callback = function()
      M.sel = 1
      M.refresh(M.query())
    end,
  })
  vim.api.nvim_create_autocmd("BufLeave", { buffer = M.pbuf, once = true, callback = M.close })

  M.refresh("")
  vim.cmd("startinsert")
  return M.win, M.pwin
end

return M
