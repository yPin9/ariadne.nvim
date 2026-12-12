-- callchain.nvim 的 headless 測試
-- 不需要真的 LSP server：把 callchain.lsp.provider 換成一張假的 call graph。
local T = require("helpers")
T.start("callchain")

local proj = T.tmp_project("callchain")
T.write_file(vim.fs.joinpath(proj, "src/parse.c"), (function()
  local l = {}
  for i = 1, 20 do l[i] = "/* parse.c line " .. i .. " */" end
  l[10] = "int parse_header(const char *buf) {"
  return l
end)())
T.write_file(vim.fs.joinpath(proj, "src/main.c"), (function()
  local l = {}
  for i = 1, 30 do l[i] = "/* main.c line " .. i .. " */" end
  l[20] = "int main(void) {"
  l[23] = "  parse_header(buf);"
  return l
end)())
T.write_file(vim.fs.joinpath(proj, "src/net.c"), (function()
  local l = {}
  for i = 1, 70 do l[i] = "/* net.c line " .. i .. " */" end
  l[40] = "static void handle_request(conn *c) {"
  l[44] = "  parse_header(c->buf);"
  l[60] = "void server_loop(void) {"
  l[65] = "  handle_request(c);"
  l[66] = "  server_loop();"
  return l
end)())

vim.cmd.cd(proj)

local lsp = require("callchain.lsp")
local tree = require("callchain.tree")
local cc = require("callchain").setup({ depth = 3 })

---------------------------------------------------------------- 假的 call graph

local function item(name, file, line)
  local uri = vim.uri_from_fname(vim.fs.joinpath(proj, file))
  local pos = { line = line - 1, character = 0 }
  return {
    name = name, kind = 12, uri = uri,
    range = { start = pos, ["end"] = pos },
    selectionRange = { start = pos, ["end"] = pos },
  }
end

local function range_at(line)
  local pos = { line = line - 1, character = 2 }
  return { start = pos, ["end"] = pos }
end

-- 誰呼叫誰（incoming）：parse_header <- main / handle_request <- server_loop <- server_loop(遞迴)
local INCOMING = {
  parse_header = {
    { from = item("main", "src/main.c", 20), fromRanges = { range_at(23) } },
    { from = item("handle_request", "src/net.c", 40), fromRanges = { range_at(44) } },
  },
  handle_request = {
    { from = item("server_loop", "src/net.c", 60), fromRanges = { range_at(65) } },
  },
  server_loop = {
    { from = item("server_loop", "src/net.c", 60), fromRanges = { range_at(66) } },
  },
  main = {},
}

-- 反方向（outgoing）：server_loop -> handle_request -> parse_header
local OUTGOING = {
  server_loop = {
    { to = item("handle_request", "src/net.c", 40), fromRanges = { range_at(65) } },
  },
  handle_request = {
    { to = item("parse_header", "src/parse.c", 10), fromRanges = { range_at(44) } },
  },
  parse_header = {},
}

local calls_made = 0
lsp.provider = function(_, method, params, cb)
  calls_made = calls_made + 1
  if method == lsp.methods.references then return cb("這個 server 不支援 references") end
  local name = params.item.name
  if method == lsp.methods.incoming then
    cb(nil, INCOMING[name] or {})
  elseif method == lsp.methods.outgoing then
    cb(nil, OUTGOING[name] or {})
  else
    cb("unexpected method " .. method)
  end
end

---------------------------------------------------------------- 展開

local root = tree.node(item("parse_header", "src/parse.c", 10), 1, "incoming", nil, nil)
T.eq(root.name, "parse_header", "root 名稱")
T.eq(root.def.lnum, 10, "root 定義行來自 selectionRange")
T.eq(root.def.file, vim.fs.joinpath(proj, "src/parse.c"), "uri 有轉回檔案路徑")

local done = false
tree.expand(root, 3, { budget = { count = 0, max = 100 } }, function() done = true end)
T.ok(done, "展開完成（同步 provider 下 callback 有被叫到）")

