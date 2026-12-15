-- 七個外掛的實機 demo：真的載入、真的渲染，把畫面內容印出來。
--   ./demo.sh          全部
--   ./demo.sh keyhint  只看一段
local only = vim.env.DEMO_ONLY or ""

vim.o.columns = 100
vim.o.lines = 32
vim.g.mapleader = " "

local function out(s) io.write((s or "") .. "\n") end

--- 把一段畫面內容框起來印出（模擬浮動視窗的樣子）
local function frame(title, lines, footer)
  local w = vim.fn.strdisplaywidth(title or "")
  for _, l in ipairs(lines) do w = math.max(w, vim.fn.strdisplaywidth(l)) end
  if footer then w = math.max(w, vim.fn.strdisplaywidth(footer)) end
  w = math.min(w + 2, 96)
  local function pad(s)
    local n = w - vim.fn.strdisplaywidth(s)
    return s .. string.rep(" ", math.max(n, 0))
  end
  out("\u{256d}" .. string.rep("\u{2500}", w + 2) .. "\u{256e}")
  if title then
    out("\u{2502} " .. pad(title) .. " \u{2502}")
    out("\u{251c}" .. string.rep("\u{2500}", w + 2) .. "\u{2524}")
  end
  for _, l in ipairs(lines) do out("\u{2502} " .. pad(l) .. " \u{2502}") end
  if footer then
    out("\u{251c}" .. string.rep("\u{2500}", w + 2) .. "\u{2524}")
    out("\u{2502} " .. pad(footer) .. " \u{2502}")
  end
  out("\u{2570}" .. string.rep("\u{2500}", w + 2) .. "\u{256f}")
end

local function section(n, title)
  out("")
  out(string.rep("\u{2550}", 100))
  out(string.format("  %d. %s", n, title))
  out(string.rep("\u{2550}", 100))
  out("")
end

local function want(name)
  return only == "" or only == name
end

