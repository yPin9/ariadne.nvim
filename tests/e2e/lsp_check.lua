-- 端對端：install.sh 裝完之後，用真的 clangd / pyright 追一次呼叫鏈
--
--   nvim --headless "+lua vim.schedule(function() dofile('tests/e2e/lsp_check.lua') end)"
--
-- 用的是 install.sh 寫好的使用者設定（不是 --clean），驗證的是「裝完就能用」：
-- ariadne 自動啟用了 LSP、server 起得來、callchain 追得到跨檔案的 caller、
-- gd / Ctrl-o / <leader>vd 不用任何設定就能跨檔案跳。
-- 要看的語言用 E2E_LANGS 指定（預設 c,python）。
local tree = require("callchain.tree")
local lsp = require("callchain.lsp")

local failed = 0
local function check(ok, msg)
  io.stdout:write((ok and "  ok   " or "  FAIL ") .. msg .. "\n")
  if not ok then failed = failed + 1 end
end

local function project(files)
  local dir = vim.fn.tempname()
  for name, lines in pairs(files) do
    local path = dir .. "/" .. name
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile(lines, path)
  end
  vim.fn.mkdir(dir .. "/.git", "p")
  return vim.uv.fs_realpath(dir)
end

--- 開 files（最後一個留在畫面上），游標放在 row/col，往上追 depth 層，回傳整棵樹的名字
local function trace(dir, files, row, col, direction)
  for _, f in ipairs(files) do vim.cmd.edit(vim.fn.fnameescape(dir .. "/" .. f)) end
  local buf = vim.api.nvim_get_current_buf()
  local attached = vim.wait(60000, function()
    return lsp.pick_client(buf) ~= nil and lsp.pick_client(buf).initialized
  end, 100)
  if not attached then return nil, lsp.no_client_reason(buf) end
  vim.api.nvim_win_set_cursor(0, { row, col })

  -- server 剛起來時索引還沒好，第一次可能回空：重試到有 caller 或逾時
  local names, last_err
  local deadline = vim.uv.now() + 60000
  repeat
    local done = false
    names, last_err = nil, nil
    lsp.prepare(buf, 0, function(err, item, client_id)
      if err then last_err = err; done = true; return end
      lsp.for_direction(client_id, item, direction, function(start)
        local root = tree.node(start, client_id, direction, nil, nil)
        tree.expand(root, 3, { budget = { count = 0, max = 100 }, refs = true }, function()
          names = {}
          tree.walk(root, function(n) names[#names + 1] = n.name end)
          done = true
        end)
      end)
    end)
    vim.wait(20000, function() return done end, 50)
    if names and #names > 1 then break end
    vim.wait(1000)
  until vim.uv.now() > deadline
  return names, last_err
end

local langs = {}
for l in (vim.env.E2E_LANGS or "c,python"):gmatch("[^,]+") do langs[l] = true end

io.stdout:write("ariadne.lsp 啟用了：" .. table.concat(require("ariadne.lsp").enabled, ", ") .. "\n")

if langs.c then
  io.stdout:write("== C (clangd) ==\n")
  local dir = project({
    ["compile_flags.txt"] = { "-xc" },
    ["src/parse.c"] = { "int parse(const char *s) {", "  return s[0];", "}" },
    ["src/main.c"] = {
      "int parse(const char *s);",
      "static int (*cb)(const char *) = parse;",
      "int main(void) {",
      "  return parse(\"x\");",
      "}",
    },
  })
  -- 游標放在函式內部（return 那行），不是名字上
  local names, err = trace(dir, { "src/main.c", "src/parse.c" }, 2, 4, "incoming")
  check(names ~= nil, "clangd 掛上而且追得到" .. (err and ("：" .. err) or ""))
  names = names or {}
  check(names[1] == "parse", "游標在函式內部 → 追 parse（拿到 " .. tostring(names[1]) .. "）")
  check(vim.tbl_contains(names, "main"), "跨檔案的 caller main 有出現（" .. table.concat(names, ", ") .. "）")
end

if langs.python then
  io.stdout:write("== Python (pyright) ==\n")
  local dir = project({
    ["pyproject.toml"] = { "[project]", 'name = "e2e"' },
    ["app/__init__.py"] = { "" },
    ["app/core.py"] = {
      "class Store:",
      "    def __init__(self, path):",
      "        self.path = path",
      "",
      "",
      "def parse(text):",
      "    return text.split()",
    },
    ["app/main.py"] = {
      "from app.core import Store, parse",
      "",
      "HANDLERS = {}",
      "",
      "",
      "def register(name):",
      "    def deco(fn):",
      "        HANDLERS[name] = fn",
      "        return fn",
      "    return deco",
      "",
      "",
      '@register("load")',
      "def handle_load(arg):",
      "    return parse(Store(arg).path)",
    },
  })
  local names, err = trace(dir, { "app/main.py", "app/core.py" }, 7, 4, "incoming")
  check(names ~= nil, "pyright 掛上而且追得到" .. (err and ("：" .. err) or ""))
  names = names or {}
  check(names[1] == "parse", "游標在函式內部 → 追 parse（拿到 " .. tostring(names[1]) .. "）")
  check(vim.tbl_contains(names, "handle_load"), "跨檔案的 caller handle_load 有出現（" .. table.concat(names, ", ") .. "）")
  check(vim.tbl_contains(names, '@register("load")'), "decorator 註冊列出來了")

  names = trace(dir, { "app/core.py" }, 2, 8, "incoming") or {}
  check(names[1] == "Store", "往上追 __init__ 改追 class（拿到 " .. tostring(names[1]) .. "）")
  check(vim.tbl_contains(names, "handle_load"), "Store(arg) 的 caller 有出現（" .. table.concat(names, ", ") .. "）")
end

---------------------------------------------------------------- 導航鍵（ariadne.navigation）
-- 使用者什麼都沒設定：LSP 掛上後 gd 就該跳到別的檔的定義，Ctrl-o 回來，<leader>vd 開在右邊

local api = vim.api

local function same(a, b) return vim.fs.normalize(a):lower() == vim.fs.normalize(b):lower() end

local function keymap(lhs)
  local m = vim.fn.maparg(lhs, "n", false, true)
  return (type(m) == "table" and m.lhs) and m or nil
end

--- 開 files（最後一個留在畫面上），等 client 掛上；回傳 buffer
local function attach(dir, files)
  vim.cmd("silent! only")
  for _, f in ipairs(files) do vim.cmd.edit(vim.fn.fnameescape(dir .. "/" .. f)) end
  local buf = api.nvim_get_current_buf()
  vim.wait(60000, function()
    local c = lsp.pick_client(buf)
    return c ~= nil and c.initialized and keymap("gd") ~= nil and keymap("gd").buffer == 1
  end, 100)
  return buf
end

--- 在 buf 的 row/col 按 lhs（真的走 mapping），等到目前視窗換成 target；server 還在索引就重試
local function press_until(buf, lhs, row, col, target)
  local deadline = vim.uv.now() + 60000
  repeat
    api.nvim_set_current_buf(buf)
    api.nvim_win_set_cursor(0, { row, col })
    local m = keymap(lhs)
    if not m then return false end
    m.callback()
    if vim.wait(5000, function() return same(api.nvim_buf_get_name(0), target) end, 50) then return true end
    vim.cmd("silent! only")
  until vim.uv.now() > deadline
  return false
end

local function nav_check(label, dir, files, from, row, col, target, want_row)
  io.stdout:write("== 導航 " .. label .. " ==\n")
  local buf = attach(dir, files)
  local here = dir .. "/" .. from
  local gd = keymap("gd")
  check(gd ~= nil and gd.buffer == 1, "什麼都沒設定，gd 已經綁好（" .. tostring(gd and gd.desc) .. "）")
  check(keymap("K") ~= nil, "K 有綁（hover）")
  check(keymap("<leader>vd") ~= nil, "<leader>vd 有綁")

  local ok = press_until(buf, "gd", row, col, dir .. "/" .. target)
  check(ok, "gd 從 " .. from .. " 跳到 " .. target .. "（現在在 " .. api.nvim_buf_get_name(0) .. "）")
  check(api.nvim_win_get_cursor(0)[1] == want_row, "落在定義那一行（第 " .. api.nvim_win_get_cursor(0)[1] .. " 行）")
  vim.cmd("normal! \15")
  check(same(api.nvim_buf_get_name(0), here) and api.nvim_win_get_cursor(0)[1] == row, "Ctrl-o 回到 " .. from .. " 第 " .. row .. " 行")

  vim.cmd("silent! only")
  local origin = api.nvim_get_current_win()
  ok = press_until(buf, "<leader>vd", row, col, dir .. "/" .. target)
  local wins = #api.nvim_tabpage_list_wins(0)
  check(ok and wins == 2, "<leader>vd 開了分割看 " .. target .. "（" .. wins .. " 個視窗）")
  check(api.nvim_win_is_valid(origin) and same(api.nvim_buf_get_name(api.nvim_win_get_buf(origin)), here),
    "原本的視窗還在 " .. from)
  vim.cmd("silent! only")
end

if langs.python then
  local dir = project({
    ["main.py"] = { "from utils import process", "", "def main():", "    process()" },
    ["utils.py"] = { "def process():", '    print("Hello")' },
  })
  nav_check("Python", dir,
    { "main.py" }, "main.py", 4, 6, "utils.py", 1)
end

if langs.c then
  local dir = project({
    ["compile_flags.txt"] = { "-xc" },
    ["parse.h"] = { "int parse(const char *s);" },
    ["parse.c"] = { '#include "parse.h"', "", "int parse(const char *s) {", "  return s[0];", "}" },
    ["main.c"] = { '#include "parse.h"', "", "int main(void) {", '  return parse("x");', "}" },
  })
  -- parse.c 先開過，clangd 的索引才知道定義在哪（真實專案有 compile_commands.json 會自己索引）
  nav_check("C (clangd)", dir, { "parse.c", "main.c" }, "main.c", 4, 10, "parse.c", 3)
end

io.stdout:write(failed == 0 and "E2E OK\n" or ("E2E FAILED (" .. failed .. ")\n"))
vim.cmd(failed == 0 and "qa!" or "cq!")
