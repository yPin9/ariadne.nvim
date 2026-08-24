-- binlens.symbols — nm 的輸出解析；靜態符號被 strip 掉時自動退回動態符號
local tools = require("binlens.tools")

local M = {}

-- nm 的型別字母：小寫 = local，大寫 = global
M.type_desc = {
  T = "程式碼 (.text)", t = "程式碼 (local)",
  D = "已初始化資料", d = "已初始化資料 (local)",
  B = "未初始化 (.bss)", b = "未初始化 (local)",
  R = "唯讀資料", r = "唯讀資料 (local)",
  W = "weak", V = "weak object", U = "未定義（外部）",
  A = "絕對值", i = "間接函式 (ifunc)", n = "註解區段",
}

local function parse(lines, dynamic)
  local out = {}
  for _, l in ipairs(lines) do
    -- 有 -S 時：addr size type name；沒有 size 時：addr type name
    local addr, size, typ, name = l:match("^(%x+)%s+(%x+)%s+(%a)%s+(.+)$")
    if not addr then
      addr, typ, name = l:match("^(%x+)%s+(%a)%s+(.+)$")
      size = nil
    end
    if addr and name then
      -- 動態符號會帶版本後綴：malloc@@GLIBC_2.2.5 / gettext@GLIBC_2.2.5
      -- 對使用者來說名字就是 malloc，版本另外收著
      local base, ver = name:match("^(.-)@@?([%w_.]+)$")
      out[#out + 1] = {
        addr = tonumber(addr, 16),
        size = size and tonumber(size, 16) or nil,
        type = typ,
        name = base or name,
        version = ver,
        raw = name,
        dynamic = dynamic,
      }
    end
  end
  table.sort(out, function(a, b)
    if a.addr == b.addr then return a.name < b.name end
    return a.addr < b.addr
  end)
  return out
end

--- 列出符號。stripped 的檔案會自動改用 nm -D（動態符號表）。
--- 回傳 symbols, source（"static" | "dynamic"）
function M.list(path, opts)
  opts = opts or {}
  local args = { "-C", "--defined-only", "-S", path }
  local lines, err = tools.run("nm", args)
  local syms = lines and parse(lines, false) or {}
  if #syms > 0 then return syms, "static" end

  -- strip 過的檔案：退回動態符號表（.dynsym 通常還在）
  local dyn_lines, derr = tools.run("nm", { "-D", "-C", "--defined-only", "-S", path })
  if not dyn_lines then
    return nil, nil, err or derr or "沒有符號"
  end
  local dyn = parse(dyn_lines, true)
  if #dyn == 0 then
    return nil, nil, "這個檔案沒有任何符號（完全 strip 過？試試 :BinStrings 或 tags 後備）"
  end
  return dyn, "dynamic"
end

--- 只留下程式碼符號（追函式時用）
function M.functions(syms)
  local out = {}
  for _, s in ipairs(syms) do
    if s.type == "T" or s.type == "t" or s.type == "W" or s.type == "i" then
      out[#out + 1] = s
    end
  end
  return out
end

function M.filter(syms, pattern)
  if not pattern or pattern == "" then return syms end
  local ok = pcall(string.find, "", pattern)
  local out = {}
  for _, s in ipairs(syms) do
    local hit
    if ok then
      hit = s.name:lower():find(pattern:lower()) ~= nil
    else
      hit = s.name:lower():find(pattern:lower(), 1, true) ~= nil
    end
    if hit then out[#out + 1] = s end
  end
  return out
end

--- 名字比對：去掉版本後綴的名字或原始名字都認
function M.by_name(syms, name)
  for _, s in ipairs(syms) do
    if s.name == name or s.raw == name then return s end
  end
  return nil
end

--- 位址落在哪個符號裡（反組譯時把裸位址翻回名字）
function M.by_addr(syms, addr)
  local best
  for _, s in ipairs(syms) do
    if s.addr <= addr then
      if not s.size or addr < s.addr + s.size then
        if not best or s.addr > best.addr then best = s end
      end
    end
  end
  return best
end

--- 排版成畫面行
function M.lines(syms)
  local out = {}
  for _, s in ipairs(syms) do
    out[#out + 1] = string.format("%016x %s %-8s %s%s",
      s.addr, s.type, s.size and string.format("%d", s.size) or "-", s.name,
      s.version and ("  @" .. s.version) or "")
  end
  return out
end

return M
