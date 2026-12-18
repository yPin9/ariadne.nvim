-- keyhint.popup — which-key 風格的彈出提示
--
-- 運作方式：把前綴鍵（<leader> / g / ] / [ / z）綁成一個函式。
-- 打得快的時候 vim 會直接匹配更長的鍵位，這個函式根本不會被呼叫；
-- 一旦你停頓超過 timeoutlen，它就跳出來告訴你接下來能按什麼。
local registry = require("keyhint.registry")

local M = {}

M.win = nil
M.buf = nil

--- 讀一個按鍵。測試會把它換掉，所以整個互動迴圈都測得到。
function M.getchar()
  local ok, ch = pcall(vim.fn.getcharstr)
  if not ok then return nil end
  return ch
end

local ESC = vim.api.nvim_replace_termcodes("<Esc>", true, true, true)
local BS = vim.api.nvim_replace_termcodes("<BS>", true, true, true)
local CR = vim.api.nvim_replace_termcodes("<CR>", true, true, true)

---------------------------------------------------------------- 排版

local function disp(s)
  return vim.fn.strdisplaywidth(s)
end

local function key_label(token)
  if token:lower() == "<leader>" then return "<ldr>" end
  return token
end

--- children -> 多欄格狀排版的行
function M.grid(children, max_width, icons)
  icons = icons or { group = "\u{25b8}", action = " " }
  if #children == 0 then return { "  （這個前綴底下沒有東西）" } end

  local cells = {}
  local cell_w = 0
  for i, c in ipairs(children) do
    -- shadowed_desc：這個鍵被既有鍵位擋掉時，顯示實際會發生的事而不是我們想做的事
    local label = string.format("%5s %s %s", key_label(c.key),
      c.group and icons.group or icons.action, c.shadowed_desc or c.desc)
    cells[i] = label
    cell_w = math.max(cell_w, disp(label))
  end
  cell_w = cell_w + 3

  local cols = math.max(1, math.floor(max_width / cell_w))
  local rows = math.ceil(#cells / cols)
  local lines = {}
  for r = 1, rows do
    local parts = {}
    for c = 1, cols do
      local idx = (c - 1) * rows + r        -- 直向填，讓同一欄由上而下是連續的
      if cells[idx] then
        local pad = cell_w - disp(cells[idx])
        parts[#parts + 1] = cells[idx] .. string.rep(" ", math.max(pad, 1))
      end
    end
    lines[#lines + 1] = " " .. vim.trim(table.concat(parts)):gsub("%s+$", "")
  end
  return lines
end

--- 目前序列的標題：<leader>r  readtrail 讀碼軌跡
function M.title(tokens)
  local seq = table.concat(vim.tbl_map(key_label, tokens))
  local node = registry.get(registry.join(tokens))
  local desc = node and node.desc or nil
  local n = registry.count_under(tokens)
  return string.format(" %s%s  ·  %d 個動作 ", seq, desc and ("  " .. desc) or "", n)
end

---------------------------------------------------------------- 視窗

function M.close()
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_win_close(M.win, true)
  end
  M.win, M.buf = nil, nil
end

function M.show(tokens, cfg)
  cfg = cfg or {}
  local children = registry.children(tokens)
  local width = math.max(40, vim.o.columns - 4)
  local lines = M.grid(children, width - 2, cfg.icons)
  local height = math.min(#lines, cfg.max_height or 14)

  if not (M.buf and vim.api.nvim_buf_is_valid(M.buf)) then
    M.buf = vim.api.nvim_create_buf(false, true)
    vim.bo[M.buf].bufhidden = "wipe"
    vim.bo[M.buf].filetype = "keyhint"
  end
  vim.api.nvim_buf_set_lines(M.buf, 0, -1, false, lines)

  local win_cfg = {
    relative = "editor",
    width = width,
    height = height,
    row = math.max(vim.o.lines - height - 4, 0),
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = cfg.border or "rounded",
    title = M.title(tokens),
    title_pos = "left",
    footer = " <Esc> 取消 · <BS> 退回上一層 ",
    footer_pos = "right",
  }
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_win_set_config(M.win, win_cfg)
  else
    -- noautocmd 只能在開新視窗時給，nvim_win_set_config 帶了會報錯
    win_cfg.noautocmd = true
    M.win = vim.api.nvim_open_win(M.buf, false, win_cfg)
    vim.wo[M.win].winhighlight = "Normal:NormalFloat"
  end

  -- 上色：鍵位一欄用 Number，群組標記用 Type
  local ns = vim.api.nvim_create_namespace("keyhint")
  vim.api.nvim_buf_clear_namespace(M.buf, ns, 0, -1)
  for i, l in ipairs(lines) do
    local init = 1
    while true do
      local s, e = l:find("%S+", init)
      if not s then break end
      vim.api.nvim_buf_set_extmark(M.buf, ns, i - 1, s - 1, { end_col = e, hl_group = "Number" })
      break
    end
  end
  vim.cmd("redraw")
  return M.win
end

---------------------------------------------------------------- 決策

--- 收到一個按鍵之後要做什麼（純函式，好測）
--- 回傳 { kind = "descend" | "execute" | "up" | "close" | "fallthrough", ... }
function M.step(tokens, ch)
  if ch == nil or ch == ESC then return { kind = "close" } end
  if ch == BS then return { kind = "up" } end
  local _, map = registry.children(tokens)
  local entry = map[ch]
  if not entry then return { kind = "fallthrough", ch = ch } end
  if entry.group then return { kind = "descend", token = entry.key, entry = entry } end
  return { kind = "execute", entry = entry }
end

---------------------------------------------------------------- 執行

--- 送鍵給 vim。測試會換掉它，才不會把按鍵灌進 typeahead。
function M.feed(s, mode)
  vim.api.nvim_feedkeys(s, mode, false)
end

local function feed_raw(s, mode)
  M.feed(s, mode)
end

--- 鍵位裡的 <SID> 只在定義它的腳本裡有意義（例如 ftplugin/python.vim 的 ]]）。
--- 從這裡送出去要換成 <SNR>{sid}_，不然會報 E81: Using <SID> not in a script context
function M.script_local(rhs, sid)
  if not rhs or not sid or sid <= 0 then return rhs end
  return (rhs:gsub("<[Ss][Ii][Dd]>", "<SNR>" .. sid .. "_"))
end

--- 送出一段按鍵：先看有沒有人綁過它，有就直接呼叫那個 mapping，
--- 沒有才當成內建按鍵送出去（避免和自己的前綴鍵互相遞迴）
function M.execute_keys(keys, count)
  local m = vim.fn.maparg(keys, "n", false, true)
  if type(m) == "table" and m.lhs then
    local mode = m.noremap == 1 and "n" or "m"
    if m.expr == 1 then
      -- <expr>：算出來的結果才是要送的鍵
      local rhs
      if m.callback then
        rhs = m.callback()
      else
        rhs = vim.fn.eval(M.script_local(m.rhs, m.sid))
      end
      if type(rhs) ~= "string" or rhs == "" then return end
      if m.replace_keycodes == 1 then rhs = vim.api.nvim_replace_termcodes(rhs, true, false, true) end
      return feed_raw((count or "") .. rhs, mode)
    end
    if m.callback then return m.callback() end
    if m.rhs and m.rhs ~= "" then
      return feed_raw(
        vim.api.nvim_replace_termcodes((count or "") .. M.script_local(m.rhs, m.sid), true, false, true),
        mode)
    end
  end
  feed_raw(vim.api.nvim_replace_termcodes((count or "") .. keys, true, false, true), "n")
end

function M.execute(entry, count)
  -- 這個鍵被既有鍵位擋掉了：從提示裡選它也要做「按下去真正會發生的事」，
  -- 不然提示說一套、執行做另一套。
  if entry.shadowed_desc and entry.lhs then return M.execute_keys(entry.lhs, count) end
  if entry.fn then return entry.fn() end
  if entry.cmd then
    local ok, err = pcall(vim.cmd, entry.cmd)
    if not ok then vim.notify("keyhint: " .. tostring(err), vim.log.levels.ERROR) end
    return
  end
  if entry.keys then return M.execute_keys(entry.keys, count) end
end

---------------------------------------------------------------- 互動迴圈

--- 前綴鍵按下之後跑這個。tokens 是已經按下的前綴（例如 { "<leader>" }）
function M.run(tokens, cfg)
  cfg = cfg or {}
  local count = vim.v.count > 0 and tostring(vim.v.count) or ""
  tokens = vim.deepcopy(tokens)
  local base = #tokens

  while true do
    M.show(tokens, cfg)
    local ch = M.getchar()
    local act = M.step(tokens, ch)

    if act.kind == "close" then
      M.close()
      return act
    elseif act.kind == "up" then
      if #tokens > base then
        table.remove(tokens)
      else
        M.close()
        return { kind = "close" }
      end
    elseif act.kind == "descend" then
      tokens[#tokens + 1] = act.token
    elseif act.kind == "execute" then
      M.close()
      M.execute(act.entry, count)
      return act
    else -- fallthrough：沒登錄過的鍵
      M.close()
      local seq = registry.resolve_seq(tokens) .. (act.ch or "")
      -- 整串剛好是某個鍵位（例如你自己綁的 gd）：做那個鍵位做的事，不是內建的
      local m = act.ch and vim.fn.maparg(seq, "n", false, true)
      if type(m) == "table" and m.lhs and (m.callback or (m.rhs and m.rhs ~= "")) then
        M.execute_keys(seq, count)
        return act
      end
      -- 否則原樣送回去讓 vim 自己處理
      feed_raw(count .. seq, "n")
      return act
    end
  end
end

M.CR = CR

return M
