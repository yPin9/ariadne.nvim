-- 端對端：install.sh 裝完之後，用真的 clangd / pyright 追一次呼叫鏈
--
--   nvim --headless "+lua vim.schedule(function() dofile('tests/e2e/lsp_check.lua') end)"
--
-- 用的是 install.sh 寫好的使用者設定（不是 --clean），驗證的是「裝完就能用」：
-- ariadne 自動啟用了 LSP、server 起得來、callchain 追得到跨檔案的 caller。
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

io.stdout:write(failed == 0 and "E2E OK\n" or ("E2E FAILED (" .. failed .. ")\n"))
vim.cmd(failed == 0 and "qa!" or "cq!")
