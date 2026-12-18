-- ariadne.navigation（LSP 掛上就綁 gd / grr / K / <leader>vd …）的 headless 測試
-- 不需要真的 server：用 vim.lsp.start 的 cmd = function 起一個行程內的假 server，
-- 能力（capabilities）與回應都由測試決定。真的 clangd / pyright 在 tests/e2e/lsp_check.lua。
local T = require("helpers")
T.start("navigation")

local api = vim.api
vim.g.mapleader = " "
vim.o.hidden = true

local nav = require("ariadne.navigation")
local DESC = {}
for _, a in ipairs(nav.actions) do DESC[a.name] = a.desc end

local dir = T.tmp_project("nav")
local main_py = T.write_file(dir .. "/main.py", {
  "from utils import process",
  "",
  "def main():",
  "    process()",
})
local utils_py = T.write_file(dir .. "/utils.py", { "def process():", '    print("Hello")' })
local other_py = T.write_file(dir .. "/other.py", { "", "", "def process():", "    pass" })

local function loc(path, line, col)
  return {
    uri = vim.uri_from_fname(path),
    range = { start = { line = line, character = col }, ["end"] = { line = line, character = col + 7 } },
  }
end

local ALL = {
  definitionProvider = true, declarationProvider = true, referencesProvider = true,
  implementationProvider = true, typeDefinitionProvider = true, hoverProvider = true,
}

--- 行程內的假 server：initialize 回 caps，其他 method 交給 handlers
local function server(caps, handlers)
  handlers = handlers or {}
  return function(dispatchers)
    local closing, id = false, 0
    return {
      request = function(method, params, callback)
        id = id + 1
        vim.schedule(function()
          if method == "initialize" then
            callback(nil, { capabilities = caps })
          elseif handlers[method] then
            callback(nil, handlers[method](params))
          else
            callback(nil, nil)   -- JSON null（rpc 解碼後是 nil）
          end
        end)
        return true, id
      end,
      notify = function(method)
        if method == "exit" and not closing then
          closing = true
          vim.schedule(function() dispatchers.on_exit(0, 15) end)
        end
        return true
      end,
      is_closing = function() return closing end,
      terminate = function() closing = true end,
    }
  end
end

local n_clients = 0
local function start(buf, caps, handlers)
  n_clients = n_clients + 1
  local id = vim.lsp.start({
    name = "fake" .. n_clients, cmd = server(caps, handlers), root_dir = dir,
  }, { bufnr = buf })
  vim.wait(3000, function()
    local c = vim.lsp.get_client_by_id(id)
    return c ~= nil and c.initialized and #vim.lsp.get_clients({ bufnr = buf, id = id }) > 0
  end, 10)
  vim.wait(50)
  return id
end

local function detach(buf, id)
  vim.lsp.buf_detach_client(buf, id)
  vim.wait(50)
end

