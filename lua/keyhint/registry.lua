-- keyhint.registry — 鍵位登錄表
--
-- 所有提示與（可選的）實際鍵位都從這一份資料長出來，
-- 所以畫面上寫的和按下去發生的事永遠不會不一致。
local M = {}

--- entry 欄位：
---   lhs      "<leader>ra"（用 <leader> / <cr> 這種 token 寫）
---   desc     中文說明（顯示用）
---   group    true = 這是一個前綴群組，不是動作
---   cmd      要執行的 ex 命令（不含冒號）
---   fn       要執行的 lua 函式
---   keys     要送出去的按鍵（給內建或別的外掛已經綁好的鍵用）
---   mode     "n"（預設）/ "x" / { "n", "x" }
---   doc_only true = 只顯示不綁鍵（有 keys 的預設就是 true）
---   cond     function() -> boolean，false 時這一條不顯示也不綁
M.entries = {}

---------------------------------------------------------------- token 處理

--- 把 "<leader>ra" 拆成 { "<leader>", "r", "a" }
function M.split(lhs)
  local out, i = {}, 1
  while i <= #lhs do
    if lhs:sub(i, i) == "<" then
      local close = lhs:find(">", i, true)
      if close then
        out[#out + 1] = lhs:sub(i, close)
        i = close + 1
      else
        out[#out + 1] = lhs:sub(i, i)
        i = i + 1
      end
    else
      out[#out + 1] = lhs:sub(i, i)
      i = i + 1
    end
  end
  return out
end

--- token 換成「實際按下去會拿到的字串」，方便和 getcharstr() 比對
function M.resolve(token)
  local low = token:lower()
  if low == "<leader>" then
    local l = vim.g.mapleader
    if l == nil or l == "" then l = "\\" end
    return l
  end
  if low == "<localleader>" then
    local l = vim.g.maplocalleader
    if l == nil or l == "" then l = "\\" end
    return l
  end
  if token:sub(1, 1) == "<" then
    return vim.api.nvim_replace_termcodes(token, true, true, true)
  end
  return token
end

function M.resolve_seq(tokens)
  local out = {}
  for i, t in ipairs(tokens) do out[i] = M.resolve(t) end
  return table.concat(out)
end

--- tokens 拼回 lhs 字串（給 keymap 用，<leader> 保持原樣讓 vim 自己展開）
function M.join(tokens)
  return table.concat(tokens)
end

---------------------------------------------------------------- 註冊

function M.reset()
  M.entries = {}
end

--- 加入一批 entry。lhs 重複時後加的覆蓋前面的（方便使用者蓋掉內建）
function M.add(list)
  for _, e in ipairs(list) do
    if type(e) == "table" and e.lhs then
      e.tokens = M.split(e.lhs)
      if e.keys and e.doc_only == nil then e.doc_only = true end
      local replaced = false
      for i, old in ipairs(M.entries) do
        if old.lhs == e.lhs then
          M.entries[i] = e
          replaced = true
          break
        end
      end
      if not replaced then M.entries[#M.entries + 1] = e end
    end
  end
  return M.entries
end

--- 拿掉 pred(entry) 為真的項目（例如重新設定 ariadne.navigation 時換掉舊的導航鍵）
function M.remove(pred)
  local keep = {}
  for _, e in ipairs(M.entries) do
    if not pred(e) then keep[#keep + 1] = e end
  end
  M.entries = keep
  return M.entries
end

--- 不管 cond，有沒有登錄過這個 lhs
function M.find(lhs)
  for _, e in ipairs(M.entries) do
    if e.lhs == lhs then return e end
  end
  return nil
end

--- cond 沒過（例如那個外掛沒裝）的項目不顯示也不綁鍵
function M.enabled(e)
  if e.cond == nil then return true end
  local ok, res = pcall(e.cond)
  return (ok and res) and true or false
end
local enabled = M.enabled

function M.get(lhs)
  for _, e in ipairs(M.entries) do
    if e.lhs == lhs and enabled(e) then return e end
  end
  return nil
end

--- prefix 底下「剛好深一層」的 entry，依實際按鍵排序
--- 回傳 list（每個 entry 多帶 key = 下一個 token）與 map（實際字串 -> entry）
function M.children(prefix_tokens)
  local depth = #prefix_tokens
  local list, map = {}, {}
  for _, e in ipairs(M.entries) do
    if enabled(e) and #e.tokens == depth + 1 then
      local match = true
      for i = 1, depth do
        if e.tokens[i]:lower() ~= prefix_tokens[i]:lower() then
          match = false
          break
        end
      end
      if match then
        local child = setmetatable({ key = e.tokens[depth + 1] }, { __index = e })
        list[#list + 1] = child
        map[M.resolve(e.tokens[depth + 1])] = child
      end
    end
  end
  table.sort(list, function(a, b)
    if a.group ~= b.group then return (a.group and 1 or 0) > (b.group and 1 or 0) end
    return a.key:lower() < b.key:lower() or (a.key:lower() == b.key:lower() and a.key < b.key)
  end)
  return list, map
end

--- 這個 prefix 底下（含更深層）總共有幾條動作
function M.count_under(prefix_tokens)
  local depth = #prefix_tokens
  local n = 0
  for _, e in ipairs(M.entries) do
    if enabled(e) and not e.group and #e.tokens > depth then
      local match = true
      for i = 1, depth do
        if e.tokens[i]:lower() ~= prefix_tokens[i]:lower() then
          match = false
          break
        end
      end
      if match then n = n + 1 end
    end
  end
  return n
end

--- 所有動作（不含群組），給指令面板用
function M.actions()
  local out = {}
  for _, e in ipairs(M.entries) do
    if enabled(e) and not e.group then out[#out + 1] = e end
  end
  return out
end

--- 頂層前綴（<leader>, g, ], [, z …）
function M.prefixes()
  local seen, out = {}, {}
  for _, e in ipairs(M.entries) do
    local t = e.tokens[1]
    if #e.tokens > 1 and not seen[t] then
      seen[t] = true
      out[#out + 1] = t
    end
  end
  table.sort(out)
  return out
end

return M
