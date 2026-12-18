-- ariadne.nvim — 一次設定七個外掛
--
-- 阿里阿德涅給了忒修斯一團線，讓他從迷宮裡走得出來。
-- 這七個外掛做的是同一件事：讀陌生 codebase / binary 時，
-- 先看清迷宮的全貌（codemap）、把走過的路留成線（readtrail）、把呼叫關係拉成鏈（callchain）、
-- 把看不懂的位元組攤開（hexpeek / binlens）、把指令與鍵位擺在眼前（cheatsheet / keyhint）。
--
-- 七個都能單獨 require 使用；這個模組只是幫你一次設定完。
local M = {}

--- 順序有意義：keyhint 要最後，它會偵測哪些外掛在場來決定顯示什麼
M.modules = { "codemap", "readtrail", "callchain", "hexpeek", "binlens", "cheatsheet", "keyhint" }

M.setup_done = {}

--- opts 形如：
---   require("ariadne").setup({
---     readtrail = { context_lines = 4 },
---     keyhint = { timeoutlen = 300 },
---     disable = { "binlens" },        -- 不想載的
---     lsp = false,                    -- 不要自動啟用 clangd / pyright（預設會）
---     navigation = false,             -- 不要在 LSP 掛上時綁 gd / grr / K / <leader>vd …（預設會）
---     -- 或細調：navigation = { override_existing = false, keymaps = { declaration = false, hover = "gh" } }
---   })
--- 每個外掛的預設值見 docs/<外掛>.md 或 :help ariadne
function M.setup(opts)
  opts = opts or {}
  local disabled = {}
  for _, name in ipairs(opts.disable or {}) do disabled[name] = true end

  M.setup_done = {}
  -- LSP 導航鍵要在 keyhint 之前設定好，keyhint 的提示才從同一份定義長出來
  local nok, nerr = pcall(require("ariadne.navigation").setup, opts.navigation)
  if not nok then
    vim.notify("ariadne: navigation 設定失敗 " .. tostring(nerr), vim.log.levels.ERROR)
  end
  for _, name in ipairs(M.modules) do
    if not disabled[name] and opts[name] ~= false then
      local ok, mod = pcall(require, name)
      if ok and type(mod) == "table" and type(mod.setup) == "function" then
        local mok, err = pcall(mod.setup, opts[name] or {})
        if mok then
          M.setup_done[name] = true
        else
          vim.notify(string.format("ariadne: %s 設定失敗 %s", name, tostring(err)), vim.log.levels.ERROR)
        end
      end
    end
  end
  -- callchain 要 LSP：clangd / pyright 裝了就啟用（你自己設定過的不碰）
  if opts.lsp ~= false then require("ariadne.lsp").setup() end
  return M
end

--- 哪些外掛掛上了（給 :checkhealth 與除錯用）
function M.status()
  local out = {}
  for _, name in ipairs(M.modules) do
    out[#out + 1] = { name = name, loaded = package.loaded[name] ~= nil, setup = M.setup_done[name] == true }
  end
  return out
end

return M
