-- binlens.nvim 的 headless 測試（用系統上真的 ELF：libc 與 /bin/true）
local T = require("helpers")
T.start("binlens")

local elf = require("binlens.elf")
local symbols = require("binlens.symbols")
local disasm = require("binlens.disasm")
local tools = require("binlens.tools")
local bl = require("binlens").setup({})

---------------------------------------------------------------- 前置檢查

for _, t in ipairs({ "readelf", "objdump", "nm", "strings" }) do
  T.ok(tools.have(t), t .. " 在 PATH 裡")
end

local libc
for _, p in ipairs({
  "/lib/x86_64-linux-gnu/libc.so.6",
  "/usr/lib/x86_64-linux-gnu/libc.so.6",
  "/lib64/libc.so.6",
}) do
  if vim.fn.filereadable(p) == 1 then libc = p break end
end
T.ok(libc ~= nil, "找得到 libc 當測試素材")
local small = vim.fn.filereadable("/bin/true") == 1 and "/bin/true" or libc

---------------------------------------------------------------- section 解析

local secs = elf.sections(libc)
T.ok(#secs > 20, "解析出 " .. #secs .. " 個 section")

local text
for _, s in ipairs(secs) do if s.name == ".text" then text = s end end
T.ok(text ~= nil, "找得到 .text")
T.ok(text.addr > 0 and text.size > 0, ".text 的 addr / size 讀得出來")
T.eq(text.type, "PROGBITS", ".text 型別是 PROGBITS")

local bss
for _, s in ipairs(secs) do if s.name == ".bss" then bss = s end end
T.ok(bss ~= nil and bss.type == "NOBITS", ".bss 是 NOBITS")

---------------------------------------------------------------- 位址 <-> offset

local off, sec = elf.addr_to_offset(secs, text.addr)
T.eq(off, text.off, ".text 起始位址換算成檔案 offset")
T.eq(sec.name, ".text", "回傳的 section 正確")

local off2 = elf.addr_to_offset(secs, text.addr + 0x100)
T.eq(off2, text.off + 0x100, "位址加 0x100，offset 也加 0x100")
T.eq(elf.offset_to_addr(secs, off2), text.addr + 0x100, "反向換算對得回去")
T.eq(elf.addr_to_offset(secs, bss.addr + 8), nil, ".bss 在檔案裡沒內容，換算回 nil")
T.eq(elf.addr_to_offset(secs, 0xdeadbeef0000), nil, "亂給的位址回 nil")

---------------------------------------------------------------- ELF header

local h = elf.header(libc)
T.eq(h["Class"], "ELF64", "header: Class")
T.match(h["Machine"], "X86%-64", "header: Machine")
T.ok(h["Entry point address"] ~= nil, "header: entry point")

---------------------------------------------------------------- 符號（stripped 退回動態符號表）

local syms, source = symbols.list(libc)
T.ok(syms ~= nil and #syms > 100, "libc 撈到 " .. (#syms) .. " 個符號")
T.eq(source, "dynamic", "libc 的 symtab 被 strip 過，自動退回 .dynsym")
T.ok(syms[1].addr <= syms[#syms].addr, "符號依位址排序")

local malloc = symbols.by_name(syms, "malloc")
T.ok(malloc ~= nil, "找得到 malloc")
T.ok(malloc.type == "T" or malloc.type == "i" or malloc.type == "W",
  "malloc 是程式碼符號（type = " .. malloc.type .. "）")
T.ok(malloc.size and malloc.size > 0, "有讀到符號大小（nm -S）")

local filtered = symbols.filter(syms, "mall")
T.ok(#filtered >= 1 and #filtered < #syms, "過濾 mall 得到 " .. #filtered .. " 個")
local hit = false
for _, s in ipairs(filtered) do if s.name == "malloc" then hit = true end end
T.ok(hit, "過濾結果含 malloc")

-- 注意：libc 裡 malloc 和 __libc_malloc 是同一個位址的別名，反查回哪個都算對
local back = symbols.by_addr(symbols.functions(syms), malloc.addr + 4)
T.eq(back.addr, malloc.addr, "位址落在 malloc 範圍內 -> 反查回同一個位址的符號")
T.ok(back.name:find("malloc") ~= nil, "反查到的名字是 malloc 的別名之一（" .. back.name .. "）")

local funcs = symbols.functions(syms)
T.ok(#funcs > 50 and #funcs <= #syms, "只留程式碼符號：" .. #funcs .. "/" .. #syms)

local slines = symbols.lines({ { addr = 0x1234, type = "T", size = 32, name = "foo" } })
T.eq(slines[1], "0000000000001234 T 32       foo", "符號表排版")

---------------------------------------------------------------- 反組譯解析

local line = "  1016:\te8 75 0a 00 00       \tcall   1a90 <__libc_start_main@plt+0x5f0>"
local item = disasm.parse_line(line)
T.eq(item.addr, 0x1016, "解析出指令位址")
T.eq(item.bytes, "e8 75 0a 00 00", "解析出原始位元組")
T.match(item.text, "^call", "解析出指令文字")
T.eq(item.target.addr, 0x1a90, "解析出 call 目標位址")
T.eq(item.target.name, "__libc_start_main@plt", "目標符號名（去掉 +offset）")
T.eq(item.target.label, "__libc_start_main@plt+0x5f0", "完整標籤保留")

T.eq(disasm.parse_line("Disassembly of section .text:"), nil, "非指令行不會被誤判")
T.eq(disasm.parse_line("  1014:\tff d0                \tcall   rax").target, nil,
  "間接呼叫（call rax）沒有靜態目標")

local bare = disasm.parse_line("  4011b6:\te8 75 ff ff ff\tcall   0x401130")
T.eq(bare.target.addr, 0x401130, "沒有符號時抓裸位址")

---------------------------------------------------------------- 真的反組譯一段

local dlines = disasm.of_range(libc, malloc.addr, malloc.addr + 64)
T.ok(dlines ~= nil, "objdump 位址範圍反組譯跑得動")
local insns = disasm.parse(dlines)
T.ok(#insns > 3, "解析出 " .. #insns .. " 條指令")
T.eq(insns[1].addr, malloc.addr, "第一條指令就在 malloc 的起始位址")
T.ok(insns[1].bytes:match("^%x%x") ~= nil, "指令帶原始位元組")

---------------------------------------------------------------- attach + 檢視

local t = bl.attach(libc)
T.ok(t ~= nil, "attach 成功")
T.eq(t.path, libc, "掛上的是 libc")
T.eq(t.source, "dynamic", "記錄了符號來源")
T.eq(bl.file_offset(text.addr), text.off, "bl.file_offset 走的是 section 表")

local sbuf = bl.symbols_view("malloc")
T.ok(sbuf ~= nil, "符號表 buffer 開得起來")
local sbody = vim.api.nvim_buf_get_lines(sbuf, 0, -1, false)
T.match(sbody[1], "動態符號：這個檔 strip 過", "標頭說明符號來源")
T.match(sbody[3], "malloc", "第一筆就是符號")

local ui = require("binlens.ui")
local win = vim.fn.bufwinid(sbuf)
vim.api.nvim_win_set_cursor(win, { 3, 0 })
local at = ui.symbol_at_cursor(sbuf)
T.ok(at ~= nil and at.name:find("malloc") ~= nil, "游標對得到符號物件")

local maps = {}
for _, m in ipairs(vim.api.nvim_buf_get_keymap(sbuf, "n")) do maps[m.lhs] = true end
T.ok(maps["<CR>"] and maps["x"] and maps["X"] and maps["f"], "符號表鍵位掛上了")

---------------------------------------------------------------- 反組譯視窗（含 stripped 退路）

local dbuf = bl.disasm_view("malloc")
T.ok(dbuf ~= nil, "反組譯 buffer 開得起來")
T.eq(vim.bo[dbuf].filetype, "asm", "filetype = asm，吃得到 asm 語法高亮")
local dbody = vim.api.nvim_buf_get_lines(dbuf, 0, -1, false)
T.match(dbody[1], "用位址範圍反組譯", "名字只在 .dynsym 時自動改用位址範圍")
local found_insn = false
for _, l in ipairs(dbody) do
  if disasm.parse_line(l) then found_insn = true break end
end
T.ok(found_insn, "buffer 裡真的有指令")

local dmaps = {}
for _, m in ipairs(vim.api.nvim_buf_get_keymap(dbuf, "n")) do dmaps[m.lhs] = true end
T.ok(dmaps["<CR>"] and dmaps["<BS>"] and dmaps["x"], "反組譯鍵位掛上了")

---------------------------------------------------------------- 跟著 call 走 + 退回

bl.attach(small)
local d2 = bl.disasm_view(0x1000)   -- .text 附近，一定有指令
T.ok(d2 ~= nil, "用位址反組譯")
local before = #bl.history
bl.disasm_view(0x1100)
T.eq(#bl.history, before + 1, "跳下一個時把上一個推進 history")
bl.back()
T.eq(#bl.history, before, "退回時 history 彈掉一層")

---------------------------------------------------------------- strings

bl.attach(small)
local n = bl.strings_qf(4)
T.ok(n > 0, "strings 灌了 " .. n .. " 筆進 quickfix")
T.match(vim.fn.getqflist({ title = 1 }).title, "binlens strings", "quickfix title")
T.match(vim.fn.getqflist()[1].text, "^0x%x+", "每筆帶檔案 offset")

local hp = require("hexpeek")
local ok_jumps = 0
for i, q in ipairs(vim.fn.getqflist()) do
  vim.cmd("silent cc " .. i)
  if hp.cursor_offset() == tonumber(q.text:match("^0x(%x+)"), 16) then ok_jumps = ok_jumps + 1 end
end
T.eq(ok_jumps, n, "每一條字串都跳到它的 hex")
bl.target = nil
T.eq((bl.attach(nil) or {}).path, small, "在跳過去的 hex 畫面裡 :BinLens 認得是哪個檔")
vim.cmd("enew")

---------------------------------------------------------------- xrefs

local all = disasm.parse(require("binlens.tools").run("objdump", { "-d", "-C", "-M", "intel", "-w", small }))
local target
for _, i in ipairs(all) do
  if i.text:match("^call") and i.target and i.target.addr then target = i break end
end
T.ok(target ~= nil, "找得到一條有目標的 call 當測試對象")

local refs = bl.xrefs(target.target.addr)
T.ok(#refs > 0, string.format("0x%x 有 %d 個 xref", target.target.addr, #refs))
local self_hit = false
for _, r in ipairs(refs) do if r.addr == target.addr then self_hit = true end end
T.ok(self_hit, "剛剛那條 call 自己有出現在 xref 結果裡")

local nx = bl.xrefs_qf(target.target.addr)
T.eq(nx, #refs, "xrefs 灌 quickfix 筆數一致")
T.match(vim.fn.getqflist({ title = 1 }).title, "binlens xrefs", "xrefs quickfix title")

-- 跳轉：每一筆都要停在那條指令上，不是打開原始 binary
local landed = 0
for i, r in ipairs(refs) do
  vim.cmd("silent cc " .. i)
  if disasm.addr_of(vim.api.nvim_get_current_line()) == r.addr then landed = landed + 1 end
end
T.eq(landed, #refs, "每一筆 xref 都跳到對應的指令")
T.eq(vim.bo.filetype, "asm", "跳過去的是反組譯畫面")

vim.cmd("copen")
T.match(vim.api.nvim_buf_get_lines(0, 0, 1, false)[1], "^0x%x+  在 ", "quickfix 視窗只顯示位址與指令")
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.api.nvim_feedkeys(vim.keycode("<CR>"), "xt", false)
T.eq(disasm.addr_of(vim.api.nvim_get_current_line()), refs[1].addr, "quickfix 裡按 <CR> 也到得了")
vim.cmd("cclose")

-- 換了 binary 再回舊清單：要掛回清單所屬的那個
vim.cmd("enew")
bl.attach(libc)
vim.cmd("silent cc 1")
T.eq(bl.target.path, small, "跳回舊清單時掛回原本的 binary")
T.eq(disasm.addr_of(vim.api.nvim_get_current_line()), refs[1].addr, "buffer 重新載入後仍停在同一條指令")

-- 沒有符號可以圈範圍時，退回命中點附近的指令
local saved = bl.target.symbols
bl.target.symbols = {}
bl.xrefs_qf(target.target.addr)
vim.cmd("silent cc 1")
T.eq(disasm.addr_of(vim.api.nvim_get_current_line()), refs[1].addr, "沒有符號也跳得到")
bl.target.symbols = saved

---------------------------------------------------------------- section 表 / header 視窗

local secbuf = bl.sections_view()
T.ok(secbuf ~= nil, "section 表視窗")
T.match(vim.api.nvim_buf_get_lines(secbuf, 2, 3, false)[1], "^Nr%s+Name", "section 表有欄位標題")

local hbuf = bl.header_view()
T.ok(hbuf ~= nil, "ELF header 視窗")
T.match(vim.api.nvim_buf_get_lines(hbuf, 0, -1, false), "Class%s+ELF64", "header 視窗有 Class")

---------------------------------------------------------------- 錯誤處理

T.ok(bl.attach("/nonexistent/nope.bin") == nil, "檔案不存在時 attach 回 nil")
local _, err = tools.run("readelf", { "-S", "/nonexistent/nope.bin" })
T.ok(err ~= nil, "工具失敗時回錯誤訊息")

T.finish()
