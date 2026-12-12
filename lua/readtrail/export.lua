-- readtrail.export — 把軌跡變成一篇可交出去的 markdown 讀碼筆記
local rt = require("readtrail")

local M = {}

local FENCE = {
  c = "c", h = "c", cpp = "cpp", cc = "cpp", hpp = "cpp", cxx = "cpp",
  lua = "lua", py = "python", rs = "rust", go = "go", js = "javascript",
  ts = "typescript", sh = "bash", s = "asm", asm = "asm", zig = "zig",
  java = "java", rb = "ruby", pl = "perl", md = "markdown",
}

local function fence_of(file)
  return FENCE[(file:match("%.([%w_]+)$") or ""):lower()] or ""
end

--- 讀 file 的 [from, to] 行（1-based，超出範圍自動夾住）
local function slice(path, from, to)
  local lines = {}
  local fd = io.open(path, "r")
  if not fd then return lines end
  local n = 0
  for line in fd:lines() do
    n = n + 1
    if n >= from and n <= to then lines[#lines + 1] = { n, line } end
    if n > to then break end
  end
  fd:close()
  return lines
end

--- 產出 markdown 內容（回傳 lines 陣列）
function M.build(opts)
  opts = opts or {}
  rt.check()
  local ctx = opts.context_lines or rt.config.context_lines
  local st = rt.state()
  local name = vim.fn.fnamemodify(st.root, ":t")
  local out = {}
  local function put(s) out[#out + 1] = s end

  put("# 讀碼軌跡：" .. name)
  put("")
  put(string.format("> %d 個點 · %s · root `%s`", #st.entries, os.date("%Y-%m-%d %H:%M"), st.root))
  put("")

  if #st.entries == 0 then
    put("_（空的軌跡）_")
    return out
  end

  -- 總表：一眼看完整條線
  put("| # | tag | 位置 | 註記 |")
  put("|---|-----|------|------|")
  for i, e in ipairs(st.entries) do
    local note = (e.note ~= "" and e.note or e.text):gsub("|", "\\|")
    if rt.is_stale(e) then note = "⚠ 可能已失效：" .. note end
    put(string.format("| %d | %s | `%s:%d` | %s |", i, e.tag, e.file, e.lnum, note))
  end
  put("")
  put("---")
  put("")

  -- 逐點展開：註記 + 帶行號的程式碼片段
  for i, e in ipairs(st.entries) do
    put(string.format("## %d. [%s] `%s:%d`", i, e.tag, e.file, e.lnum))
    put("")
    if e.note ~= "" then
      put("> " .. e.note)
      put("")
    end
    local path = rt.abspath(e.file)
    local lost = rt.is_stale(e)
    if lost then
      put("⚠ 這段程式碼已經變了，下面是當時記下的那一行：")
      put("")
    end
    local rows = lost and {} or slice(path, math.max(1, e.lnum - ctx), e.lnum + ctx)
    if #rows > 0 then
      put("```" .. fence_of(e.file))
      for _, row in ipairs(rows) do
        local marker = row[1] == e.lnum and ">" or " "
        put(string.format("%s %4d | %s", marker, row[1], row[2]))
      end
      put("```")
    elseif e.text ~= "" then
      put("```" .. fence_of(e.file))
      put(e.text)
      put("```")
    end
    put("")
  end

  return out
end

--- 寫到檔案；預設 <root>/.readtrail.md
function M.write(path)
  path = path or vim.fs.joinpath(rt.state().root, rt.config.export_file)
  local lines = M.build()
  local fd, err = io.open(path, "w")
  if not fd then
    vim.notify("readtrail: 寫不了 " .. path .. " (" .. tostring(err) .. ")", vim.log.levels.ERROR)
    return nil
  end
  fd:write(table.concat(lines, "\n"), "\n")
  fd:close()
  return path
end

return M
