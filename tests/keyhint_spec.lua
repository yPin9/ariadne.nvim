-- keyhint.nvim 的 headless 測試
local T = require("helpers")
T.start("keyhint")

vim.g.mapleader = " "

local registry = require("keyhint.registry")
local popup = require("keyhint.popup")

---------------------------------------------------------------- token 拆解

T.eq(registry.split("<leader>ra"), { "<leader>", "r", "a" }, "拆出 <leader> token")
T.eq(registry.split("]q"), { "]", "q" }, "拆兩個單字元")
T.eq(registry.split("g?"), { "g", "?" }, "問號也是普通字元")
T.eq(registry.split("<leader>f<cr>"), { "<leader>", "f", "<cr>" }, "中間夾特殊鍵")

T.eq(registry.resolve("<leader>"), " ", "<leader> 換成實際的 mapleader")
T.eq(registry.resolve("r"), "r", "普通鍵原樣")
T.eq(registry.resolve("<cr>"), vim.api.nvim_replace_termcodes("<cr>", true, true, true), "<cr> 換成 termcode")
T.eq(registry.resolve_seq({ "<leader>", "r", "a" }), " ra", "整串解析")

---------------------------------------------------------------- 登錄與查詢

local fired = {}
registry.reset()
registry.add({
  { lhs = "<leader>t", group = true, desc = "測試群組" },
  { lhs = "<leader>ta", desc = "動作 A", fn = function() fired.a = (fired.a or 0) + 1 end },
  { lhs = "<leader>tb", desc = "動作 B", fn = function() fired.b = true end },
  { lhs = "<leader>z", desc = "沒裝的外掛", fn = function() end, cond = function() return false end },
  { lhs = "]q", desc = "quickfix 下一筆", keys = "]q" },
})

