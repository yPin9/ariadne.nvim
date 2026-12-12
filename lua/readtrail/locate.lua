-- readtrail.locate — 檔案在外面被改過之後（git pull、切分支），那個點現在在第幾行
--
-- 原則：寧可說「不知道」也不要指到不相干的程式碼。
-- 只比那一行不夠，`return 0;` 和 `}` 到處都是，所以連前後各兩行一起比。
local M = {}

M.CONTEXT = { -2, -1, 1, 2 }
local MIN_DISTINCT = 10      -- 前後文全對不上時，這一行至少要這麼長才敢單靠它認

--- 前後各兩行（去掉縮排），超出檔案的位置是空字串
function M.context(lines, lnum)
  local out = {}
  for i, d in ipairs(M.CONTEXT) do out[i] = vim.trim(lines[lnum + d] or "") end
  return out
end

--- 回傳「對上幾行, 有幾行可以比, 對上的裡面有沒有不只是括號的」；空行到處都是，不算
local function score(lines, lnum, ctx)
  local hit, total, solid = 0, 0, false
  for i, d in ipairs(M.CONTEXT) do
    local want = ctx and ctx[i] or ""
    if want ~= "" then
      total = total + 1
      if vim.trim(lines[lnum + d] or "") == want then
        hit = hit + 1
        solid = solid or want:find("%w") ~= nil
      end
    end
  end
  return hit, total, solid
end
M.score = score

--- e = { lnum, text, ctx }。回傳行號；認不出來或有好幾個一樣像的回 nil
function M.find(e, lines)
  local _, total = score(lines, 0, e.ctx)
  if e.text == "" and total == 0 then
    return e.lnum <= #lines and e.lnum or nil     -- 記在空行上又沒有前後文：無從核對
  end

  local best, at = -1, {}
  for i, l in ipairs(lines) do
    if (e.text == "" or l:find(e.text, 1, true)) and vim.trim(l) == e.text then
      local s = score(lines, i, e.ctx)
      if s > best then
        best, at = s, { i }
      elseif s == best then
        at[#at + 1] = i
      end
    end
  end

  local pick = #at == 1 and at[1] or nil
  if not pick and vim.tbl_contains(at, e.lnum) then pick = e.lnum end
  if not pick then return nil end
  if pick == e.lnum and best == total then return pick end    -- 原封不動（或舊資料沒有前後文）
  local _, _, solid = score(lines, pick, e.ctx)
  if solid and best * 2 >= total then return pick end
  return #at == 1 and #e.text >= MIN_DISTINCT and pick or nil
end

--- 這一行是被「就地改寫」的嗎（相對於被刪掉、換成了別行）
function M.edited_in_place(e, lines, lnum)
  if not e.ctx then return true end
  local prev, nxt = e.ctx[2], e.ctx[3]
  if nxt ~= "" and vim.trim(lines[lnum] or "") == nxt then return false end   -- 下一行遞補上來
  local prev_ok = vim.trim(lines[lnum - 1] or "") == prev
  local next_ok = vim.trim(lines[lnum + 1] or "") == nxt
  return (prev_ok and next_ok) or (prev_ok and prev ~= "") or (next_ok and nxt ~= "")
end

return M