T.eq(#root.children, 2, "parse_header 有兩個 caller")
T.eq(root.children[1].name, "main", "第一個 caller 是 main")
T.eq(root.children[2].name, "handle_request", "第二個 caller 是 handle_request")
T.eq(root.children[1].depth, 1, "深度 1")

-- 呼叫點：incoming 時呼叫點在 caller 自己的檔案裡
T.eq(tree.target(root.children[1]).lnum, 23, "main 的呼叫點是 main.c:23（不是 main 的定義行 20）")
T.eq(tree.target(root.children[1]).file, vim.fs.joinpath(proj, "src/main.c"), "呼叫點檔案是 caller 的檔案")
T.eq(root.children[1].def.lnum, 20, "定義行仍然保留")

local hr = root.children[2]
T.eq(#hr.children, 1, "handle_request 有一個 caller")
local sl = hr.children[1]
T.eq(sl.name, "server_loop", "再上一層是 server_loop")
T.eq(#sl.children, 1, "server_loop 的 caller 展開了")
T.ok(sl.children[1].recursive, "server_loop 呼叫自己 -> 標記為遞迴")
T.eq(sl.children[1].children, nil, "遞迴節點不再往下展開（不會無限迴圈）")

---------------------------------------------------------------- 節點上限

local capped = tree.node(item("parse_header", "src/parse.c", 10), 1, "incoming", nil, nil)
tree.expand(capped, 3, { budget = { count = 0, max = 1 } })
T.eq(#capped.children, 1, "budget = 1 時只收一個 child")
T.ok(capped.truncated, "有標記 truncated")

---------------------------------------------------------------- 反方向

local out = tree.node(item("server_loop", "src/net.c", 60), 1, "outgoing", nil, nil)
tree.expand(out, 2, { budget = { count = 0, max = 100 } })
T.eq(out.children[1].name, "handle_request", "outgoing 第一層是被呼叫者")
T.eq(tree.target(out.children[1]).file, vim.fs.joinpath(proj, "src/net.c"),
  "outgoing 的呼叫點在呼叫方（server_loop）的檔案裡")
T.eq(tree.target(out.children[1]).lnum, 65, "呼叫點行號")
T.eq(out.children[1].children[1].name, "parse_header", "第二層")

---------------------------------------------------------------- 渲染

require("callchain").tree = root
local ui = require("callchain.ui")
local lines, nodes = ui.buffer_lines(root)
T.eq(#lines, 5, "展開後畫面 5 行：parse_header / main / handle_request / server_loop / server_loop(遞迴)")
T.match(lines[1], "^\u{25be} parse_header", "root 有展開圖示")
T.match(lines[2], "^  \u{b7} main", "第二層縮排兩格；main 沒有 caller 所以是葉節點圖示")
T.match(lines[2], "src/main%.c:23", "行尾顯示呼叫點位置")
T.match(lines[5], "\u{21ba} server_loop", "遞迴節點用 ↺ 標")
T.eq(nodes[3].name, "handle_request", "flatten 順序 = 畫面順序")

---------------------------------------------------------------- quickfix

local n = require("callchain").to_quickfix(root, false)
T.eq(n, 5, "整棵樹灌 quickfix 五筆")
local qf = vim.fn.getqflist()
T.match(qf[2].text, "^  main", "quickfix text 用縮排表示層級")
T.eq(qf[2].lnum, 23, "quickfix 指到呼叫點")

local n2 = require("callchain").path_to_quickfix(sl.children[1], false)
T.eq(n2, 4, "單一條鏈 parse_header <- handle_request <- server_loop <- server_loop 共 4 個節點")
T.eq(vim.fn.getqflist()[1].text, "parse_header", "鏈從 root 開始")

---------------------------------------------------------------- 匯出

local md = require("callchain.export").build(root)
T.match(md, "^# call chain：parse_header", "markdown 標題")
T.match(md, "誰呼叫它（incoming）", "標了方向")
T.match(md, "\n%- `parse_header`", "root 是第一層 bullet")
T.match(md, "\n  %- `main` — src/main%.c:23", "子節點縮排 bullet + 呼叫點")
T.match(md, "_%(遞迴，停在這%)_", "遞迴節點有標註")

local path = require("callchain.export").write(vim.fs.joinpath(proj, "chain.md"), root)
T.ok(path ~= nil and vim.fn.filereadable(path) == 1, "匯出檔案寫得出來")

---------------------------------------------------------------- 視窗

local win = ui.open(root)
T.ok(vim.api.nvim_win_is_valid(win), "側欄開起來")
T.eq(vim.api.nvim_buf_get_lines(ui.buf, 0, 1, false)[1]:match("parse_header") ~= nil, true, "標頭有函式名")
T.eq(#vim.api.nvim_buf_get_lines(ui.buf, 0, -1, false), 7, "2 行標頭 + 5 行樹")

vim.api.nvim_win_set_cursor(win, { 5, 0 })   -- 2 行標頭 + 第 3 個節點 = handle_request
local at = ui.node_at_cursor()
T.eq(at.name, "handle_request", "游標對得到節點")

ui.goto_node(at, true)
T.eq(vim.api.nvim_get_current_win(), win, "keep_focus 時焦點留在樹上")
local code_buf = vim.api.nvim_win_get_buf(ui.origin_win)
T.eq(vim.fn.fnamemodify(vim.api.nvim_buf_get_name(code_buf), ":t"), "net.c", "程式碼視窗開到 net.c")
T.eq(vim.api.nvim_win_get_cursor(ui.origin_win)[1], 44, "游標落在呼叫點那一行")

local maps = {}
for _, m in ipairs(vim.api.nvim_buf_get_keymap(ui.buf, "n")) do maps[m.lhs] = true end
T.ok(maps["<CR>"] and maps["<Tab>"] and maps["Q"] and maps["P"] and maps["d"], "樹視窗鍵位掛上了")

ui.close()
T.ok(not vim.api.nvim_win_is_valid(win), "關得掉")

---------------------------------------------------------------- 逐節點展開（<Tab> 的行為）

local lazy = tree.node(item("parse_header", "src/parse.c", 10), 1, "incoming", nil, nil)
require("callchain").tree = lazy
T.eq(lazy.children, nil, "還沒展開時 children 是 nil")
require("callchain").expand_node(lazy)
vim.wait(50, function() return lazy.children ~= nil end)
T.eq(#lazy.children, 2, "expand_node 拉了一層")
require("callchain").expand_node(lazy)
T.ok(not lazy.expanded, "再按一次收合")

---------------------------------------------------------------- 非呼叫的引用（函式指標）

T.write_file(vim.fs.joinpath(proj, "src/ops.c"), {
  "static struct file_operations ops = {",
  "\t.read   =  my_read,",
  "};",
  "void direct(void) { my_read(); }",
})
T.write_file(vim.fs.joinpath(proj, "src/use.py"), { "from ops import my_read", "register(my_read)" })

local function loc(file, line, col)
  return { uri = vim.uri_from_fname(vim.fs.joinpath(proj, file)),
    range = { start = { line = line - 1, character = col }, ["end"] = { line = line - 1, character = col + 7 } } }
end
local REFS = {
  my_read = { loc("src/ops.c", 2, 12), loc("src/ops.c", 4, 20), loc("src/use.py", 1, 16), loc("src/use.py", 2, 9) },
  direct = { loc("src/ops.c", 2, 12) },
}
local CALLERS = {
  my_read = { { from = item("direct", "src/ops.c", 4),
    fromRanges = { { start = { line = 3, character = 20 }, ["end"] = { line = 3, character = 27 } } } } },
  has_caller = { { from = item("direct", "src/ops.c", 4), fromRanges = { range_at(4) } } },
}
local asked = {}
lsp.provider = function(_, method, params, cb)
  if method == lsp.methods.incoming then return cb(nil, CALLERS[params.item.name] or {}) end
  if method == lsp.methods.references then
    local name = params.position.line == 0 and "my_read" or "direct"
    asked[#asked + 1] = name
    return cb(nil, REFS[name])
  end
  cb(nil, {})
end

local opts = function(max) return { budget = { count = 0, max = max or 100 }, refs = true } end
local reg = tree.node(item("my_read", "src/parse.c", 1), 1, "incoming", nil, nil)
local reg_done = 0
tree.expand(reg, 1, opts(), function() reg_done = reg_done + 1 end)
T.eq(reg_done, 1, "callers 與引用都拉完才呼叫 done，而且只叫一次")
local names = vim.tbl_map(function(c) return c.name end, reg.children)
T.eq(names, { "direct", ".read = my_read,", "register(my_read)" },
  "先列 caller，再列引用；直接呼叫與 import 不重複算")
T.ok(not reg.children[1].ref and reg.children[2].ref, "引用有標 ref")
T.eq(tree.target(reg.children[2]).lnum, 2, "引用節點跳到註冊的那一行")
T.match(ui.buffer_lines(reg)[3], "^  \u{25c7} %.read = my_read,%s+src/ops%.c:2", "畫面用 ◇ 標引用")
T.match(require("callchain.export").build(reg), "`%.read = my_read,` — src/ops%.c:2 _%(不是呼叫，是引用%)_",
  "匯出時有註明是引用")

asked = {}
tree.expand(tree.node(item("my_read", "src/parse.c", 1), 1, "incoming", nil, nil), 2, opts())
table.sort(asked)
T.eq(asked, { "direct", "my_read" }, "鏈的盡頭（direct 沒人呼叫）也會查引用")

asked = {}
tree.expand(tree.node(item("my_read", "src/parse.c", 1), 1, "outgoing", nil, nil), 1, opts())
tree.expand(tree.node(item("my_read", "src/parse.c", 1), 1, "incoming", nil, nil), 1, { budget = { count = 0, max = 9 } })
T.eq(asked, {}, "往下追、或關掉 references 時不查")

local small = tree.node(item("my_read", "src/parse.c", 1), 1, "incoming", nil, nil)
tree.expand(small, 1, opts(2))
T.eq({ #small.children, small.truncated }, { 2, true }, "引用也算在節點上限裡")

-- clangd 把取位址也回報成 caller：要標成引用，但仍是可以往上追的節點
T.write_file(vim.fs.joinpath(proj, "src/reg.c"), {
  "static struct ops fops = { .read = my_read };",
  "void init(void) { set_cb(my_read); }",
  "void direct(void) { my_read(1); }",
})
local function edge(name, line, col)
  local p = { line = line - 1, character = col }
  return { from = item(name, "src/reg.c", line), fromRanges = { { start = p, ["end"] = p } } }
end
CALLERS.my_read, REFS.direct = { edge("fops", 1, 35), edge("init", 2, 25), edge("direct", 3, 20) }, {}
REFS.my_read = {}
local taken = tree.node(item("my_read", "src/parse.c", 1), 1, "incoming", nil, nil)
tree.expand(taken, 2, opts())
T.eq(vim.tbl_map(tree.is_ref, taken.children), { true, true, false }, "分得出註冊與真的呼叫")
T.match(ui.buffer_lines(taken)[3], "\u{25c7} init: void init%(void%) { set_cb%(my_read%)", "顯示註冊的那一行")
T.ok(taken.children[2].item ~= nil and taken.children[2].expanded, "註冊它的函式仍然可以往上追")
CALLERS.my_read = { edge("direct", 3, 20) }
REFS.my_read = { loc("src/reg.c", 3, 20), loc("src/ops.c", 2, 12), loc("src/use.py", 2, 9) }

-- r：有人呼叫的中間節點不會自動查，要手動
local manual = tree.node(item("my_read", "src/parse.c", 1), 1, "incoming", nil, nil)
local cb_count = 0
for _ = 1, 2 do
  cc.show_refs(manual, function() cb_count = cb_count + 1 end)
  vim.wait(50, function() return false end)
end
T.eq({ #manual.children, cb_count }, { 3, 2 }, "r 補上引用，再按一次不會重複")
cc.expand_node(manual.children[2])
T.eq(#manual.children[2].children, 0, "引用節點按 <Tab> 沒事")

T.ok(calls_made > 0, "確實有打過 provider（" .. calls_made .. " 次）")

vim.fn.delete(proj, "rf")
T.finish()
