-- cheatsheet.nvim 的 headless 測試
local T = require("helpers")
T.start("cheatsheet")

local cs = require("cheatsheet").setup({})

---------------------------------------------------------------- 內建速查表

local sheets = cs.list()
T.ok(#sheets >= 6, "掃到 " .. #sheets .. " 份內建速查表")

local names = {}
for _, s in ipairs(sheets) do names[s.name] = s end
for _, want in ipairs({ "nvim-reading", "gdb", "binutils", "radare2", "tags", "myplugins" }) do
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
T.ok(#cs.filter(cs.lines("binutils"), "objdump") > 0, "binutils 裡找得到 objdump")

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

---------------------------------------------------------------- 常駐側欄

vim.o.columns = 200
local side = require("cheatsheet.side")

--- 開一個 buffer 設好 filetype（絕不在側欄那個視窗裡開）
local function goto_ft(ft)
  if side.is_open() and vim.api.nvim_get_current_win() == side.win then vim.cmd("wincmd p") end
  vim.cmd("enew")
  vim.bo.filetype = ft
  return vim.api.nvim_get_current_win()
end

T.eq(cs.config.side.width, 60, "側欄預設寬 60")

-- headless 實際只有 80 欄，而 'winwidth'（預設 20）保證目前視窗至少 20 欄，
-- 60 欄的側欄會被擠掉 1 欄。用 30 測「設定值有被遵守」才是這裡要驗的事。
require("cheatsheet").setup({ side = { width = 30 } })

goto_ft("c")
side.open()
T.ok(side.is_open(), "側欄開得起來")
T.eq(vim.api.nvim_win_get_width(side.win), 30, "寬度照設定（side.width = 30）")
T.ok(vim.wo[side.win].winfixwidth, "winfixwidth：開別的分割不會被擠掉")
T.eq(vim.bo[side.buf].buftype, "nofile", "是 scratch buffer")
T.eq(vim.bo[side.buf].filetype, "markdown", "用 markdown filetype 上色")
T.eq(side.current, { "nvim-reading", "myplugins" }, "一般原始碼：原生鍵位 + 這套外掛")

local body = table.concat(vim.api.nvim_buf_get_lines(side.buf, 0, -1, false), "\n")
T.match(body, "`gd`", "側欄裡真的有 gd 這種原生指令")
T.match(body, "readtrail", "同時疊了 myplugins 那份")
T.match(body, "─────", "兩份之間有分隔線")

---------------------------------------------------------------- 情境自動換

for ft, want in pairs({
  hexpeek = { "binutils", "myplugins" },
  binlens = { "binutils", "myplugins" },
  asm = { "binutils", "myplugins" },
  callchain = { "nvim-reading", "myplugins" },
  qf = { "nvim-reading", "myplugins" },
}) do
  goto_ft(ft)
  side.refresh(false)
  T.eq(side.current, want, "ft=" .. ft .. " -> " .. table.concat(want, " + "))
end

goto_ft("c")
side.refresh(false)
T.eq(side.current, { "nvim-reading", "myplugins" }, "回到原始碼就換回來")

-- 焦點在側欄裡時（例如在側欄按 a）要看「上一個視窗」，不能拿側欄自己的 markdown 當情境
goto_ft("hexpeek")
vim.api.nvim_set_current_win(side.win)
side.refresh(true)
T.eq(side.current, { "binutils", "myplugins" }, "焦點在側欄裡時看上一個視窗的情境")
vim.cmd("wincmd p")

---------------------------------------------------------------- terminal 規則

T.eq(side.sheets_for and true, true, "sheets_for 是公開 API")

---------------------------------------------------------------- 釘住 / 輪替 / 過濾

side.open("gdb")
T.eq(side.current, { "gdb" }, ":CheatSide gdb 釘住那一份")
T.ok(side.pinned ~= nil, "釘住旗標有設")
goto_ft("hexpeek")
side.refresh(false)
T.eq(side.current, { "gdb" }, "釘住之後情境換了也不動")

side.pinned = nil
side.refresh(true)
T.eq(side.current, { "binutils", "myplugins" }, "取消釘住就回到自動")

local was = side.current[1]
side.cycle(1)
T.ok(side.current[1] ~= was, "<Tab> 換到下一份（" .. was .. " -> " .. side.current[1] .. "）")
T.ok(side.pinned ~= nil, "手動換過就釘住")

side.pinned, side.pattern = nil, nil
goto_ft("c")
side.refresh(true)
local full = #vim.api.nvim_buf_get_lines(side.buf, 0, -1, false)
side.pattern = "gd"
side.refresh(true)
local filtered = #vim.api.nvim_buf_get_lines(side.buf, 0, -1, false)
T.ok(filtered > 0 and filtered < full, "過濾生效（" .. filtered .. "/" .. full .. " 行）")
T.match(vim.wo[side.win].winbar, "/gd", "winbar 顯示過濾字串")
side.pattern = nil

---------------------------------------------------------------- 鍵位與關閉

local smaps = {}
for _, m in ipairs(vim.api.nvim_buf_get_keymap(side.buf, "n")) do smaps[m.lhs] = true end
for _, k in ipairs({ "q", "a", "<Tab>", "<S-Tab>", "f", "F", "e" }) do
  T.ok(smaps[k], "側欄鍵位 " .. k)
end

local w = side.win
side.close()
T.ok(not side.is_open() and not vim.api.nvim_win_is_valid(w), "側欄關得掉")
T.eq(side.win, nil, "關掉後狀態清乾淨")
T.ok(side.augroup == nil, "autocmd group 也收掉了")

side.open()
T.ok(side.is_open(), "再開一次沒問題")
side.toggle()
T.ok(not side.is_open(), "toggle 不帶參數會關")
side.toggle("gdb")
T.ok(side.is_open() and side.current[1] == "gdb", "toggle 帶名字會開並釘住")
side.close()

T.ok(require("cheatsheet").side ~= nil, "cheatsheet.side() 入口在")

---------------------------------------------------------------- 命令

T.ok(vim.fn.exists(":Cheat") == 2, ":Cheat 命令存在")
T.ok(vim.fn.exists(":CheatList") == 2, ":CheatList 命令存在")
T.ok(vim.fn.exists(":CheatSide") == 2, ":CheatSide 命令存在")
T.ok(vim.fn.exists(":CheatSideClose") == 2, ":CheatSideClose 命令存在")
vim.cmd("Cheat binutils objdump")
T.eq(ui.current.name, "binutils", ":Cheat <name> <pattern> 有解析參數")
T.eq(ui.current.pattern, "objdump", "第二個參數當過濾字串")
ui.close()

vim.fn.delete(tmp, "rf")
T.finish()
