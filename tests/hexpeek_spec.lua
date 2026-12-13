-- hexpeek.nvim 的 headless 測試（拿 nvim 自己的 ELF 當真實素材）
local T = require("helpers")
T.start("hexpeek")

local proj = T.tmp_project("hexpeek")
vim.cmd.cd(proj)

local B = require("hexpeek.bytes")
local dump = require("hexpeek.dump")
local magic = require("hexpeek.magic")
local hp = require("hexpeek").setup({ page_size = 4096 })

--- 寫一個原始位元組檔
local function write_bin(name, s)
  local path = vim.fs.joinpath(proj, name)
  local fd = assert(io.open(path, "wb"))
  fd:write(s)
  fd:close()
  return path
end

---------------------------------------------------------------- dump 排版

local line = dump.line(0x10, "\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00")
T.eq(line,
  "00000010  7f 45 4c 46 02 01 01 00  00 00 00 00 00 00 00 00  |.ELF............|",
  "一行 dump 的排版跟 xxd 一致")

local short = dump.line(0, "AB")
T.match(short, "^00000000  41 42     ", "不足一行時補空白")
T.match(short, "|AB              |$", "ascii 區也補空白")

---------------------------------------------------------------- 游標 <-> 位元組

T.eq(dump.col_of_byte(0), 10, "第 0 個位元組在第 10 欄")
T.eq(dump.col_of_byte(8), 35, "第 8 個位元組因為分組多一格空白")
T.eq(dump.byte_at_col(10), 0, "欄 10 -> 位元組 0")
T.eq(dump.byte_at_col(11), 0, "位元組佔兩個字元，第二個字元也算同一個")
T.eq(dump.byte_at_col(35), 8, "欄 35 -> 位元組 8")
T.eq(dump.byte_at_col(61), 0, "ascii 區第一個字元 -> 位元組 0")
T.eq(dump.byte_at_col(76), 15, "ascii 區最後一個字元 -> 位元組 15")

local row, col = dump.pos_of_offset(0x1000, 0x1023)
T.eq({ row, col }, { 2, 10 + 3 * 3 }, "offset 換算成 (行, 欄)")
T.eq(dump.offset_at(0x1000, 2, 10 + 3 * 3), 0x1023, "再換回來是同一個 offset")

---------------------------------------------------------------- 整數與浮點解碼

local data = "\x01\x02\x03\x04\xff\x00\x00\x80\x3f"
T.eq(B.uint(data, 1, 4, true), 0x04030201, "u32 小端")
T.eq(B.uint(data, 1, 4, false), 0x01020304, "u32 大端")
T.eq(select(2, B.uint(data, 1, 4, true)), "0x04030201", "hex 字串同樣照小端排")
T.eq(B.int(data, 5, 1, true), -1, "0xff 當 i8 是 -1")
T.eq(B.uint(data, 5, 1, true), 255, "0xff 當 u8 是 255")
T.eq(B.float(data, 6, 4, true), 1.0, "00 00 80 3f 小端 = f32 1.0")
T.eq(B.float("\x00\x00\x00\x00\x00\x00\xf0\x3f", 1, 8, true), 1.0, "f64 1.0")
T.eq(B.float("\x00\x00\x00\x00", 1, 4, true), 0.0, "全 0 = 0.0")
T.eq(B.float("\x00\x00\x80\x7f", 1, 4, true), math.huge, "指數全 1、尾數 0 = +inf")

---------------------------------------------------------------- pattern 解析

T.eq(B.parse_pattern("7f 45 4c 46"), { 0x7f, 0x45, 0x4c, 0x46 }, "空白分隔 hex")
T.eq(B.parse_pattern("7f454c46"), { 0x7f, 0x45, 0x4c, 0x46 }, "連在一起的 hex")
T.eq(B.parse_pattern("0x7f 0x45"), { 0x7f, 0x45 }, "0x 前綴")
T.eq(B.parse_pattern("e8 ?? ?? ?? ??"), { 0xe8, false, false, false, false }, "?? 是萬用位元組")
T.eq(B.parse_pattern('"ELF"'), { 0x45, 0x4c, 0x46 }, "引號 = 字串字面值")
T.ok(select(1, B.parse_pattern("7f4")) == nil, "hex 位數不成雙要報錯")

---------------------------------------------------------------- 搜尋

local haystack = write_bin("hay.bin",
  string.rep("\x00", 100) .. "\xe8\x11\x22\x33\x44" .. string.rep("\x00", 50) ..
  "/bin/sh\x00" .. string.rep("\x00", 20) .. "\xe8\xaa\xbb\xcc\xdd")

