-- ariadne.lsp — 裝了 clangd / pyright 就自動啟用，callchain 才有東西可以問
--
-- 以前要自己在 init.lua 寫 vim.lsp.config / vim.lsp.enable，install.sh 產生的設定也沒寫，
-- 結果裝完 callchain 什麼都追不到。這裡的規則：
--   - 執行檔找得到才啟用（PATH，或 pipx / npm 常放的 ~/.local/bin、~/.npm-global/bin）
--   - 同一組（例如 Python）只啟用一個；你自己已經啟用了同一組的任何一個，就整組不碰
--   - 等你的 init.lua 跑完（VimEnter）才決定，所以寫在 lazy.setup 後面的設定也看得到
--   - require("ariadne").setup({ lsp = false }) 整個關掉
local M = {}

local PY_ROOTS = { "pyrightconfig.json", "pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", ".git" }

--- 依序嘗試；group 裡第一個找得到執行檔的勝出
M.servers = {
  {
    group = "c", name = "clangd", also = { "ccls" },
    cmd = { "clangd", "--background-index" },
    filetypes = { "c", "cpp", "objc", "objcpp", "cuda" },
    root_markers = { "compile_commands.json", "compile_flags.txt", ".clangd", ".git" },
  },
  {
    group = "python", name = "pyright",
    cmd = { "pyright-langserver", "--stdio" },
    filetypes = { "python" },
    root_markers = PY_ROOTS,
    settings = { python = { analysis = { autoSearchPaths = true, useLibraryCodeForTypes = true } } },
  },
  {
    group = "python", name = "basedpyright",
    cmd = { "basedpyright-langserver", "--stdio" },
    filetypes = { "python" },
    root_markers = PY_ROOTS,
    -- basedpyright 預設的 recommended 會冒出一大堆型別警告；跟 pyright 一樣用 standard
    settings = { basedpyright = { analysis = {
      autoSearchPaths = true, useLibraryCodeForTypes = true, typeCheckingMode = "standard",
    } } },
  },
}

M.enabled = {}   -- 這次實際啟用了哪些（給 verify / 除錯用）

--- 找執行檔的完整路徑，找不到回傳 nil。測試可以換掉
function M.find(exe)
  if vim.fn.has("win32") == 1 then
    -- npm 在同一個目錄放 pyright-langserver（給 sh 的腳本）和 .cmd，
    -- 啟動行程時不會自己補副檔名，要明確挑 Windows 能執行的那個
    for _, ext in ipairs({ ".exe", ".cmd", ".bat" }) do
      local p = vim.fn.exepath(exe .. ext)
      if p ~= "" then return p end
    end
    return nil
  end
  local p = vim.fn.exepath(exe)
  if p ~= "" then return p end
  -- 從桌面捷徑開 nvim 時 PATH 可能還沒有這些（Ubuntu 的 .profile 要重新登入才會加）
  for _, dir in ipairs({ "~/.local/bin", "~/.npm-global/bin" }) do
    local f = vim.fn.expand(dir .. "/" .. exe)
    if vim.fn.executable(f) == 1 then return f end
  end
  return nil
end

local function taken(server)
  if vim.lsp.is_enabled(server.name) then return true end
  for _, other in ipairs(server.also or {}) do
    if vim.lsp.is_enabled(other) then return true end
  end
  return false
end

--- 現在就決定要啟用哪些。回傳啟用的名字
function M.apply()
  M.enabled = {}
  local done = {}
  -- 先看每一組有沒有已經被你自己啟用的
  for _, s in ipairs(M.servers) do
    if taken(s) then done[s.group] = true end
  end
  for _, s in ipairs(M.servers) do
    if not done[s.group] then
      local path = M.find(s.cmd[1])
      if path then
        local cmd = vim.deepcopy(s.cmd)
        cmd[1] = path
        vim.lsp.config(s.name, {
          cmd = cmd, filetypes = s.filetypes, root_markers = s.root_markers, settings = s.settings,
        })
        vim.lsp.enable(s.name)
        done[s.group] = true
        M.enabled[#M.enabled + 1] = s.name
      end
    end
  end
  return M.enabled
end

function M.setup()
  if vim.v.vim_did_enter == 1 then
    M.apply()   -- lazy 晚載入（開機後才 setup）：直接做，enable 會補掛已經開著的 buffer
  else
    vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = function() M.apply() end })
  end
end

return M
