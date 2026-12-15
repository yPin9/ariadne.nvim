-- codemap.nvim 的 headless 測試
-- git 指令走 codemap.scan.run，換成假的就不需要真的 repo 與歷史。
local T = require("helpers")
T.start("codemap")

vim.g.mapleader = " "
local scan = require("codemap.scan")
local cm = require("codemap").setup({ hot_limit = 3, files_per_dir = 1 })
local ui = require("codemap.ui")

---------------------------------------------------------------- 小工具

T.eq(scan.count_lines(""), 0, "空檔 0 行")
T.eq(scan.count_lines("a\nb\n"), 2, "結尾有換行")
T.eq(scan.count_lines("a\nb"), 2, "最後一行沒換行也算")
T.eq(scan.lang_of("src/net.c"), "C", "認副檔名")
T.eq(scan.lang_of("lib/x.HPP"), "C++", "副檔名不分大小寫")
T.eq(scan.lang_of("sub/Makefile"), "Makefile", "沒副檔名的靠檔名認")
T.eq(scan.lang_of("LICENSE"), nil, "認不得就是 nil")
T.eq(ui.num(1234567), "1,234,567", "千分位")
T.eq(ui.num(999), "999", "三位數不加逗號")
T.eq(ui.wrap("abcdef", 4), { "abcd", "ef" }, "依寬度折行")
T.eq(ui.wrap("中文字", 4), { "中文", "字" }, "中文一個字算兩格")
T.eq(ui.wrap("ab cd", 2), { "ab", "cd" }, "折行處的空白丟掉")
T.eq(ui.wrap("用 bear -- make", 12), { "用 bear --", "make" }, "優先斷在空白，不切開單字")

---------------------------------------------------------------- 入口點規則