T.eq(#registry.entries, 5, "五條登錄")
T.eq(registry.get("<leader>ta").desc, "動作 A", "查得到")
T.eq(registry.get("<leader>z"), nil, "cond 不成立的查不到")
T.ok(registry.get("]q").doc_only, "只有 keys 的項目預設 doc_only")

local kids, map = registry.children({ "<leader>" })
T.eq(#kids, 1, "<leader> 底下只剩一個群組（z 被 cond 擋掉）")
T.eq(kids[1].key, "t", "子節點的 key")
T.eq(kids[1].desc, "測試群組", "子節點沿用 entry 的欄位")
T.ok(map[" "] == nil and map["t"] ~= nil, "map 用實際按鍵當 key")

local kids2 = registry.children({ "<leader>", "t" })
T.eq(#kids2, 2, "第二層兩個動作")
T.eq(registry.count_under({ "<leader>" }), 2, "count_under 只算動作不算群組")
T.eq(registry.prefixes(), { "<leader>", "]" }, "頂層前綴")

registry.add({ { lhs = "<leader>ta", desc = "改過的 A", fn = function() fired.a2 = true end } })
T.eq(#registry.entries, 5, "同 lhs 重複註冊是覆蓋不是新增")
T.eq(registry.get("<leader>ta").desc, "改過的 A", "後註冊的贏（使用者可以蓋掉內建）")

---------------------------------------------------------------- 排版

local lines = popup.grid(registry.children({ "<leader>", "t" }), 80)
T.eq(#lines, 1, "兩個項目在 80 欄寬排成一行")
T.match(lines[1], "a%s+改過的 A", "顯示鍵與說明")
T.match(lines[1], "b%s+動作 B", "第二個也在同一行")

local narrow = popup.grid(registry.children({ "<leader>", "t" }), 20)
T.eq(#narrow, 2, "寬度不夠時折成兩行")

local many = {}
for i = 1, 9 do many[i] = { key = tostring(i), desc = "項目 " .. i } end
local g = popup.grid(many, 40)
T.ok(#g >= 3, "九個項目在 40 欄排成 " .. #g .. " 行")

T.match(popup.title({ "<leader>", "t" }), "<ldr>t", "標題顯示目前序列")
T.match(popup.title({ "<leader>", "t" }), "測試群組", "標題顯示群組說明")
T.match(popup.title({ "<leader>", "t" }), "2 個動作", "標題顯示底下有幾個動作")

---------------------------------------------------------------- 決策

local ESC = vim.api.nvim_replace_termcodes("<Esc>", true, true, true)
local BS = vim.api.nvim_replace_termcodes("<BS>", true, true, true)

T.eq(popup.step({ "<leader>" }, "t").kind, "descend", "按到群組 -> 往下一層")
T.eq(popup.step({ "<leader>", "t" }, "a").kind, "execute", "按到動作 -> 執行")
T.eq(popup.step({ "<leader>" }, "\u{1}").kind, "fallthrough", "沒登錄的鍵 -> 交還給 vim")
T.eq(popup.step({ "<leader>" }, ESC).kind, "close", "Esc -> 關掉")
T.eq(popup.step({ "<leader>" }, BS).kind, "up", "BS -> 上一層")
T.eq(popup.step({ "<leader>" }, nil).kind, "close", "讀不到鍵 -> 關掉")

---------------------------------------------------------------- 互動迴圈（把 getchar 換掉）

local real_getchar, real_feed = popup.getchar, popup.feed
local function drive(keys)
  local i = 0
  popup.getchar = function()
    i = i + 1
    return keys[i]
  end
  local fed = {}
  popup.feed = function(s, mode) fed[#fed + 1] = { s, mode } end
  local act = popup.run({ "<leader>" }, {})
  return act, fed
end

fired = {}
local act = drive({ "t", "a" })
T.eq(act.kind, "execute", "走完兩層之後執行")
T.ok(fired.a2, "真的呼叫到那個動作的 fn")
T.ok(popup.win == nil, "執行完視窗關掉")

fired = {}
act = drive({ "t", BS, "t", "b" })
T.eq(act.kind, "execute", "BS 退回上一層之後還能重走")
T.ok(fired.b, "退回再選到另一個動作")

act = drive({ "t", ESC })
T.eq(act.kind, "close", "Esc 收工")
T.ok(popup.win == nil, "視窗關掉")

local fed
act, fed = drive({ "\u{1}" })
T.eq(act.kind, "fallthrough", "沒登錄的鍵交還給 vim")
T.eq(fed[1][1], " \u{1}", "原樣把整串鍵送回去（<leader> + 那個鍵）")
T.eq(fed[1][2], "n", "用 noremap 送，避免又打到自己的前綴鍵")

popup.getchar, popup.feed = real_getchar, real_feed

---------------------------------------------------------------- 執行別人用 <SID> 綁的鍵（ftplugin/python.vim 的 ]] 那種）

local sidfile = vim.fn.tempname() .. ".vim"
vim.fn.writefile({
  "function! s:Hit(n) abort",
  "  let g:keyhint_sid_hit = a:n",
  "endfunction",
  "function! s:Keys() abort",
  "  return \":let g:keyhint_sid_hit = 2\\<CR>\"",
  "endfunction",
  "nnoremap <silent> <buffer> ]x :<C-U>call <SID>Hit(1)<CR>",
  "nnoremap <silent> <buffer> <expr> ]y <SID>Keys()",
}, sidfile)
vim.cmd.source(sidfile)
local ok_x, err_x = pcall(function()
  popup.execute_keys("]x")
  vim.api.nvim_feedkeys("", "x", false)
end)
T.ok(ok_x, "執行用 <SID> 綁的鍵不報 E81" .. (ok_x and "" or ("：" .. tostring(err_x))))
T.eq(vim.g.keyhint_sid_hit, 1, "真的呼叫到那個腳本裡的函式")
local ok_y, err_y = pcall(function()
  popup.execute_keys("]y")
  vim.api.nvim_feedkeys("", "x", false)
end)
T.ok(ok_y, "<expr> + <SID> 的鍵也能執行" .. (ok_y and "" or ("：" .. tostring(err_y))))
T.eq(vim.g.keyhint_sid_hit, 2, "<expr> 算出來的鍵真的送出去了")

---------------------------------------------------------------- 視窗

local win = popup.show({ "<leader>", "t" }, {})
T.ok(vim.api.nvim_win_is_valid(win), "提示視窗開得起來")
T.eq(vim.api.nvim_win_get_config(win).relative, "editor", "是浮動視窗")
T.match(vim.api.nvim_buf_get_lines(popup.buf, 0, -1, false), "改過的 A", "視窗內容就是 grid")
popup.close()
T.ok(popup.win == nil, "關得掉")

---------------------------------------------------------------- setup / 綁鍵

local kh = require("keyhint")
vim.keymap.set("n", "<leader>xx", "<cmd>echo 1<cr>")     -- 使用者原本就有的鍵

kh.setup({
  builtin = false,
  prefixes = { "<leader>" },
  spec = {
    { lhs = "<leader>t", group = true, desc = "測試群組" },
    { lhs = "<leader>ta", desc = "動作 A", cmd = "noh" },
    { lhs = "<leader>xx", desc = "想蓋掉使用者的鍵", cmd = "noh" },
    { lhs = "<leader>d", desc = "只顯示不綁", keys = "dd" },
  },
})

T.ok(vim.fn.maparg("<leader>ta", "n") ~= "", "有 cmd 的項目被綁上去")
T.match(vim.fn.maparg("<leader>ta", "n", false, true).desc, "動作 A", "鍵位帶 desc（which-key 之外的工具也看得到）")
T.eq(vim.fn.maparg("<leader>d", "n"), "", "doc_only 的項目不綁鍵")
T.match(vim.fn.maparg("<leader>xx", "n"), "echo 1", "已經有人綁的鍵不會被蓋掉")
T.ok(vim.fn.maparg("<leader>", "n") ~= "", "前綴鍵綁上去了")
T.ok(vim.fn.maparg("g?", "n") ~= "", "g? 綁上去了")

---------------------------------------------------------------- g? 情境說明

local hbuf = vim.api.nvim_create_buf(false, true)
vim.bo[hbuf].filetype = "callchain"
vim.keymap.set("n", "<CR>", function() end, { buffer = hbuf, desc = "跳到呼叫點" })
vim.api.nvim_set_current_buf(hbuf)

local help = require("keyhint.help")
local ctx = help.context(hbuf)
T.eq(ctx.title, "callchain 呼叫鏈側欄", "認得這是什麼視窗")
T.match(ctx.sections[1].title, "這個視窗專屬", "第一段是視窗專屬鍵位")
T.eq(ctx.sections[1].items[1].desc, "跳到呼叫點", "撈得到 buffer-local 鍵位的 desc")

local hlines = help.lines(hbuf)
T.match(hlines, "這裡是：callchain", "說明開頭")
T.match(hlines, "<leader>…", "列出前綴")
T.match(hlines, "jumplist 往回", "含通用讀碼鍵位")
T.match(hlines, "選函式內 / 整個函式", "含 text object 提示")

local hw, hb = help.open(hbuf)
T.ok(vim.api.nvim_win_is_valid(hw), "說明視窗開得起來")
local hmaps = {}
for _, m in ipairs(vim.api.nvim_buf_get_keymap(hb, "n")) do hmaps[m.lhs] = true end
T.ok(hmaps["q"] and hmaps["<Esc>"], "說明視窗關得掉")
help.close()

---------------------------------------------------------------- 指令面板

local palette = require("keyhint.palette")

local parsed = palette.parse_sheet("gdb", {
  "# GDB 速查",
  "## 斷點",
  "- `break main` / `b main`           函式斷點",
  "- `b *0x401136`                     位址斷點（逆向常用）",
  "- 這一行沒有指令，不該被撈進來",
  "- `:InspectTree`                    看語法樹",
})
T.eq(#parsed, 3, "只撈出有指令的行")
T.eq(parsed[1].cmd, "break main", "指令是第一個反引號區段")
T.match(parsed[1].desc, "函式斷點", "說明是後面的文字")
T.eq(parsed[1].kind, "shell", "一般指令算 shell")
T.eq(parsed[3].kind, "excmd", "冒號開頭的算 nvim 命令")
T.eq(parsed[1].source, "gdb", "記得來源是哪一份速查表")

-- 塞一份假的 cheatsheet 模組，驗證外部指令有進面板
package.loaded.cheatsheet = {
  lines = function(name)
    if name == "gdb" then
      return { "- `x/16xb addr`   檢視 16 個位元組" }
    end
    return nil
  end,
}
local items = palette.items(true)
local kinds = {}
for _, it in ipairs(items) do kinds[it.kind] = (kinds[it.kind] or 0) + 1 end
T.ok(kinds.action and kinds.action > 0, "面板含登錄表的動作（" .. tostring(kinds.action) .. " 項）")
T.ok(kinds.shell and kinds.shell > 0, "面板含速查表的終端指令")

local hits = palette.filter(items, "位元組")
T.ok(#hits >= 1, "用中文說明搜得到")
T.eq(hits[1].cmd, "x/16xb addr", "搜到的是那條指令")
T.eq(#palette.filter(items, "位元組 完全不可能出現"), 0, "多關鍵字要全部命中")
T.ok(#palette.filter(items, "") == #items, "空字串回全部")

T.match(palette.render_line(hits[1], true), "^\u{276f}", "選中的那行有箭頭")
T.match(palette.render_line(hits[1], false), "^%s%s", "沒選中的沒有")

local real_pfeed = palette.feed
local fed_cmd
palette.feed = function(s) fed_cmd = s end
T.eq(palette.execute(hits[1]), "terminal", "終端指令走 :terminal")
T.eq(fed_cmd, ":terminal x/16xb addr", "指令放進命令列讓你改參數，不會偷跑")
T.eq(palette.execute({ kind = "excmd", cmd = ":noh", desc = "" }), "excmd", "nvim 命令直接執行")
palette.feed = real_pfeed

local pw, ppw = palette.open()
T.ok(vim.api.nvim_win_is_valid(pw) and vim.api.nvim_win_is_valid(ppw), "面板兩個視窗都開得起來")
T.eq(vim.bo[palette.pbuf].buftype, "prompt", "輸入列是 prompt buffer")
T.ok(#vim.api.nvim_buf_get_lines(palette.buf, 0, -1, false) > 0, "結果視窗有內容")
palette.close()
T.ok(palette.win == nil, "面板關得掉")

package.loaded.cheatsheet = nil

---------------------------------------------------------------- 內建的 git 項目（有裝才顯示）

local defaults = require("keyhint.defaults")
registry.reset()
registry.add(vim.deepcopy(defaults.spec))

local function shown(lhs) return registry.get(lhs) ~= nil end

T.ok(not shown("<leader>g"), "三個 git 外掛都沒裝：不顯示 git 群組")
T.ok(not shown("<leader>gs") and not shown("<leader>gB") and not shown("<leader>gh"), "也不顯示底下的動作")
T.ok(not shown("]h"), "沒裝 gitsigns 就沒有 ]h")

package.loaded.gitsigns = {}
T.ok(shown("<leader>g"), "裝了 gitsigns：git 群組出現")
T.ok(shown("<leader>gB") and shown("]h") and shown("[h"), "gitsigns 的動作出現")
T.ok(not shown("<leader>gs"), "fugitive 的動作仍然不顯示")
T.ok(not shown("<leader>gh"), "diffview 的動作仍然不顯示")
package.loaded.gitsigns = nil

-- lazy.nvim 管著、但這時還沒載入的 fugitive 也算有裝
package.loaded["lazy.core.config"] = { plugins = { ["vim-fugitive"] = {} } }
T.ok(shown("<leader>gs") and shown("<leader>gb") and shown("<leader>gl"), "lazy 設定表裡有 fugitive：它的動作出現")
package.loaded["lazy.core.config"] = nil
T.ok(not shown("<leader>gs"), "從 lazy 設定表拿掉就不顯示")

vim.api.nvim_create_user_command("Git", function() end, {})
T.ok(shown("<leader>gs"), "已經載入（有 :Git 命令）也算有裝")
vim.api.nvim_del_user_command("Git")

package.loaded.diffview = {}
T.ok(shown("<leader>gh") and shown("<leader>gH") and shown("<leader>gq"), "裝了 diffview：它的動作出現")
package.loaded.diffview = nil

T.finish()