local function stop_all()
  for _, c in ipairs(vim.lsp.get_clients()) do c:stop(true) end
  vim.wait(1000, function() return #vim.lsp.get_clients() == 0 end, 10)
end

local function map(buf, lhs)
  local m = api.nvim_buf_call(buf, function() return vim.fn.maparg(lhs, "n", false, true) end)
  return (type(m) == "table" and m.lhs) and m or nil
end

--- buf 上的 lhs 是不是我們綁的 name
local function ours(buf, lhs, name)
  local m = map(buf, lhs)
  return m ~= nil and m.buffer == 1 and m.desc == DESC[name]
end

local function open(path)
  vim.cmd("silent! only")
  vim.cmd.edit(vim.fn.fnameescape(path))
  return api.nvim_get_current_buf()
end

local function same(a, b) return vim.fs.normalize(a):lower() == vim.fs.normalize(b):lower() end

---------------------------------------------------------------- LspAttach 後自動綁

nav.setup({})
local buf = open(main_py)
T.ok(map(buf, "gd") == nil or map(buf, "gd").buffer ~= 1, "還沒有 LSP：gd 是內建的，沒綁")

vim.bo[buf].keywordprg = "python3 -m pydoc"   -- ftplugin/python.vim 會這樣設；--clean 下自己設
local full = start(buf, ALL, {
  ["textDocument/definition"] = function() return loc(utils_py, 0, 4) end,
})
T.ok(ours(buf, "gd", "definition"), "LSP 掛上後 gd 是 buffer-local 的跳到定義")
T.ok(ours(buf, "gD", "declaration"), "gD 跳到宣告")
T.ok(ours(buf, "gy", "type_definition"), "gy 跳到型別定義")
T.ok(ours(buf, "<leader>vd", "vsplit_definition"), "<leader>vd 垂直分割看定義")
T.ok(ours(buf, "<leader>sd", "split_definition"), "<leader>sd 水平分割看定義")
T.ok(ours(buf, "K", "hover"), "Python 的 K 原本是 pydoc：改成 LSP hover")

local grr = map(buf, "grr")
T.ok(grr ~= nil and grr.buffer ~= 1 and grr.desc == "vim.lsp.buf.references()",
  "grr 是 nvim 內建的，不重綁")
T.ok(map(buf, "gri").buffer ~= 1, "gri 也不重綁")
T.ok(nav.available(buf, "references") and nav.available(buf, "implementation"),
  "內建的 grr / gri 登記成這裡能用")
T.ok(map(buf, "grn") ~= nil and map(buf, "gra") ~= nil, "沒有動到 gr 前綴的其他內建鍵（grn / gra）")

local other = vim.fn.bufadd(other_py)
vim.fn.bufload(other)
T.ok(map(other, "gd") == nil and not nav.available(other, "definition"), "沒有 LSP 的 buffer 不受影響")

---------------------------------------------------------------- gd 跨檔案、Ctrl-o 回來

api.nvim_win_set_cursor(0, { 4, 6 })
map(buf, "gd").callback()
vim.wait(2000, function() return same(api.nvim_buf_get_name(0), utils_py) end, 10)
T.ok(same(api.nvim_buf_get_name(0), utils_py), "gd 跳到另一個檔的定義（main.py → utils.py）")
T.eq(api.nvim_win_get_cursor(0), { 1, 4 }, "游標在 def process 的名字上")
vim.cmd("normal! \15")
T.ok(same(api.nvim_buf_get_name(0), main_py), "Ctrl-o 回到 main.py")
T.eq(api.nvim_win_get_cursor(0), { 4, 6 }, "回到按 gd 的那個位置")

---------------------------------------------------------------- 分割視窗

local function wins() return #api.nvim_tabpage_list_wins(0) end

local origin = api.nvim_get_current_win()
api.nvim_win_set_cursor(origin, { 4, 6 })
map(buf, "<leader>vd").callback()
vim.wait(2000, function() return wins() == 2 end, 10)
local new = api.nvim_get_current_win()
T.eq(wins(), 2, "<leader>vd 開了一個分割")
T.ok(new ~= origin and same(api.nvim_buf_get_name(api.nvim_win_get_buf(new)), utils_py), "新視窗是定義所在的檔")
T.eq(api.nvim_win_get_cursor(new), { 1, 4 }, "新視窗游標在定義上")
T.ok(api.nvim_win_get_position(new)[2] > api.nvim_win_get_position(origin)[2], "開在右邊")
T.ok(api.nvim_win_get_buf(origin) == buf and api.nvim_win_get_cursor(origin)[1] == 4, "原本的視窗不動")
vim.cmd("normal! \15")
T.ok(same(api.nvim_buf_get_name(0), main_py), "新視窗按 Ctrl-o 回到呼叫的地方")
vim.cmd("only")

api.nvim_win_set_cursor(0, { 4, 6 })
origin = api.nvim_get_current_win()
map(buf, "<leader>sd").callback()
vim.wait(2000, function() return wins() == 2 end, 10)
T.ok(wins() == 2 and api.nvim_win_get_position(api.nvim_get_current_win())[1] > api.nvim_win_get_position(origin)[1],
  "<leader>sd 開在下面")
vim.cmd("only")

-- 找不到定義：不留下空的分割
local nodef_buf = open(other_py)
start(nodef_buf, { definitionProvider = true }, { ["textDocument/definition"] = function() return nil end })
local notes = {}
local real_notify = vim.notify
vim.notify = function(msg) notes[#notes + 1] = msg end
api.nvim_win_set_cursor(0, { 3, 4 })
nav.split_definition("vsplit")
vim.wait(300)
vim.notify = real_notify
T.eq(wins(), 1, "找不到定義：沒有多開視窗")
T.ok(#notes > 0, "有告訴你找不到（" .. tostring(notes[1]) .. "）")

-- 好幾個定義（兩個 client 又回了同一個）：去重後讓你選
open(main_py)
local dup = start(buf, { definitionProvider = true }, {
  ["textDocument/definition"] = function() return { loc(utils_py, 0, 4), loc(other_py, 2, 4) } end,
})
local offered
local real_select = vim.ui.select
vim.ui.select = function(items, _, cb)
  offered = items
  cb(items[2])
end
api.nvim_win_set_cursor(0, { 4, 6 })
nav.split_definition("vsplit")
vim.wait(2000, function() return wins() == 2 end, 10)
vim.ui.select = real_select
T.eq(offered and #offered, 2, "兩個 client 回的 utils.py 去重後剩兩個選項")
T.ok(wins() == 2 and same(api.nvim_buf_get_name(0), other_py), "選第二個就開它")
T.eq(api.nvim_win_get_cursor(0), { 3, 4 }, "游標在選的那個定義上")
vim.cmd("only")

open(main_py)
api.nvim_win_set_cursor(0, { 4, 6 })
vim.ui.select = function(_, _, cb) cb(nil) end
nav.split_definition("vsplit")
vim.wait(300)
vim.ui.select = real_select
T.eq(wins(), 1, "選單取消：不開視窗")
T.ok(same(api.nvim_buf_get_name(0), main_py), "選單取消：還在原本的檔")
detach(buf, dup)

-- 打不開（位置壞掉）：收掉剛開的視窗
local w0 = wins()
local notify_err
vim.notify = function(msg) notify_err = msg end
local opened = nav.open_split("vsplit", { lnum = 1, col = 1 }, api.nvim_get_current_win())
vim.notify = real_notify
T.ok(opened == nil and wins() == w0, "打不開：剛開的分割收掉，不留空視窗")
T.ok(notify_err ~= nil, "打不開：有說原因")

---------------------------------------------------------------- 多個 client

local ubuf = open(utils_py)
local def_only = start(ubuf, { definitionProvider = true })
local type_only = start(ubuf, { typeDefinitionProvider = true })
T.ok(ours(ubuf, "gd", "definition") and ours(ubuf, "gy", "type_definition"), "兩個 client：各自支援的都綁上")
T.ok(map(ubuf, "gD") == nil or map(ubuf, "gD").buffer ~= 1, "兩個都不支援 declaration：gD 不綁")
T.ok(not nav.available(ubuf, "references"), "都不支援 references：grr 不算能用（提示不顯示）")
detach(ubuf, type_only)
T.ok(not ours(ubuf, "gy", "type_definition"), "支援型別定義的那個 detach：gy 拿掉")
T.ok(ours(ubuf, "gd", "definition"), "gd 還在（另一個 client 還支援）")
local def2 = start(ubuf, { definitionProvider = true })
detach(ubuf, def_only)
T.ok(ours(ubuf, "gd", "definition"), "還有別的 client 支援：gd 不拿掉")
detach(ubuf, def2)
T.ok(map(ubuf, "gd") == nil, "最後一個也走了：gd 拿掉")

---------------------------------------------------------------- 你自己的鍵不動

vim.keymap.set("n", "gD", "<cmd>echo 'mine'<cr>", { desc = "我的 gD" })
local u2 = start(ubuf, ALL)
T.eq(map(ubuf, "gD").desc, "我的 gD", "你全域綁的 gD 保留")
T.ok(not nav.available(ubuf, "declaration"), "被你拿走的鍵：提示不顯示成導航")

-- 掛上之後你又在 buffer 上綁了 gd：detach 時不要刪你的
vim.keymap.set("n", "gd", "<cmd>echo 'user gd'<cr>", { buffer = ubuf, desc = "我的 gd" })
detach(ubuf, u2)
T.eq(map(ubuf, "gd") and map(ubuf, "gd").desc, "我的 gd", "detach 只拿掉自己綁的")
pcall(vim.keymap.del, "n", "gd", { buffer = ubuf })

nav.setup({ override_existing = true })
u2 = start(ubuf, ALL)
T.ok(ours(ubuf, "gD", "declaration"), "override_existing = true：蓋掉（只在這個 buffer）")
local global_gD
for _, m in ipairs(api.nvim_get_keymap("n")) do
  if m.lhs == "gD" then global_gD = m.desc end
end
T.eq(global_gD, "我的 gD", "你的全域 gD 本身沒被刪")
vim.keymap.del("n", "gD")
detach(ubuf, u2)

---------------------------------------------------------------- 重複 setup / 關掉 / 自訂鍵

local function n_autocmds()
  return #api.nvim_get_autocmds({ group = "ariadne.navigation" })
end
nav.setup({})
local once = n_autocmds()
nav.setup({})
nav.setup({})
T.eq(n_autocmds(), once, "setup 三次 autocmd 還是同一組（" .. once .. " 個）")

-- buf (main.py) 還掛著 full：setup 之後的狀態
T.ok(ours(buf, "gd", "definition"), "setup 之前就掛上的 client：重新 setup 也會綁")

nav.setup({ enabled = false })
T.ok(map(buf, "gd") == nil and not ours(buf, "gy", "type_definition"), "enabled = false：已經綁的拿掉")
T.eq(n_autocmds(), 0, "enabled = false：沒有 autocmd")
local late = start(ubuf, ALL)
T.ok(map(ubuf, "gd") == nil, "enabled = false：之後掛上的也不綁")
detach(ubuf, late)

require("ariadne").setup({ navigation = false, lsp = false, disable = require("ariadne").modules })
T.ok(not nav.config.enabled, "ariadne.setup({ navigation = false }) 等於關掉")

nav.setup({ keymaps = { definition = "gh", declaration = false, vsplit_definition = "<leader>lv" } })
T.ok(ours(buf, "gh", "definition"), "自訂：definition 改成 gh")
T.ok(map(buf, "gd") == nil, "原本的 gd 不再綁")
T.ok(map(buf, "gD") == nil or map(buf, "gD").buffer ~= 1, "declaration = false：不綁")
T.ok(ours(buf, "<leader>lv", "vsplit_definition"), "自訂：<leader>lv")
T.ok(ours(buf, "gy", "type_definition"), "沒改的照預設")

---------------------------------------------------------------- 不碰非程式碼 buffer

nav.setup({})
local hex = api.nvim_create_buf(true, false)
vim.bo[hex].filetype = "hexpeek"
local hexc = start(hex, ALL)
T.ok(map(hex, "gd") == nil, "hexpeek 的 buffer 就算掛了 LSP 也不綁")
detach(hex, hexc)

local fbuf = open(other_py)
local fc = start(fbuf, ALL)
T.ok(ours(fbuf, "gd", "definition"), "一般檔案有綁")
vim.bo[fbuf].filetype = "binlens"
T.ok(map(fbuf, "gd") == nil, "同一個 buffer 換成 binlens 檢視：拿掉")
vim.bo[fbuf].filetype = "python"
detach(fbuf, fc)

vim.cmd("help")
local hbuf = api.nvim_get_current_buf()
nav.refresh(hbuf)
T.ok(nav.owned[hbuf] == nil and map(hbuf, "gd") == nil, "help buffer 不綁")
vim.cmd("close")

---------------------------------------------------------------- keyhint 跟實際鍵位一致

local registry = require("keyhint.registry")
local keyhint = require("keyhint").setup({})
local popup = require("keyhint.popup")
local help = require("keyhint.help")
local palette = require("keyhint.palette")

local function child_keys(tokens)
  local list = registry.children(tokens)
  local out = {}
  for _, c in ipairs(list) do out[c.key] = c end
  return out
end

open(main_py)
T.ok(vim.lsp.get_clients({ bufnr = buf })[1] ~= nil, "main.py 還掛著 LSP")
local g = child_keys({ "g" })
T.ok(g.d and g.d.desc == DESC.definition, "按 g：看得到 d 跳到定義")
T.ok(g.y and g.D, "按 g：gy / gD 也在")
T.ok(g.r and g.r.group, "按 g：r 是 LSP 群組")
local gr = child_keys({ "g", "r" })
T.ok(gr.r and gr.r.desc == DESC.references and gr.i, "按 gr：grr / gri")
T.ok(gr.n == nil and gr.a == nil, "server 不支援 rename / code action：grn / gra 不顯示")
local leader = child_keys({ "<leader>" })
T.ok(leader.v and leader.v.group and leader.s and leader.s.group, "按 Space：v / s 分割群組")
T.ok(child_keys({ "<leader>", "v" }).d ~= nil, "Space v d 看得到")

-- 顯示出來的每一條導航，這個 buffer 都真的按得到
local bad = {}
for _, e in ipairs(registry.entries) do
  if e.source == "navigation" and not e.group and registry.enabled(e) and map(buf, e.lhs) == nil then
    bad[#bad + 1] = e.lhs
  end
end
T.eq(bad, {}, "提示裡的導航鍵都真的綁了")

-- keyhint 綁了全域的 g（停頓才跳提示），直接打 gd 還是要走到 buffer 上的 gd
api.nvim_win_set_cursor(0, { 4, 6 })
api.nvim_feedkeys("gd", "mx", false)
vim.wait(2000, function() return same(api.nvim_buf_get_name(0), utils_py) end, 10)
T.ok(same(api.nvim_buf_get_name(0), utils_py), "裝了 keyhint，直接打 gd 也跳到定義")
vim.cmd("normal! \15")
T.ok(same(api.nvim_buf_get_name(0), main_py), "打 Ctrl-o 回來")

-- 從提示執行 = 按那個鍵
api.nvim_win_set_cursor(0, { 4, 6 })
popup.execute(registry.get("gd"))
vim.wait(2000, function() return same(api.nvim_buf_get_name(0), utils_py) end, 10)
T.ok(same(api.nvim_buf_get_name(0), utils_py), "從提示選 gd：真的跳到定義")
vim.cmd("normal! \15")

api.nvim_win_set_cursor(0, { 4, 6 })
popup.execute(registry.get("<leader>vd"))
vim.wait(2000, function() return #api.nvim_tabpage_list_wins(0) == 2 end, 10)
T.ok(#api.nvim_tabpage_list_wins(0) == 2 and same(api.nvim_buf_get_name(0), utils_py),
  "從提示選 Space v d：開分割看定義")
vim.cmd("only")
open(main_py)

local ctx = help.context(buf)
local nav_sec
for _, s in ipairs(ctx.sections) do
  if s.title:find("LSP 導航", 1, true) then nav_sec = s end
end
T.ok(nav_sec ~= nil, "g?：有 LSP 導航段落")
local listed = {}
for _, it in ipairs(nav_sec and nav_sec.items or {}) do listed[it.keys] = true end
T.ok(listed.gd and listed.grr and listed["<leader>vd"], "g?：列出 gd / grr / <leader>vd")
local dup_local = 0
for _, s in ipairs(ctx.sections) do
  if s.title == "這個視窗專屬" then
    for _, it in ipairs(s.items) do
      if it.desc == DESC.definition then dup_local = dup_local + 1 end
    end
  end
end
T.eq(dup_local, 0, "g?：同一個鍵不重複列兩次")

local function palette_has(lhs)
  for _, it in ipairs(palette.items(true)) do
    if it.keys == lhs then return true end
  end
  return false
end
T.ok(palette_has("<leader>vd") and palette_has("gd"), "<leader>?：搜得到導航動作")

-- 沒有 LSP 的 buffer：導航都不顯示，gr 也不當群組（gr{字} 是內建的虛擬取代）
local plain = open(T.write_file(dir .. "/notes.txt", { "hello" }))
g = child_keys({ "g" })
T.ok(g.d == nil and g.y == nil and g.r == nil, "沒有 LSP：g 底下沒有 d / y / r")
T.ok(child_keys({ "<leader>" }).v == nil, "沒有 LSP：Space 底下沒有 v")
T.ok(not palette_has("<leader>vd"), "沒有 LSP：面板也沒有")
local ctx2 = help.context(plain)
local has_nav = false
for _, s in ipairs(ctx2.sections) do
  if s.title:find("LSP 導航", 1, true) then has_nav = true end
end
T.ok(not has_nav, "沒有 LSP：g? 不列導航")

-- 換了鍵：提示跟著換
nav.setup({ keymaps = { definition = "gh" } })
open(main_py)
g = child_keys({ "g" })
T.ok(g.h and g.h.desc == DESC.definition and g.d == nil, "keymaps.definition = gh：提示顯示 gh 不是 gd")
nav.setup({})
T.ok(child_keys({ "g" }).d ~= nil, "改回來：gd 又出現")

-- 停頓後才按、提示裡沒有的鍵：有人綁就照綁的做（不是內建的）
local hit = false
vim.keymap.set("n", "gz", function() hit = true end, { buffer = buf, desc = "測試用" })
local real_getchar = popup.getchar
popup.getchar = function() return "z" end
popup.run({ "g" })
popup.getchar = real_getchar
T.ok(hit, "提示裡沒有的 gz：執行你綁的 gz")

stop_all()
T.finish()
