-- binlens.elf — 把 readelf 的輸出解析成資料結構
--
-- 最有價值的產物是 section 表：有了它才能把「虛擬位址」換算成「檔案 offset」，
-- 也才接得上 hexpeek——在反組譯裡看到 0x401136，一鍵跳到檔案裡對應的位元組。
local tools = require("binlens.tools")

local M = {}

--- readelf -hW 解析成 key -> value
function M.header(path)
  local lines, err = tools.run("readelf", { "-hW", path })
  if not lines then return nil, err end
  local h = {}
  for _, l in ipairs(lines) do
    local k, v = l:match("^%s*([^:]+):%s+(.+)$")
    if k then h[vim.trim(k)] = vim.trim(v) end
  end
  return h
end

--- readelf -SW 解析成 { {nr, name, type, addr, off, size, flags}, ... }
function M.sections(path)
  local lines, err = tools.run("readelf", { "-SW", path })
  if not lines then return nil, err end
  local out = {}
  for _, l in ipairs(lines) do
    -- [ 5] .dynsym  DYNSYM  0000000000004ad0 004ad0 011b80 18   A  6   1  8
    local nr, rest = l:match("^%s*%[%s*(%d+)%]%s+(.*)$")
    if nr then
      local name, typ, addr, off, size, es, flags =
        rest:match("^(%S*)%s+(%u[%u%d_]*)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%x+)%s*(%a*)")
      if not name then
        -- 沒有名字的 section（第 0 個）
        typ, addr, off, size = rest:match("^(%u[%u%d_]*)%s+(%x+)%s+(%x+)%s+(%x+)")
        name = ""
      end
      if typ then
        out[#out + 1] = {
          nr = tonumber(nr),
          name = name,
          type = typ,
          addr = tonumber(addr, 16),
          off = tonumber(off, 16),
          size = tonumber(size, 16),
          entsize = es and tonumber(es, 16) or 0,
          flags = flags or "",
        }
      end
    end
  end
  return out
end

--- 虛擬位址 -> 檔案 offset（NOBITS 例如 .bss 在檔案裡沒內容，回 nil）
function M.addr_to_offset(sections, addr)
  for _, s in ipairs(sections) do
    if s.type ~= "NOBITS" and s.addr > 0 and addr >= s.addr and addr < s.addr + s.size then
      return s.off + (addr - s.addr), s
    end
  end
  return nil
end

--- 檔案 offset -> 虛擬位址
function M.offset_to_addr(sections, off)
  for _, s in ipairs(sections) do
    if s.type ~= "NOBITS" and s.size > 0 and off >= s.off and off < s.off + s.size then
      return s.addr + (off - s.off), s
    end
  end
  return nil
end

--- 位址落在哪個 section
function M.section_of(sections, addr)
  local _, s = M.addr_to_offset(sections, addr)
  return s
end

--- 排版成畫面可讀的 section 表
function M.section_lines(sections)
  local out = { string.format("%-3s %-22s %-12s %-18s %-10s %-10s %s",
    "Nr", "Name", "Type", "Addr", "Off", "Size", "Flg") }
  for _, s in ipairs(sections) do
    out[#out + 1] = string.format("%-3d %-22s %-12s 0x%-16x 0x%-8x 0x%-8x %s",
      s.nr, s.name, s.type, s.addr, s.off, s.size, s.flags)
  end
  return out
end

return M
