-- hexpeek.magic — 開檔第一件事：這到底是什麼東西
-- 只認 magic，不呼叫外部 file(1)，所以在沒有工具的機器上也能用。
local B = require("hexpeek.bytes")

local M = {}

-- { offset, 位元組字面值, 說明 }
M.signatures = {
  { 0, "\x7fELF", "ELF" },
  { 0, "MZ", "PE/DOS (MZ)" },
  { 0, "\xca\xfe\xba\xbe", "Java class / Mach-O fat" },
  { 0, "\xfe\xed\xfa\xce", "Mach-O 32-bit" },
  { 0, "\xfe\xed\xfa\xcf", "Mach-O 64-bit" },
  { 0, "\xcf\xfa\xed\xfe", "Mach-O 64-bit (LE)" },
  { 0, "\x89PNG", "PNG 圖檔" },
  { 0, "GIF8", "GIF 圖檔" },
  { 0, "\xff\xd8\xff", "JPEG 圖檔" },
  { 0, "PK\x03\x04", "ZIP / JAR / APK / docx" },
  { 0, "\x1f\x8b", "gzip" },
  { 0, "BZh", "bzip2" },
  { 0, "\xfd7zXZ", "xz" },
  { 0, "7z\xbc\xaf\x27\x1c", "7-Zip" },
  { 0, "Rar!", "RAR" },
  { 0, "%PDF", "PDF" },
  { 0, "\x00asm", "WebAssembly" },
  { 0, "\x1bLua", "Lua bytecode" },
  { 0, "SQLite format 3", "SQLite 資料庫" },
  { 0, "\xd4\xc3\xb2\xa1", "pcap (LE)" },
  { 0, "\xa1\xb2\xc3\xd4", "pcap (BE)" },
  { 0, "\x0a\x0d\x0d\x0a", "pcapng" },
  { 0, "hsqs", "squashfs" },
  { 0, "\x27\x05\x19\x56", "Linux kernel uImage" },
  { 0, "070701", "cpio (newc)" },
  { 257, "ustar", "tar" },
}

local ELF_CLASS = { [1] = "32-bit", [2] = "64-bit" }
local ELF_DATA = { [1] = "小端 (LSB)", [2] = "大端 (MSB)" }
local ELF_TYPE = {
  [0] = "NONE", [1] = "REL (可重定位 .o)", [2] = "EXEC (執行檔)",
  [3] = "DYN (PIE / 共享函式庫)", [4] = "CORE (core dump)",
}
local ELF_MACHINE = {
  [0x02] = "SPARC", [0x03] = "x86", [0x08] = "MIPS", [0x14] = "PowerPC",
  [0x16] = "S390", [0x28] = "ARM", [0x2a] = "SuperH", [0x32] = "IA-64",
  [0x3e] = "x86-64", [0xb7] = "AArch64", [0xf3] = "RISC-V", [0xf7] = "BPF",
}

--- 解析 ELF header（不依賴 readelf）
function M.elf(head)
  if head:sub(1, 4) ~= "\x7fELF" then return nil end
  local class = head:byte(5)
  local data = head:byte(6)
  local little = data ~= 2
  local e_type = B.uint(head, 17, 2, little)
  local machine = B.uint(head, 19, 2, little)
  local entry_size = class == 2 and 8 or 4
  local entry, entry_hex = B.uint(head, 25, entry_size, little)
  return {
    class = ELF_CLASS[class] or ("class=" .. tostring(class)),
    endian = ELF_DATA[data] or ("data=" .. tostring(data)),
    type = ELF_TYPE[e_type] or ("type=" .. tostring(e_type)),
    machine = ELF_MACHINE[machine] or string.format("machine=0x%x", machine or 0),
    entry = entry_hex,
    entry_num = entry,
    stripped = nil,   -- 這層看不出來，交給 binlens.nvim
  }
end

--- 回傳 { kind = "ELF", desc = "ELF 64-bit 小端 EXEC x86-64", elf = {...} }
function M.detect(path)
  local head = B.read(path, 0, 512)
  if not head or head == "" then return { kind = "empty", desc = "空檔案" } end

  for _, sig in ipairs(M.signatures) do
    local off, magic, name = sig[1], sig[2], sig[3]
    local got = off == 0 and head:sub(1, #magic) or B.read(path, off, #magic)
    if got == magic then
      if name == "ELF" then
        local e = M.elf(head)
        return {
          kind = "ELF",
          elf = e,
          desc = string.format("ELF %s %s · %s · %s · entry %s",
            e.class, e.endian, e.type, e.machine, e.entry),
        }
      end
      return { kind = name, desc = name }
    end
  end

  if B.looks_binary(path) then
    return { kind = "binary", desc = "不認得的二進位格式" }
  end
  return { kind = "text", desc = "看起來是純文字" }
end

return M