local function buflines(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

---------------------------------------------------------------- 準備一個假專案

local proj = vim.fs.joinpath(vim.uv.os_tmpdir(), "nvimplug-demo")
vim.fn.delete(proj, "rf")
vim.fn.mkdir(vim.fs.joinpath(proj, ".git"), "p")
vim.fn.mkdir(vim.fs.joinpath(proj, "src"), "p")
vim.fn.writefile({
  "#include <stdio.h>",
  "#include \"http.h\"",
  "",
  "/* 解析 HTTP 請求的第一行 */",
  "int parse_header(const char *buf, size_t len) {",
  "  if (len < 4) return -1;",
  "  return buf[0];",
  "}",
  "",
  "static void handle_request(conn *c) {",
  "  int rc = parse_header(c->buf, c->len);",
  "  if (rc < 0) { close_conn(c); return; }",
  "}",
}, vim.fs.joinpath(proj, "src/http.c"))
vim.fn.writefile({
  "int main(int argc, char **argv) {",
  "  server_loop();",
  "  return 0;",
  "}",
}, vim.fs.joinpath(proj, "src/main.c"))
vim.cmd.cd(proj)

---------------------------------------------------------------- 1. keyhint 前綴提示

if want("keyhint") then
  local kh = require("keyhint").setup({ timeoutlen = 300 })
  local popup = require("keyhint.popup")

  section(1, "keyhint：按 <leader> 停一下，提示自己跳出來")
  out("（畫面底部真的會出現這個浮動視窗；下面是它的實際內容）")
  out("")
  popup.show({ "<leader>" }, {})
  frame(popup.title({ "<leader>" }), buflines(popup.buf), "<Esc> 取消 · <BS> 退回上一層")
  popup.close()

  out("")
  out("再按 r（往下鑽一層）：")
  out("")
  popup.show({ "<leader>", "r" }, {})
  frame(popup.title({ "<leader>", "r" }), buflines(popup.buf), "<Esc> 取消 · <BS> 退回上一層")
  popup.close()

  out("")
  out("按錯鍵不會被吃掉——沒登錄的鍵連同前綴原樣還給 vim：")
  local fed = {}
  local real_feed, real_get = popup.feed, popup.getchar
  popup.feed = function(s, mode) fed[#fed + 1] = { s, mode } end
  local queue, i = { "Z" }, 0
  popup.getchar = function() i = i + 1 return queue[i] end
  local act = popup.run({ "<leader>" }, {})
  out(string.format("   按 <leader>Z  ->  %s，送回 vim 的內容 = %q（noremap=%s）",
    act.kind, fed[1] and fed[1][1] or "", fed[1] and fed[1][2] or ""))
  popup.feed, popup.getchar = real_feed, real_get

  out("")
  out("實際綁上去的鍵（keyhint 幫你綁的，節錄）：")
  for _, lhs in ipairs({ "<leader>ra", "<leader>ci", "<leader>bd", "<leader>hh", "]r" }) do
    local m = vim.fn.maparg(lhs, "n", false, true)
    out(string.format("   %-12s %s", lhs, (m and m.desc) or "（沒綁）"))
  end
end

---------------------------------------------------------------- 2. g? 情境說明

if want("keyhint") or want("help") then
  section(2, "keyhint：任何視窗按 g? — 這個視窗現在能按什麼")

  vim.cmd.edit(vim.fs.joinpath(proj, "src/http.c"))
  local help = require("keyhint.help")
  local lines = help.lines(0)
  frame("g? 在一般 C 檔裡", vim.list_slice(lines, 1, 14), "（後面還有 text object 與查東西那幾段）")
end

---------------------------------------------------------------- 3. 指令面板

if want("keyhint") or want("palette") then
  section(3, "keyhint：<leader>? 指令面板 — 用中文搜尋，Enter 直接執行")

  local palette = require("keyhint.palette")
  local items = palette.items(true)
  local kinds = {}
  for _, it in ipairs(items) do kinds[it.kind] = (kinds[it.kind] or 0) + 1 end
  out(string.format("面板共 %d 項：nvim 動作 %d · nvim 命令 %d · 終端指令 %d",
    #items, kinds.action or 0, kinds.excmd or 0, kinds.shell or 0))
  out("")

  for _, q in ipairs({ "位元組", "誰呼叫", "反組譯" }) do
    local hits = vim.list_slice(palette.filter(items, q), 1, 5)
    local rendered = {}
    for i, it in ipairs(hits) do rendered[i] = palette.render_line(it, i == 1) end
    frame(string.format("輸入「%s」", q), rendered,
      "<CR> 執行 · <C-y> 複製 · <C-n>/<C-p> 上下 · <Esc> 關")
    out("")
  end

  local real = palette.feed
  local fed
  palette.feed = function(s) fed = s end
  local hits = palette.filter(items, "反組譯 objdump")
  if hits[1] then
    out(string.format("在「%s」按 Enter：", hits[1].cmd))
    out("   " .. tostring(palette.execute(hits[1])) .. " -> 命令列出現 " .. tostring(fed))
    out("   （停在命令列讓你改參數，不會偷偷執行）")
  end
  palette.feed = real
end

---------------------------------------------------------------- 4. readtrail

if want("readtrail") then
  section(4, "readtrail：把讀碼軌跡記下來，最後匯出成筆記")

  local rt = require("readtrail").setup({})
  rt.reload()
  rt.clear()

  vim.cmd.edit(vim.fs.joinpath(proj, "src/http.c"))
  vim.api.nvim_win_set_cursor(0, { 5, 0 })
  rt.add({ note = "請求解析的入口", tag = "entry" })
  vim.api.nvim_win_set_cursor(0, { 11, 2 })
  rt.add({ note = "呼叫點：長度不足會回 -1", tag = "key" })
  vim.cmd.edit(vim.fs.joinpath(proj, "src/main.c"))
  vim.api.nvim_win_set_cursor(0, { 2, 2 })
  rt.add({ note = "還沒看 server_loop", tag = "todo" })

  frame("readtrail 清單（<leader>rl）", require("readtrail.ui").lines(),
    "<CR> 跳 · dd 刪 · r 改註記 · J/K 調順序 · x 匯出")

  out("")
  out("按 x 匯出（<leader>rx），產生的 markdown：")
  out("")
  local md = require("readtrail.export").build()
  for _, l in ipairs(vim.list_slice(md, 1, 26)) do out("  " .. l) end
  out("  …")
end

---------------------------------------------------------------- 5. callchain

if want("callchain") then
  section(5, "callchain：誰呼叫這個函式（遞迴展開成可以走的樹）")

  local lsp = require("callchain.lsp")
  local tree = require("callchain.tree")
  require("callchain").setup({})

  local function item(name, file, line)
    local pos = { line = line - 1, character = 0 }
    return { name = name, kind = 12, uri = vim.uri_from_fname(vim.fs.joinpath(proj, file)),
      range = { start = pos, ["end"] = pos }, selectionRange = { start = pos, ["end"] = pos } }
  end
  local function r(line) local p = { line = line - 1, character = 2 } return { start = p, ["end"] = p } end

  local GRAPH = {
    parse_header = { { from = item("handle_request", "src/http.c", 10), fromRanges = { r(11) } } },
    handle_request = { { from = item("server_loop", "src/main.c", 2), fromRanges = { r(2) } } },
    server_loop = { { from = item("main", "src/main.c", 1), fromRanges = { r(2) } },
                    { from = item("server_loop", "src/main.c", 2), fromRanges = { r(2) } } },
    main = {},
  }
  lsp.provider = function(_, method, params, cb)
    if method == lsp.methods.incoming then return cb(nil, GRAPH[params.item.name] or {}) end
    cb(nil, {})
  end

  local root = tree.node(item("parse_header", "src/http.c", 5), 1, "incoming", nil, nil)
  require("callchain").tree = root
  tree.expand(root, 4, { budget = { count = 0, max = 100 } })

  local body = require("callchain.ui").buffer_lines(root)
  frame("parse_header  \u{2190} 誰呼叫", body,
    "<CR> 跳到呼叫點 · <Tab> 展開/收合 · d 換方向 · P 這條鏈→qf")
  out("")
  out("右邊是「呼叫發生的那一行」，不是函式定義行；\u{21ba} 代表遞迴，停在那裡不再展開。")
  out("")
  local n = require("callchain").to_quickfix(root, false)
  out(string.format("按 Q 整棵灌進 quickfix（%d 筆），前三筆：", n))
  for _, q in ipairs(vim.list_slice(vim.fn.getqflist(), 1, 3)) do
    out(string.format("   %s:%d  %s", vim.fn.fnamemodify(vim.fn.bufname(q.bufnr), ":."), q.lnum, q.text))
  end
end

---------------------------------------------------------------- 6. hexpeek

if want("hexpeek") then
  section(6, "hexpeek：讀二進位檔（拿 nvim 自己的執行檔當素材）")

  local hp = require("hexpeek").setup({})
  local elf = vim.v.progpath
  local buf = hp.open(elf)

  frame("hexpeek " .. vim.fn.fnamemodify(elf, ":t"), vim.list_slice(buflines(buf), 1, 6),
    "K 解讀 · s 搜尋 · go 跳 offset · ]p 換頁 · gi 檔案資訊")

  out("")
  out("winbar（游標移到哪就變）：")
  out("  " .. require("hexpeek.ui").winbar())
  out("")

  hp.goto_offset(0x18)
  frame("按 K 解讀游標位元組（offset 0x18）", require("hexpeek.inspect").render(elf, 0x18))

  out("")
  frame("按 gi 檔案資訊", hp.info_lines(hp.state(buf)))

  out("")
  local hit = require("hexpeek.bytes").find(elf, require("hexpeek.bytes").parse_pattern("7f 45 4c 46"), 0)
  out(string.format("搜尋 signature：:HexFind 7f 45 4c 46  ->  命中 offset 0x%x", hit))
  local n = #require("hexpeek.bytes").find_all(elf, require("hexpeek.bytes").parse_pattern("e8 ?? ?? ?? ??"), 50)
  out(string.format("萬用搜尋：  :HexFind e8 ?? ?? ?? ??   ->  前 50 個命中裡有 %d 個 call", n))
end

---------------------------------------------------------------- 7. binlens

if want("binlens") then
  section(7, "binlens：不離開 nvim 讀 binary（拿系統的 libc 與 /bin/true）")

  local bl = require("binlens").setup({})
  local libc
  for _, p in ipairs({ "/lib/x86_64-linux-gnu/libc.so.6", "/usr/lib/x86_64-linux-gnu/libc.so.6" }) do
    if vim.fn.filereadable(p) == 1 then libc = p break end
  end

  if libc then
    local t = bl.attach(libc)
    out(string.format("掛上 %s：%d 個 section，%d 個符號（來源：%s）",
      vim.fn.fnamemodify(libc, ":t"), #t.sections, #t.symbols, t.source))
    out("  ^ libc 的 symtab 被 strip 掉了，自動退回 .dynsym；名字的 @@GLIBC_2.2.5 版本後綴也正規化掉了")
    out("")

    local sbuf = bl.symbols_view("malloc")
    frame("符號表（過濾 malloc）", vim.list_slice(buflines(sbuf), 1, 8),
      "<CR> 反組譯 · x 跳 hex · X xrefs · f 過濾")

    out("")
    local dbuf = bl.disasm_view("malloc")
    if dbuf then
      frame("按 <CR> 反組譯 malloc", vim.list_slice(buflines(dbuf), 1, 12),
        "<CR> 跟著 call 走 · <BS> 退回 · x 這行的位元組 · X 誰跳到這")
    end

    out("")
    local sym = require("binlens.symbols").by_name(t.symbols, "malloc")
    local off, sec = bl.file_offset(sym.addr)
    out(string.format("按 x：虛擬位址 0x%x  ->  檔案 offset 0x%x（在 %s）", sym.addr, off, sec.name))
    out("       接著 hexpeek 就會開在那幾個 byte 上")
  end

  local small = vim.fn.filereadable("/bin/true") == 1 and "/bin/true" or libc
  if small then
    bl.attach(small)
    out("")
    local all = require("binlens.disasm").parse(
      require("binlens.tools").run("objdump", { "-d", "-C", "-M", "intel", "-w", small }))
    local target
    for _, ins in ipairs(all) do
      if ins.text:match("^call") and ins.target and ins.target.addr then target = ins break end
    end
    if target then
      local refs = bl.xrefs(target.target.addr)
      local rows = {}
      for i, r2 in ipairs(vim.list_slice(refs, 1, 5)) do
        rows[i] = string.format("0x%-8x  在 %-24s %s", r2.addr, r2.from, r2.text)
      end
      frame(string.format("按 X：誰 call/jmp 到 0x%x（%s）", target.target.addr,
        vim.fn.fnamemodify(small, ":t")), rows)
    end
    local n = bl.strings_qf(6)
    out("")
    out(string.format(":BinStrings 6  ->  %d 條字串進 quickfix，前三條：", n))
    for _, q in ipairs(vim.list_slice(vim.fn.getqflist(), 1, 3)) do
      out("   " .. q.text)
    end
  end
end

---------------------------------------------------------------- 8. cheatsheet

if want("cheatsheet") then
  section(8, "cheatsheet：速查表（:Cheat gdb watch）")

  local cs = require("cheatsheet").setup({})
  local sheets = {}
  for _, s in ipairs(cs.list()) do sheets[#sheets + 1] = string.format("%-14s %s", s.name, s.title) end
  frame("內建速查表", sheets, "<Tab> 換一份 · f 過濾 · e 編輯 · q 關")

  out("")
  frame(":Cheat gdb watch", cs.filter(cs.lines("gdb"), "watch"))

  -- 常駐側欄：內容跟著游標所在的視窗換
  local side = require("cheatsheet.side")
  for _, ft in ipairs({ "c", "asm" }) do
    vim.cmd("enew")
    vim.bo.filetype = ft
    side.open()
    side.refresh(true)
    out("")
    frame(string.format(":CheatSide（游標在 ft=%s 的視窗）", ft),
      vim.list_slice(buflines(side.buf), 1, 16),
      "顯示 " .. table.concat(side.current, " + ") .. " · <Tab> 換一份 · a 回自動 · q 關")
    side.close()
  end
end

---------------------------------------------------------------- 9. codemap

if want("codemap") then
  section(9, "codemap：剛接手專案，先看全貌（:Codemap）")

  vim.fn.writefile({ "# http demo", "", "一個很小的 HTTP server。" }, vim.fs.joinpath(proj, "README.md"))
  vim.fn.writefile({ "all:", "\tcc -o server src/*.c" }, vim.fs.joinpath(proj, "Makefile"))
  local cm = require("codemap").setup({})
  local lines = require("codemap.ui").build_lines(cm.get(proj, true))
  frame(":Codemap（<leader>mm）", lines,
    "畫面寬度就是側欄的 64 欄")
end

out("")
out(string.rep("\u{2550}", 100))
out("  demo 結束。這些全部是真的跑出來的內容，不是畫的。")
out(string.rep("\u{2550}", 100))

vim.fn.delete(proj, "rf")
