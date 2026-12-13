-- readtrail.nvim 的 headless 測試
local T = require("helpers")
T.start("readtrail")

local proj = T.tmp_project("readtrail")
T.write_file(vim.fs.joinpath(proj, "src/main.c"), {
  "#include <stdio.h>",
  "",
  "static int parse_header(const char *buf) {",
  "  return buf[0];",
  "}",
  "",
  "int main(void) {",
  "  return parse_header(\"x\");",
  "}",
})
T.write_file(vim.fs.joinpath(proj, "src/util.c"), {
  "void helper(void) {",
  "  /* nothing */",
  "}",
})

vim.cmd.cd(proj)

local rt = require("readtrail").setup({ auto_save = true })
rt.reload()
T.eq(rt.state().root, vim.fs.normalize(proj), "root 認到 .git 所在目錄")
T.eq(#rt.list(), 0, "全新專案軌跡是空的")

---------------------------------------------------------------- add

vim.cmd.edit(vim.fs.joinpath(proj, "src/main.c"))
vim.api.nvim_win_set_cursor(0, { 3, 0 })
local i1 = rt.add({ note = "解析入口", tag = "entry" })
T.eq(i1, 1, "第一個點索引是 1")

local e1 = rt.list()[1]
T.eq(e1.file, "src/main.c", "檔名存成相對於 root 的路徑")
T.eq(e1.lnum, 3, "行號來自游標")
T.eq(e1.text, "static int parse_header(const char *buf) {", "行內容一併存下")
T.eq(e1.tag, "entry", "tag 有帶到")

vim.api.nvim_win_set_cursor(0, { 8, 2 })
rt.add({ note = "呼叫點" })
T.eq(rt.list()[2].tag, "mark", "沒給 tag 時用 default_tag")
T.eq(rt.list()[2].col, 3, "col 存 1-based")

-- 不開 buffer，直接用參數記（程式化用法）
rt.add({ file = vim.fs.joinpath(proj, "src/util.c"), lnum = 2, note = "之後再看" })
T.eq(#rt.list(), 3, "三個點")
T.eq(rt.list()[3].text, "/* nothing */", "沒開 buffer 時從磁碟撈那一行（前後空白 trim 掉）")

---------------------------------------------------------------- 持久化

local reloaded = require("readtrail.store").load(rt.state().root)
T.eq(#reloaded.entries, 3, "寫檔後重新讀回來還是三個點")
T.eq(reloaded.entries[1].note, "解析入口", "註記有寫進 JSON")

---------------------------------------------------------------- 編修

T.eq(rt.move(1, 1), 2, "move 回傳新位置")
T.eq(rt.list()[1].note, "呼叫點", "順序真的換了")
rt.move(2, -1) -- 換回來
T.eq(rt.list()[1].note, "解析入口", "換回原順序")

rt.set_note(2, "改過的註記")
T.eq(rt.list()[2].note, "改過的註記", "set_note 生效")
T.ok(rt.remove(3), "remove 回傳 true")
T.eq(#rt.list(), 2, "刪掉一個剩兩個")
T.ok(not rt.remove(99), "刪不存在的索引回傳 false")

---------------------------------------------------------------- extmark / sign / sync

vim.cmd.edit(vim.fs.joinpath(proj, "src/main.c"))
rt.refresh(0)
local marks = vim.api.nvim_buf_get_extmarks(0, rt.ns, 0, -1, { details = true })
T.eq(#marks, 2, "main.c 上放了兩個 extmark")
T.eq(marks[1][2], 2, "第一個 extmark 落在第 3 行（0-based 2）")
T.match(marks[1][4].sign_text, "1", "sign 顯示序號")

-- 在標記行之前插兩行後存檔 → extmark 跟著飄 → BufWritePost autocmd 把新行號寫回 entry
vim.api.nvim_buf_set_lines(0, 0, 0, false, { "/* new */", "/* lines */" })
vim.cmd.write()
T.eq(rt.list()[1].lnum, 5, "存檔後軌跡點行號自動修正 3 -> 5（BufWritePost autocmd）")
T.ok(not rt.sync(0), "已同步過的 buffer 再 sync 不會標髒")

---------------------------------------------------------------- quickfix

local n = rt.to_quickfix(false)
T.eq(n, 2, "quickfix 灌了兩筆")
local qf = vim.fn.getqflist()
T.eq(#qf, 2, "getqflist 拿得到")
T.match(vim.fn.getqflist({ title = 1 }).title, "readtrail", "quickfix title 標了來源")
T.match(qf[1].text, "%[entry%] 解析入口", "quickfix 文字帶 tag 與註記")

---------------------------------------------------------------- UI 渲染

local lines = require("readtrail.ui").lines()
T.eq(#lines, 2, "清單兩行")
T.match(lines[1], "%[entry%] src/main%.c:5", "清單列出 tag 與位置")
T.match(lines[1], "— 解析入口", "清單顯示註記")

---------------------------------------------------------------- 匯出 markdown

local out = vim.fs.joinpath(proj, "notes.md")
local path = require("readtrail.export").write(out)
T.eq(path, out, "export.write 回傳寫出的路徑")
local md = T.read_file(out)
T.match(md, "^# 讀碼軌跡：", "有標題")
T.match(md, "| 1 | entry | `src/main%.c:5` | 解析入口 |", "總表列出第一筆")
T.match(md, "## 1%. %[entry%] `src/main%.c:5`", "逐點段落")
T.match(md, "```c", "程式碼區塊用副檔名推出 c")
T.match(md, ">%s+5 | static int parse_header", "目標行有 > 標記且帶行號")
T.match(md, "%s+3 | ", "帶上下文行")

---------------------------------------------------------------- 使用者命令

T.ok(vim.fn.exists(":ReadtrailAdd") == 2, "plugin/ 有被載入，命令存在")
vim.cmd.edit(vim.fs.joinpath(proj, "src/main.c"))
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.cmd("ReadtrailAdd +todo 這裡之後要回來看")
local last = rt.list()[#rt.list()]
T.eq(last.tag, "todo", ":ReadtrailAdd 的 +tag 前綴有解析")
T.eq(last.note, "這裡之後要回來看", "剩下的字當註記")

vim.cmd("ReadtrailNote 換一個註記")
T.eq(rt.list()[#rt.list()].note, "換一個註記", ":ReadtrailNote 改到游標所在的點")

---------------------------------------------------------------- 浮動視窗

local ui = require("readtrail.ui")
local win = ui.open()
T.ok(vim.api.nvim_win_is_valid(win), "清單視窗開起來了")
T.eq(vim.api.nvim_win_get_config(win).relative, "editor", "是浮動視窗")
T.eq(#vim.api.nvim_buf_get_lines(ui.buf, 0, -1, false), #rt.list(), "視窗行數 = 軌跡點數")
local maps = {}
for _, m in ipairs(vim.api.nvim_buf_get_keymap(ui.buf, "n")) do maps[m.lhs] = true end
T.ok(maps["<CR>"] and maps["dd"] and maps["q"] and maps["J"], "buffer-local 鍵位都掛上了")
ui.close()
T.ok(ui.win == nil and not vim.api.nvim_win_is_valid(win), "關得掉")

---------------------------------------------------------------- 檔案在 nvim 外面被改過

rt.clear()
vim.cmd("silent! %bwipeout!")
local src = vim.fs.joinpath(proj, "src/drift.c")
local V1 = {
  "int alpha(void) {", "  setup();", "  return 0;", "}", "",
  "int beta(int x) {", "  check(x);", "  return 0;", "}",
}
T.write_file(src, V1)
rt.add({ file = src, lnum = 6, note = "beta 入口" })
rt.add({ file = src, lnum = 8, note = "beta 的回傳" })
local function at() return vim.tbl_map(function(e) return rt.is_stale(e) and "stale" or e.lnum end, rt.list()) end

local V2 = vim.list_extend({ "#include <new.h>", "", "int zero(void) {", "  return 0;", "}", "" }, V1)
T.write_file(src, V2)
rt.check()
T.eq(at(), { 12, 14 }, "上面多了六行：兩個點都跟過去，重複的 return 0 靠前後文認對")

vim.cmd.edit(src)
T.write_file(src, V1)
vim.cmd("silent edit!")
T.eq(at(), { 6, 8 }, "開著的檔案重新載入時也會核對")
local dm = vim.api.nvim_buf_get_extmarks(0, rt.ns, 0, -1, {})
T.eq({ dm[1][2], dm[2][2] }, { 5, 7 }, "sign 畫在核對後的位置")
vim.cmd("bwipeout!")

T.write_file(src, { "int alpha(void) {", "  setup();", "  return 0;", "}", "", "", "", "", "" })
rt.check()
T.eq(at(), { "stale", "stale" }, "beta 整個刪掉：標失效，不會跳到 alpha 的 return 0")
T.eq(rt.list()[2].lnum, 8, "失效時保留原本的記錄")
T.match(require("readtrail.ui").lines()[1], "⚠ 可能已失效", "清單看得出失效")
rt.to_quickfix(false)
T.match(vim.fn.getqflist()[1].text, "可能已失效", "quickfix 看得出失效")
local smd = require("readtrail.export").build()
T.match(smd, "當時記下的那一行：\n\n```c\nint beta%(int x%) {", "匯出失效的點時放當時的程式碼，不放錯的")
T.ok(rt.jump(1), "失效的點仍然跳得過去")
T.match(vim.fn.execute("messages"), "程式碼已經變了", "跳過去時有警告")
vim.cmd("bwipeout!")

T.write_file(src, V1)
rt.check()
T.eq(at(), { 6, 8 }, "切回原本的版本就自己恢復")

os.remove(src)
rt.check()
T.eq(at(), { "stale", "stale" }, "檔案不見了也算失效")
T.write_file(src, V1)
rt.check()

-- 在 nvim 裡編輯：改寫那一行、還沒存檔就重畫、刪掉那一行
vim.cmd.edit(src)
vim.api.nvim_buf_set_lines(0, 0, 0, false, { "// 1", "// 2" })
rt.refresh(0)
vim.cmd("silent write")
T.eq(at(), { 8, 10 }, "存檔前重畫過，飄掉的位置也不會被打回舊行號")
vim.api.nvim_buf_set_text(0, 7, 0, 7, -1, { "int beta(long x) {" })
vim.cmd("silent write")
T.eq({ at()[1], rt.list()[1].text }, { 8, "int beta(long x) {" }, "就地改寫那一行：記錄跟著更新")
vim.api.nvim_win_set_cursor(0, { 8, 0 })
vim.cmd("silent normal! O// 說明")
vim.cmd("silent write")
T.eq(at(), { 9, 11 }, "在記號正上方插一行")
vim.api.nvim_buf_set_lines(0, 8, 9, false, {})
vim.cmd("silent write")
T.eq(at(), { "stale", 10 }, "刪掉那一行：標失效，不會默默黏到下一行")

-- 舊版存的點沒有前後文
local loc = require("readtrail.locate")
T.eq(loc.find({ lnum = 6, text = "int beta(int x) {" }, V2), 12, "舊資料：夠獨特的行仍然找得到")
T.eq(loc.find({ lnum = 8, text = "return 0;" }, V2), nil, "舊資料：到處都有的行不亂猜")
T.eq(loc.find({ lnum = 8, text = "return 0;" }, V1), 8, "舊資料：原地沒變就維持")

---------------------------------------------------------------- 兩個 nvim 同時開

rt.clear()
vim.cmd("silent! %bwipeout!")
T.write_file(src, V1)
local store = require("readtrail.store")
local function notes(list) return vim.tbl_map(function(e) return e.note end, list) end
for i, n in ipairs({ "一", "二", "三" }) do rt.add({ file = src, lnum = i, note = n }) end

local B = store.load(rt.state().root)         -- 另一個 nvim，從同一份檔案開始
table.insert(B.entries, { file = "src/drift.c", lnum = 6, col = 1, text = "int beta(int x) {", note = "B 加的", tag = "mark" })
B.entries[2].tag = "key"
table.remove(B.entries, 3)
T.ok(store.save(B), "B 存檔")

rt.set_note(2, "二改")                         -- A 還不知道 B 做了什麼
local disk = store.load(rt.state().root).entries
T.eq(notes(disk), { "一", "二改", "B 加的" }, "A 存檔後：B 新增的還在、B 刪的沒有復活、A 的修改有寫進去")
T.eq(disk[2].tag, "key", "同一筆改不同欄位，兩邊都保留")

store.pull(B)
rt.remove(1)
B.entries[1].note = "一改"
store.save(B)
T.eq(notes(store.load(rt.state().root).entries), { "二改", "B 加的", "一改" }, "A 刪掉、B 同時在改：保留有改的那筆")
rt.check()
T.eq(#rt.list(), 3, "開清單時看得到 B 的點")
rt.move(3, -2)
rt.move(1, 1)
store.save(B)
T.eq(notes(store.load(rt.state().root).entries), notes(rt.list()), "B 沒搬過順序，就不會把 A 搬的打回去")
rt.clear()
store.save(B)
T.eq(#store.load(rt.state().root).entries, 0, "A 清空之後，B 沒改過的點不會復活")

---------------------------------------------------------------- 記號檔壞掉

rt.add({ file = src, lnum = 1, note = "救得回來" })
local jpath = store.path_for(rt.state().root)
local raw = T.read_file(jpath)[1]
T.write_file(jpath, { raw:sub(1, -5) })
rt.reload()
rt.add({ file = src, lnum = 2, note = "新的" })
local aside = vim.fn.glob(jpath .. ".corrupt-*", true, true)
T.eq(#aside, 1, "壞掉的檔另存在旁邊")
T.match(T.read_file(aside[1]), "救得回來", "舊內容還在")
T.match(vim.fn.execute("messages"), "記號檔讀不懂，已另存成", "有警告")
T.eq(notes(store.load(rt.state().root).entries), { "新的" }, "之後照常使用")

-- 舊版沒有 id 的檔案：兩個 nvim 要認出是同一筆
T.write_file(jpath, { vim.json.encode({ version = 1, entries = { { file = "src/drift.c", lnum = 1, col = 1, text = V1[1], note = "舊", tag = "mark" } } }) })
rt.reload()
local B2 = store.load(rt.state().root)
rt.set_note(1, "舊改")
store.save(B2)
T.eq(notes(store.load(rt.state().root).entries), { "舊改" }, "舊格式不會變成兩筆")

---------------------------------------------------------------- 清空

rt.clear()
T.eq(#rt.list(), 0, "clear 清空")
T.eq(#require("readtrail.store").load(rt.state().root).entries, 0, "清空有寫進檔案")

vim.fn.delete(proj, "rf")
T.finish()
