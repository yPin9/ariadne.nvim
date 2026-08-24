-- cheatsheet.nvim 的 headless 測試
local T = require("helpers")
T.start("cheatsheet")

local cs = require("cheatsheet").setup({})

---------------------------------------------------------------- 內建速查表

local sheets = cs.list()
T.ok(#sheets >= 7, "掃到 " .. #sheets .. " 份內建速查表")

local names = {}
for _, s in ipairs(sheets) do names[s.name] = s end
for _, want in ipairs({ "nvim-reading", "gdb", "binutils", "radare2", "tags", "x86-64", "myplugins" }) do
  T.ok(names[want] ~= nil, "有 " .. want)
end
T.ok(names["gdb"].title:find("GDB") ~= nil, "標題從第一個 # 抓（" .. names["gdb"].title .. "）")

for _, s in ipairs(sheets) do
  local lines = cs.lines(s.name)
  T.ok(lines ~= nil and #lines > 20, s.name .. " 有內容（" .. #(lines or {}) .. " 行）")
end

---------------------------------------------------------------- 過濾

local gdb = cs.lines("gdb")
local filtered = cs.filter(gdb, "watch")
T.ok(#filtered > 0 and #filtered < #gdb, "過濾 watch：" .. #filtered .. "/" .. #gdb .. " 行")
T.match(filtered, "^##%s", "過濾結果保留最近的標題當上下文")
local all_hit = true
for _, l in ipairs(filtered) do
  if not l:match("^#") and not l:lower():find("watch", 1, true) then all_hit = false end
end
T.ok(all_hit, "非標題行都真的含關鍵字")

T.eq(#cs.filter(gdb, nil), #gdb, "沒給 pattern 就原樣回傳")
T.eq(cs.filter(gdb, "zzz-不可能出現-zzz")[1], "（沒有命中「zzz-不可能出現-zzz」）", "沒命中時給提示")
T.ok(#cs.filter(cs.lines("x86-64"), "rdi") > 0, "x86-64 裡找得到 rdi")

---------------------------------------------------------------- 使用者自己的資料夾（同名覆蓋內建）

local tmp = vim.fs.joinpath(vim.uv.os_tmpdir(), "cheats-" .. tostring(vim.uv.os_getpid()))
vim.fn.mkdir(tmp, "p")
vim.fn.writefile({ "# 我的筆記", "", "- foo  自己的東西" }, vim.fs.joinpath(tmp, "mine.md"))
vim.fn.writefile({ "# 我改過的 gdb", "- 只有這一行" }, vim.fs.joinpath(tmp, "gdb.md"))

require("cheatsheet").setup({ dirs = { tmp } })
T.ok(cs.get("mine") ~= nil, "自己的資料夾有被掃到")
T.eq(cs.get("mine").title, "我的筆記", "自己的速查表標題")
T.eq(cs.get("gdb").title, "我改過的 gdb", "同名時使用者版本蓋過內建")
T.eq(#cs.lines("gdb"), 2, "內容也是使用者版本")

require("cheatsheet").setup({ dirs = {} })   -- 還原
cs.reload()
T.match(cs.get("gdb").title, "GDB", "還原成內建版本")

---------------------------------------------------------------- 視窗

local ui = require("cheatsheet.ui")
local win, buf = ui.open("gdb")
T.ok(vim.api.nvim_win_is_valid(win), "浮動視窗開得起來")
T.eq(vim.bo[buf].filetype, "markdown", "用 markdown filetype 上色")
T.eq(#vim.api.nvim_buf_get_lines(buf, 0, -1, false), #cs.lines("gdb"), "內容完整")
T.match(vim.api.nvim_win_get_config(win).title[1][1], "gdb", "視窗標題有名字")

ui.open("gdb", "breakpoint")
local flines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
T.ok(#flines < #cs.lines("gdb"), "帶 pattern 開會過濾")
T.match(vim.api.nvim_win_get_config(win).title[1][1], "過濾: breakpoint", "標題顯示過濾字串")

local before = ui.current.name
ui.cycle(1)
T.ok(ui.current.name ~= before, "<Tab> 換到下一份（" .. before .. " -> " .. ui.current.name .. "）")

local maps = {}
for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, "n")) do maps[m.lhs] = true end
T.ok(maps["f"] and maps["<Tab>"] and maps["e"] and maps["q"], "視窗鍵位掛上了")

ui.close()
T.ok(ui.win == nil and not vim.api.nvim_win_is_valid(win), "關得掉")
T.ok(cs.open("不存在的速查表") == nil, "開不存在的速查表回 nil，不會炸")

---------------------------------------------------------------- 命令

T.ok(vim.fn.exists(":Cheat") == 2, ":Cheat 命令存在")
T.ok(vim.fn.exists(":CheatList") == 2, ":CheatList 命令存在")
vim.cmd("Cheat binutils objdump")
T.eq(ui.current.name, "binutils", ":Cheat <name> <pattern> 有解析參數")
T.eq(ui.current.pattern, "objdump", "第二個參數當過濾字串")
ui.close()

vim.fn.delete(tmp, "rf")
T.finish()
