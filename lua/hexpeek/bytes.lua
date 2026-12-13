-- hexpeek.bytes — 檔案位元組層：分頁讀取、pattern 搜尋（支援 ?? 萬用）、patch
local M = {}

function M.size(path)
  local st = vim.uv.fs_stat(path)
  return st and st.size or nil
end

--- 讀 [off, off+len) 的原始位元組
function M.read(path, off, len)
  local fd, err = io.open(path, "rb")
  if not fd then return nil, err end
  fd:seek("set", off)
  local data = fd:read(len) or ""
  fd:close()
  return data
end

--- 這個檔案看起來是二進位嗎？（前 1KB 有 NUL 或大量不可列印字元）
function M.looks_binary(path)
  local head = M.read(path, 0, 1024)
  if not head or head == "" then return false end
  if head:find("\0", 1, true) then return true end
  local weird = 0
  for i = 1, #head do
    local b = head:byte(i)
    if b < 9 or (b > 13 and b < 32) or b == 127 then weird = weird + 1 end
  end
  return weird > #head * 0.3
end

---------------------------------------------------------------- pattern

--- 把 "7f 45 4c ??" / "7f454c46" / "\"ELF\"" 解析成 { 0x7f, 0x45, 0x4c, false }
--- false = 萬用位元組
function M.parse_pattern(spec)
  spec = vim.trim(spec)
  if spec == "" then return nil, "空的 pattern" end

  -- 引號包起來 = 字串字面值
  local quoted = spec:match('^"(.*)"$') or spec:match("^'(.*)'$")
  if quoted then
    local out = {}
    for i = 1, #quoted do out[i] = quoted:byte(i) end
    return out
  end

  local out = {}
  local compact = spec:gsub("0[xX]", ""):gsub("[%s,]", "")
  if #compact % 2 ~= 0 then return nil, "hex 位數要成雙：" .. spec end
  for i = 1, #compact, 2 do
    local pair = compact:sub(i, i + 1)
    if pair == "??" then
      out[#out + 1] = false
    else
      local b = tonumber(pair, 16)
      if not b then return nil, "看不懂的 hex：" .. pair end
      out[#out + 1] = b
    end
  end
  if #out == 0 then return nil, "空的 pattern" end
  return out
end

local function match_at(chunk, i, pat)
  for k = 1, #pat do
    local want = pat[k]
    if want ~= false and chunk:byte(i + k - 1) ~= want then return false end
  end
  return true
end

--- 從 from 開始找 pattern，回傳第一個命中的 offset（0-based），找不到回 nil。
--- 分塊讀 + 重疊，所以幾百 MB 的 binary 也不會把記憶體吃爆。
function M.find(path, pat, from, chunk_size)
  local size = M.size(path)
  if not size then return nil end
  from = math.max(from or 0, 0)
  chunk_size = chunk_size or 1024 * 256
  local overlap = #pat - 1
  local off = from
  while off < size do
    local chunk = M.read(path, off, chunk_size + overlap)
    if not chunk or #chunk < #pat then return nil end
    for i = 1, #chunk - #pat + 1 do
      if match_at(chunk, i, pat) then
        return off + i - 1
      end
    end
    off = off + chunk_size
  end
  return nil
end

--- 全部命中位置（limit 上限，預設 1000）
function M.find_all(path, pat, limit)
  limit = limit or 1000
  local out, off = {}, 0
  while #out < limit do
    local hit = M.find(path, pat, off)
    if not hit then break end
    out[#out + 1] = hit
    off = hit + 1
  end
  return out
end

---------------------------------------------------------------- patch

local patched = {}   -- path -> 我們上次 patch 完的樣子（大小 + mtime）

local function stamp(path)
  local st = vim.uv.fs_stat(path)
  return st and string.format("%d:%d:%d", st.size, st.mtime.sec, st.mtime.nsec) or nil
end

--- 備份檔名：已經存在的備份一律不覆蓋，改用 .bak.1、.bak.2 …
local function backup_path(path)
  local p, i = path .. ".bak", 0
  while vim.uv.fs_stat(p) do
    i = i + 1
    p = path .. ".bak." .. i
  end
  return p
end

--- 把 bytes（陣列，不可含萬用）寫進 path 的 offset。預設先備份成 <path>.bak。
--- 連續 patch 同一個檔只備份第一次；檔案在中間被別人改過（重新編譯之類）才會再備份一份。
function M.patch(path, offset, pat, opts)
  opts = opts or {}
  local size = M.size(path)
  if not size then return nil, "檔案不存在：" .. path end
  if offset < 0 or offset + #pat > size then
    return nil, string.format("超出檔案範圍（size=%d, 要寫 %d..%d）", size, offset, offset + #pat - 1)
  end
  for _, b in ipairs(pat) do
    if b == false then return nil, "patch 不能用 ?? 萬用位元組" end
  end

  local backup
  local key = vim.uv.fs_realpath(path) or path
  if opts.backup ~= false and not (patched[key] and patched[key] == stamp(path)) then
    backup = backup_path(path)
    local ok, err = vim.uv.fs_copyfile(path, backup, { excl = true })
    if not ok then return nil, "備份失敗，沒有動原檔：" .. tostring(err) end
  end

  local fd, err = io.open(path, "r+b")
  if not fd then return nil, err end
  fd:seek("set", offset)
  local buf = {}
  for i, b in ipairs(pat) do buf[i] = string.char(b) end
  fd:write(table.concat(buf))
  fd:close()
  -- 沒備份過的檔案不記，之後打開備份選項時才會真的備份
  if backup or patched[key] then patched[key] = stamp(path) end
  return { offset = offset, len = #pat, backup = backup }
end

---------------------------------------------------------------- 整數解碼

--- data 從 i（1-based）取 n 個 byte 當無號整數；little = true 為小端
--- 回傳 number（<= 2^53 精確）與 hex 字串（永遠精確，給 64-bit 用）
function M.uint(data, i, n, little)
  if i + n - 1 > #data then return nil end
  local value, hex = 0, {}
  for k = 0, n - 1 do
    local b = data:byte(i + k)
    local shift = little and k or (n - 1 - k)
    value = value + b * (2 ^ (8 * shift))
    hex[little and (n - k) or (k + 1)] = string.format("%02x", b)
  end
  return value, "0x" .. table.concat(hex)
end

--- 有號版本（二補數）
function M.int(data, i, n, little)
  local u = M.uint(data, i, n, little)
  if not u then return nil end
  local half = 2 ^ (8 * n - 1)
  if u >= half then return u - 2 * half end
  return u
end

--- IEEE754 解碼（LuaJIT 沒有 string.unpack，自己拆）
function M.float(data, i, n, little)
  local u = M.uint(data, i, n, little)
  if not u then return nil end
  local mant_bits = n == 4 and 23 or 52
  local exp_bits = n == 4 and 8 or 11
  local bias = 2 ^ (exp_bits - 1) - 1

  local mant = u % (2 ^ mant_bits)
  local rest = math.floor(u / (2 ^ mant_bits))
  local exp = rest % (2 ^ exp_bits)
  local sign = math.floor(rest / (2 ^ exp_bits)) % 2 == 1 and -1 or 1

  if exp == 2 ^ exp_bits - 1 then
    if mant == 0 then return sign * math.huge end
    return 0 / 0
  end
  if exp == 0 then
    if mant == 0 then return sign * 0.0 end
    return sign * math.ldexp(mant / 2 ^ mant_bits, 1 - bias)   -- 非正規數
  end
  return sign * math.ldexp(1 + mant / 2 ^ mant_bits, exp - bias)
end

return M
