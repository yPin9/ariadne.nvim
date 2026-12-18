-- ariadne（總設定）與 ariadne.lsp（自動啟用 clangd / pyright）的 headless 測試
-- 不需要真的 server：把 ariadne.lsp.find 換成假的，也不開 C / Python 的 buffer，所以不會真的起 server。
local T = require("helpers")
T.start("ariadne")

local alsp = require("ariadne.lsp")
local NAMES = { "clangd", "ccls", "pyright", "basedpyright" }

local function reset()
  for _, n in ipairs(NAMES) do
    if vim.lsp.is_enabled(n) then vim.lsp.enable(n, false) end
  end
end

local function installed(list)
  local set = {}
  for _, e in ipairs(list) do set[e] = true end
  alsp.find = function(exe) return set[exe] and ("/opt/bin/" .. exe) or nil end
end

installed({})
T.eq(alsp.apply(), {}, "什麼都沒裝就什麼都不啟用")

installed({ "clangd", "pyright-langserver", "basedpyright-langserver" })
T.eq(alsp.apply(), { "clangd", "pyright" }, "裝了就啟用，Python 只啟用一個")
T.ok(vim.lsp.is_enabled("clangd") and vim.lsp.is_enabled("pyright"), "真的有 vim.lsp.enable")
T.ok(not vim.lsp.is_enabled("basedpyright"), "同一組的第二個不啟用")
T.eq(vim.lsp.config.pyright.cmd, { "/opt/bin/pyright-langserver", "--stdio" }, "cmd 用找到的完整路徑")
T.eq(vim.lsp.config.pyright.filetypes, { "python" }, "filetypes 有設")
reset()

installed({ "basedpyright-langserver" })
T.eq(alsp.apply(), { "basedpyright" }, "只有 basedpyright 就用它")
T.eq(vim.lsp.config.basedpyright.settings.basedpyright.analysis.typeCheckingMode, "standard",
  "basedpyright 不用預設的 recommended（警告太多）")
reset()

-- 使用者自己設定過的不碰
installed({ "clangd", "pyright-langserver", "basedpyright-langserver" })
vim.lsp.config("basedpyright", { cmd = { "my-basedpyright" } })
vim.lsp.enable("basedpyright")
vim.lsp.config("ccls", { cmd = { "ccls" } })
vim.lsp.enable("ccls")
T.eq(alsp.apply(), {}, "你已經啟用 basedpyright、ccls：整組都不碰")
T.ok(not vim.lsp.is_enabled("pyright") and not vim.lsp.is_enabled("clangd"), "沒有多開第二個 server")
T.eq(vim.lsp.config.basedpyright.cmd, { "my-basedpyright" }, "你的設定沒被改")
reset()

-- ariadne.setup 的 lsp 開關
local calls = 0
alsp.setup = function() calls = calls + 1 end
require("ariadne").setup({ lsp = false })
T.eq(calls, 0, "lsp = false 不自動啟用")
require("ariadne").setup({})
T.eq(calls, 1, "預設會自動啟用")

T.finish()