local c = table.concat({
  "int main(int argc, char **argv);",     -- 宣告，不算
  "static void helper(void) {}",
  "int main(int argc, char **argv) {",
  "  return 0;",
  "}",
}, "\n")
local ce = scan.find_entries("src/main.c", "C", c)
T.eq(#ce, 1, "C：結尾分號的宣告不算，只抓定義")
T.eq(ce[1].lnum, 3, "行號對")
T.eq(ce[1].label, "main", "標籤")
T.eq(ce[1].text, "int main(int argc, char **argv) {", "記下那一行")

T.eq(scan.find_entries("drv/x.c", "C", "static int __init x_init(void) {}\nmodule_init(x_init);")[1].label,
  "module_init（kernel 模組載入）", "kernel 模組的 module_init（本來就是一行巨集，有分號也算）")
T.eq(#scan.find_entries("a.c", "C", "void f(void) {}\n"), 0, "沒有入口就是空的")
T.eq(scan.find_entries("tool.py", "Python", "def run():\n  pass\n\nif __name__ == '__main__':\n  run()\n")[1].lnum, 4,
  "Python 的 __main__")
T.eq(scan.find_entries("pkg/__main__.py", "Python", "run()\n")[1].lnum, 1, "__main__.py 本身就是入口")
local go = scan.find_entries("cmd/srv/main.go", "Go", "package main\nfunc init() {}\nfunc main() {\n}\n")
T.eq(#go, 2, "Go 的 init 與 main 都算")
T.eq(scan.find_entries("src/main.rs", "Rust", "#[tokio::main]\nasync fn main() {\n}\n")[1].lnum, 2,
  "Rust 的 async fn main")

---------------------------------------------------------------- 假專案

local proj = T.tmp_project("codemap")
local function file(rel, lines) return T.write_file(vim.fs.joinpath(proj, rel), lines) end
local function nlines(n, prefix)
  local l = {}
  for i = 1, n do l[i] = (prefix or "/* line ") .. i .. " */" end
  return l
end

file("README.md", { "# demo", "讀這裡" })
file("Makefile", { "all:", "\tcc -o demo src/*.c" })
file("src/main.c", vim.list_extend({ "#include <stdio.h>", "int main(void) {", "  return 0;", "}" }, nlines(6)))
file("src/net/server.c", nlines(40))
file("src/net/server.h", nlines(10))
file("src/net/proto.c", nlines(20))
file("src/util.c", nlines(15))
file("tests/test_main.c", { "int main(void) {", "}" })
file("scripts/gen.py", { "if __name__ == \"__main__\":", "    pass" })
file("docs/guide.md", nlines(5, "line "))
file("third/deep/Makefile", { "all:" })              -- 太深，不算建置檔
local bin = vim.fs.joinpath(proj, "assets/logo.bin")
vim.fn.mkdir(vim.fs.dirname(bin), "p")
local fd = assert(io.open(bin, "wb"))
fd:write("\127ELF\0\0\0binary")
fd:close()

---------------------------------------------------------------- 不是 git：自己走目錄

local real_run = scan.run
scan.run = function() return nil end           -- 所有 git 指令都失敗

local m = cm.get(proj, true)
T.eq(m.is_git, false, "不是 git repo 就自己走目錄")
T.eq(m.total.files, 12, "隱藏目錄（.git）不進去，其他都算")
T.eq(m.skipped.binary, 1, "binary 只算檔數")
T.eq(m.git, nil, "沒有 git 資訊")
T.eq(#m.hot, 0, "沒有熱點")

T.eq(m.langs[1].name, "C", "行數最多的語言排第一")
T.eq(m.langs[1].files, 6, "C 的檔數（含 .h）")
local by = {}
for _, l in ipairs(m.langs) do by[l.name] = l end
T.ok(by.Python and by.Markdown and by.Makefile, "其他語言也有列")

T.eq(m.entries[1].file, "src/main.c", "入口：src/main.c 排在最前面")
T.eq(m.entries[1].lnum, 2, "入口的行號")
T.eq(m.entries[#m.entries].file, "tests/test_main.c", "tests 底下的 main 排最後")
T.eq(#m.entries, 3, "C、tests、Python 三個入口")

local builds = {}
for _, b in ipairs(m.build) do builds[b.file] = b.label end
T.eq(builds["Makefile"], "make", "根目錄的 Makefile 算建置檔")
T.eq(builds["third/deep/Makefile"], nil, "太深的不算（kernel 那種會淹掉）")
T.eq(#m.docs, 1, "說明文件只有根目錄的 README")

local src = m.tree.dirs[1]
T.eq(src.path, "src", "目錄依行數排，src 最大")
T.eq(src.files, 5, "src 底下（含子目錄）的檔數")
T.eq(src.lines, 10 + 40 + 10 + 20 + 15, "src 的行數加總")
T.eq(src.main_lang, "C", "主要語言")
T.eq(src.dirs[1].path, "src/net", "子目錄")
T.eq(src.dirs[1].file_list[1].path, "src/net/server.c", "目錄裡的檔依行數排")

local hint_text = {}
for _, h in ipairs(m.hints) do hint_text[#hint_text + 1] = h.text end
hint_text = table.concat(hint_text, "\n")
T.match(hint_text, "先讀 README%.md", "建議先讀 README")
T.match(hint_text, "compile_commands%.json", "C 專案沒有編譯資料庫就提醒")
T.match(hint_text, "從入口 main（src/main%.c:2）", "建議從入口開始")

file("compile_commands.json", { "[]" })
local m2 = cm.get(proj, true)
local h2 = {}
for _, h in ipairs(m2.hints) do h2[#h2 + 1] = h.text end
T.ok(not table.concat(h2, "\n"):find("沒有 compile_commands"), "有了就不再提醒")
vim.fn.delete(vim.fs.joinpath(proj, "compile_commands.json"))

cm.config.max_files = 4
local mt = cm.get(proj, true)
T.ok(mt.truncated, "超過 max_files 就標記截斷")
T.eq(mt.total.files, 4, "只掃前面這些")
cm.config.max_files = 20000

---------------------------------------------------------------- git：換掉 git 指令

local calls = {}
scan.run = function(cmd, cwd)
  calls[#calls + 1] = table.concat(cmd, " ")
  local sub = cmd[2]
  if sub == "ls-files" then
    return table.concat({ "README.md", "Makefile", "src/main.c", "src/net/server.c", "src/util.c", "gone.c" }, "\0") .. "\0"
  elseif sub == "rev-list" then
    return "42\n"
  elseif sub == "log" and cmd[3] == "-1" then
    return "2026-12-01\n"
  elseif sub == "log" and cmd[3] == "--max-parents=0" then
    return "2024-03-05\n2023-01-02\n"
  elseif sub == "log" then
    return table.concat({
      "src/net/server.c", "README.md", "",
      "src/net/server.c", "src/util.c", "",
      "src/net/server.c", "gone.c", "README.md", "",
      "src/main.c", "deleted_long_ago.c",
    }, "\n") .. "\n"
  end
  return nil
end

local g = cm.get(proj, true)
T.eq(g.is_git, true, "ls-files 成功就是 git repo")
T.eq(g.total.files, 5, "只算 git 追蹤的檔，已經不在磁碟上的（gone.c）跳過")
T.eq(g.git.commits, 42, "commit 數")
T.eq(g.git.first, "2023-01-02", "好幾個 root commit 取最早的")
T.eq(g.git.last, "2026-12-01", "最後一次 commit")
T.eq(g.hot[1], { file = "src/net/server.c", count = 3 }, "最常改的排第一")
T.eq(#g.hot, 3, "hot_limit 生效")
local hot_files = {}
for _, h in ipairs(g.hot) do hot_files[h.file] = true end
T.ok(not hot_files["README.md"], "文件不算熱點（README 每次都動，會把真正的熱點擠掉）")
T.ok(not hot_files["deleted_long_ago.c"] and not hot_files["gone.c"], "已經不存在的檔不算")
T.ok(vim.tbl_contains(calls, "git log --no-merges --format= --name-only -n 500"), "熱點看最近 hot_commits 個 commit")
T.match(table.concat(vim.tbl_map(function(h) return h.text end, g.hints), "\n"), "最常改的是 src/net/server%.c",
  "建議提到熱點")

---------------------------------------------------------------- 渲染（純資料）

cm.config.depth = 1
local lines, items, sections = ui.build_lines(g)
local text = table.concat(lines, "\n")
T.match(lines[1], "codemap", "標頭")
T.match(text, "5 檔 · ", "總檔數")
T.match(text, "git 42 個 commit（2023%-01%-02 ～ 2026%-12%-01）", "git 摘要")
for _, s in ipairs({ "下一步", "語言", "入口點", "建置與說明", "目錄", "最常改的程式碼" }) do
  T.match(text, s, "有「" .. s .. "」這一段")
end
T.eq(#sections, 6, "六個段落")
local widest = 0
for i = 1, sections[2] - 1 do widest = math.max(widest, vim.fn.strdisplaywidth(lines[i])) end
T.ok(widest <= cm.config.window.width, "標頭與「下一步」不超過視窗寬度（" .. widest .. "）")

local entry_row, dir_rows = nil, {}
for row, it in pairs(items) do
  if it.kind == "entry" then entry_row = row end
  if it.kind == "dir" then dir_rows[it.path] = row end
end
T.ok(entry_row and lines[entry_row]:find("src/main.c:2", 1, true), "入口那一行可以跳")
T.ok(dir_rows[""] and dir_rows["src"], "根目錄與第一層目錄都在")
T.eq(dir_rows["src/net"], nil, "depth = 1：第二層一開始收著")
T.match(lines[dir_rows["src"]], "\u{25b8} src/", "收著的目錄是 ▸")

ui.map = g
ui.expanded[g.root]["src"] = true
local lines2, items2 = ui.build_lines(g)
local net_row
for row, it in pairs(items2) do
  if it.kind == "dir" and it.path == "src/net" then net_row = row end
end
T.ok(net_row ~= nil, "展開 src 之後看得到 src/net")
T.match(table.concat(lines2, "\n"), "\u{2026} 還有 1 個檔", "超過 files_per_dir 的檔收成一行")
T.match(table.concat(lines2, "\n"), "util%.c", "目錄裡行數最多的檔先列")

---------------------------------------------------------------- 視窗

local main_win = vim.api.nvim_get_current_win()
local win = ui.open(g)
T.ok(vim.api.nvim_win_is_valid(win), "視窗開得起來")
T.eq(vim.bo[ui.buf].filetype, "codemap", "filetype（keyhint 的 g? 與 cheatsheet 側欄靠它）")
local km = {}
for _, k in ipairs(vim.api.nvim_buf_get_keymap(ui.buf, "n")) do km[k.lhs] = k.desc end
for _, k in ipairs({ "<CR>", "<Tab>", "a", "Q", "x", "R", "q", "]]", "[[" }) do
  T.ok(km[k] and km[k] ~= "", k .. " 有綁、有 desc")
end

-- <Tab> 收合 src
for row, it in pairs(ui.items) do
  if it.kind == "dir" and it.path == "src" then vim.api.nvim_win_set_cursor(win, { row, 0 }) break end
end
ui.toggle_dir("src")
T.eq(ui.expanded[g.root]["src"], nil, "toggle 收起來")
T.eq(ui.item_at_cursor().path, "src", "游標留在同一個目錄上")

-- ]] 跳段落
vim.api.nvim_win_set_cursor(win, { 1, 0 })
vim.api.nvim_set_current_win(win)
vim.cmd("normal ]]")
T.eq(vim.api.nvim_win_get_cursor(win)[1], ui.sections[1], "]] 跳到第一個段落")

-- <CR> 在入口上：在原本的視窗打開那個檔、游標停在那行
for row, it in pairs(ui.items) do
  if it.kind == "entry" then vim.api.nvim_win_set_cursor(win, { row, 0 }) break end
end
vim.api.nvim_set_current_win(win)
vim.cmd("execute \"normal \\<CR>\"")
T.eq(vim.api.nvim_get_current_win(), main_win, "跳回原本的視窗")
T.match(vim.api.nvim_buf_get_name(0):gsub("\\", "/"), "src/main%.c$", "打開入口的檔")
T.eq(vim.api.nvim_win_get_cursor(0)[1], 2, "游標停在入口那行")
ui.close()
T.ok(ui.win == nil, "關得掉")

---------------------------------------------------------------- quickfix / readtrail / 匯出

local n = cm.to_quickfix(g, false)
local qf = vim.fn.getqflist({ items = 0, title = 0 })
T.eq(n, #qf.items, "回傳筆數")
T.match(qf.title, "codemap", "quickfix 標題")
T.match(qf.items[1].text, "^%[入口%] main", "入口在最前面")
local kinds = {}
for _, it in ipairs(qf.items) do kinds[it.text:match("^%[(.-)%]")] = true end
T.ok(kinds["入口"] and kinds["常改"] and kinds["建置"], "入口、熱點、建置檔都有")

vim.cmd.cd(proj)
local rt = require("readtrail").setup({})
local before = #rt.list()
local idx = cm.to_readtrail(g, "src/main.c", 2, "codemap：main")
T.eq(idx, before + 1, "記進 readtrail")
local last = rt.list()[idx]
T.eq(last.file, "src/main.c", "記的是相對路徑")
T.eq(last.lnum, 2, "行號")
T.eq(last.tag, "entry", "tag 是 entry")
T.eq(last.text, "int main(void) {", "從磁碟撈到那一行")

local md = table.concat(require("codemap.export").build(g), "\n")
T.match(md, "^# 專案鳥瞰：", "markdown 標題")
T.match(md, "| C | 3 |", "語言表")
T.match(md, "%*%*main%*%* `src/main%.c:2`", "入口點")
T.match(md, "`src/`", "目錄表")
T.match(md, "3 次 `src/net/server%.c`", "熱點")
local out = require("codemap.export").write(nil, g)
T.eq(out, vim.fs.joinpath(g.root, ".codemap.md"), "預設寫到專案根目錄")
T.ok(vim.uv.fs_stat(out) ~= nil, "檔案寫出來了")

---------------------------------------------------------------- 快取與整合

local calls_before = #calls
T.ok(cm.get(proj) == g, "沒有 force 就用快取")
T.eq(#calls, calls_before, "用快取時不跑 git")
T.eq(cm.root(proj .. "/"), vim.fs.normalize(proj), "root() 拿掉結尾斜線")

scan.run = real_run

T.ok(vim.tbl_contains(require("ariadne").modules, "codemap"), "ariadne 會設定 codemap")
local registry = require("keyhint.registry")
registry.reset()
registry.add(vim.deepcopy(require("keyhint.defaults").spec))
T.ok(registry.get("<leader>mm") ~= nil, "keyhint 有 <leader>mm")
T.eq(registry.get("<leader>mm").cmd, "Codemap", "綁的是 :Codemap")
T.eq(require("keyhint.help").window_kinds.codemap, "codemap 專案鳥瞰", "g? 認得鳥瞰視窗")
T.eq(require("cheatsheet").config.side.context.codemap, { "nvim-reading", "myplugins" }, "側欄在鳥瞰視窗顯示讀碼鍵位")

T.finish()