T.eq(B.find(haystack, B.parse_pattern("e8 11 22 33 44"), 0), 100, "精確 pattern 找得到")
T.eq(B.find(haystack, B.parse_pattern('"/bin/sh"'), 0), 155, "字串找得到")
T.eq(#B.find_all(haystack, B.parse_pattern("e8 ?? ?? ?? ??")), 2, "萬用 pattern 命中兩處 call")
T.eq(B.find(haystack, B.parse_pattern("de ad be ef"), 0), nil, "找不到就回 nil")

-- 跨區塊邊界也要找得到（chunk 分塊時的經典 bug）
T.eq(B.find(haystack, B.parse_pattern("e8 11 22 33 44"), 0, 64), 100, "跨 chunk 邊界仍找得到")

---------------------------------------------------------------- patch

local victim = write_bin("victim.bin", "\x75\x0a" .. string.rep("\x41", 30))
local res = B.patch(victim, 0, B.parse_pattern("90 90"))
T.ok(res ~= nil, "patch 成功")
T.eq(B.read(victim, 0, 2), "\x90\x90", "jne 被改成兩個 nop")
T.ok(vim.fn.filereadable(victim .. ".bak") == 1, "有留備份")
T.eq(B.read(victim .. ".bak", 0, 2), "\x75\x0a", "備份是改之前的內容")
local again = B.patch(victim, 2, B.parse_pattern("cc"))
T.eq(again.backup, nil, "連續 patch 不重複備份")
T.eq(B.read(victim .. ".bak", 0, 3), "\x75\x0a\x41", "第二次 patch 之後，備份仍然是最初的內容")
write_bin("victim.bin", "rebuilt" .. string.rep("\x42", 30))
local rebuilt = B.patch(victim, 0, B.parse_pattern("00"))
T.eq(rebuilt.backup, victim .. ".bak.1", "檔案被換過就另外備份一份，不蓋掉舊的")
T.eq({ B.read(victim .. ".bak", 0, 2), B.read(victim .. ".bak.1", 0, 7) }, { "\x75\x0a", "rebuilt" },
  "兩份備份各自是改之前的內容")
T.ok(select(1, B.patch(victim, 1000, { 0x90 })) == nil, "超出範圍的 patch 被擋下")
T.ok(select(1, B.patch(victim, 0, { false })) == nil, "萬用位元組不能拿來 patch")

---------------------------------------------------------------- magic 辨識

local png = write_bin("a.png", "\x89PNG\r\n\x1a\n" .. string.rep("\x00", 40))
T.eq(magic.detect(png).kind, "PNG 圖檔", "PNG magic")
T.eq(magic.detect(write_bin("a.zip", "PK\x03\x04zzzz")).kind, "ZIP / JAR / APK / docx", "ZIP magic")
T.eq(magic.detect(write_bin("a.txt", "hello world\nthis is text\n")).kind, "text", "純文字")

local elf = vim.v.progpath   -- nvim 自己就是一個 ELF
local info = magic.detect(elf)
T.eq(info.kind, "ELF", "認得 ELF")
T.eq(info.elf.class, "64-bit", "ELF class")
T.eq(info.elf.endian, "小端 (LSB)", "ELF endian")
T.eq(info.elf.machine, "x86-64", "ELF 架構")
T.ok(info.elf.type:find("EXEC") or info.elf.type:find("DYN"), "ELF 型別是執行檔或 PIE")
T.match(info.desc, "^ELF 64%-bit", "描述字串")

---------------------------------------------------------------- 解讀

local rows = require("hexpeek.inspect").at(elf, 0)
local labels = {}
for _, r in ipairs(rows) do labels[r[1]] = r[2] end
T.match(labels["u8"], "127", "ELF 第一個 byte 是 0x7f = 127")
T.match(labels["u32 LE"], "0x464c457f", "前四個 byte 當 u32 小端")
T.ok(labels["f64 LE"] ~= nil, "有 f64 解讀")
T.ok(labels["bits"]:match("^0111 1111$") ~= nil, "bit 展開正確")

local strrows = require("hexpeek.inspect").at(haystack, 155)
local found = false
for _, r in ipairs(strrows) do
  if r[1] == "字串" then found = r[2]:find("/bin/sh") ~= nil end
end
T.ok(found, "指到字串時會顯示字串解讀")

---------------------------------------------------------------- buffer / 導航

local buf = hp.open(elf)
T.ok(buf ~= nil, "hex buffer 開得起來")
T.eq(vim.bo[buf].filetype, "hexpeek", "filetype 標成 hexpeek")
T.eq(vim.bo[buf].modifiable, false, "唯讀，不會不小心改壞")
local blines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
T.eq(#blines, 4096 / 16, "一頁 4096 bytes = 256 行")
T.match(blines[1], "^00000000  7f 45 4c 46", "第一行就是 ELF magic")

vim.api.nvim_win_set_cursor(0, { 1, 10 })
T.eq(hp.cursor_offset(), 0, "游標在第一行第一個位元組 -> offset 0")
vim.api.nvim_win_set_cursor(0, { 2, dump.col_of_byte(3) })
T.eq(hp.cursor_offset(), 0x13, "第二行第 4 個位元組 -> 0x13")

T.ok(hp.goto_offset(0x2005), "跳到 0x2005")
T.eq(hp.state(buf).base, 0x2000, "自動換到 0x2000 那一頁")
T.eq(hp.cursor_offset(), 0x2005, "游標精準落在 0x2005")
T.match(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1], "^00002000", "畫面第一行 offset 換頁了")

hp.page(-1)
T.eq(hp.state(buf).base, 0x1000, "上一頁")
hp.goto_offset(0)
T.eq(hp.state(buf).base, 0, "回到檔頭")
T.ok(not hp.goto_offset(hp.state(buf).size + 10), "超出檔案的 offset 被擋下")

T.match(require("hexpeek.ui").winbar(), "offset 0x0", "winbar 顯示目前 offset")
T.match(require("hexpeek.ui").winbar(), "ELF 64%-bit", "winbar 顯示檔案格式")

---------------------------------------------------------------- 搜尋 + quickfix（在 buffer 上）

local hit = hp.find("45 4c 46")     -- "ELF"
T.ok(hit ~= nil and hit > 0, "在 hex buffer 裡搜尋 bytes")
local n = hp.find_all_qf('"ELF"')
T.ok(n >= 1, "find_all 灌進 quickfix（" .. n .. " 筆）")
T.match(vim.fn.getqflist({ title = 1 }).title, "hexpeek", "quickfix title")
T.match(vim.fn.getqflist()[1].text, "^0x%x+  45 4c 46", "quickfix 顯示 offset 與命中位元組")

---------------------------------------------------------------- quickfix 跳轉

-- 兩個命中在第 0 頁、一個在第 2 頁
local paged = write_bin("有 空格.bin", string.rep("\x00", 0x23) .. "MARK" .. string.rep("\x00", 0x100) ..
  "MARK" .. string.rep("\x00", 0x2000) .. "MARK")
local want = { 0x23, 0x127, 0x212b }
hp.open(paged)
T.eq(hp.find_all_qf('"MARK"'), 3, "三個命中")
local got = {}
for i = 1, 3 do
  vim.cmd("silent cc " .. i)
  got[i] = hp.cursor_offset()
end
T.eq(got, want, "每個命中都跳到那個位元組")
T.eq(vim.bo.filetype, "hexpeek", "跳過去的是 hex 畫面")

vim.cmd("copen")
T.match(vim.api.nvim_buf_get_lines(0, 0, 1, false)[1], "^0x00000023  4d 41", "quickfix 視窗只顯示 offset 與位元組")
vim.api.nvim_win_set_cursor(0, { 2, 0 })
vim.api.nvim_feedkeys(vim.keycode("<CR>"), "xt", false)
T.eq(hp.cursor_offset(), 0x127, "quickfix 裡按 <CR> 也到得了")
vim.cmd("cclose")

hp.page(1)
T.eq(hp.cursor_offset(), 0x1000, "跳過去之後仍然可以換頁")
vim.cmd("silent cc 1")
T.eq(hp.cursor_offset(), 0x23, "換過頁再跳，位置還是對的")

hp.patch(0x23, "90")
vim.cmd("silent cc 3")
vim.cmd("silent cc 1")
T.match(vim.api.nvim_get_current_line(), "90 41 52 4b", "patch 後跳回來看到的是新內容")
vim.cmd("buffer " .. buf)

---------------------------------------------------------------- 資訊面板

local ilines = hp.info_lines(hp.state(buf))
T.match(ilines, "格式    ELF 64%-bit", "資訊面板有格式")
T.match(ilines, "架構    x86%-64", "資訊面板有架構")

local iwin, ibuf = require("hexpeek.ui").info_float()
T.ok(vim.api.nvim_win_is_valid(iwin), "資訊浮動視窗開得起來")
T.eq(#vim.api.nvim_buf_get_lines(ibuf, 0, -1, false), #ilines, "內容行數一致")
vim.api.nvim_win_close(iwin, true)

local maps = {}
for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, "n")) do maps[m.lhs] = true end
T.ok(maps["K"] and maps["]p"] and maps["s"] and maps["go"], "hex buffer 鍵位掛上了")

vim.fn.delete(proj, "rf")
T.finish()
