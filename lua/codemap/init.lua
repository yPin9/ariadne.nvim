-- codemap.nvim — 剛接手一個專案時的第一眼
--
-- 打開陌生專案，第一個問題不是「這個函式在做什麼」，而是「從哪裡開始讀」。
-- codemap 掃一遍專案，把答案攤在一個視窗裡：
--   用了哪些語言、各多少行 / 程式從哪裡進來（main、module_init、__main__…）/
--   怎麼建置、說明文件在哪 / 哪個目錄最大 / 哪些檔最常改（git 歷史）/ 下一步讀什麼
-- 每一項都可以 <CR> 跳過去、灌進 quickfix、記進 readtrail，或匯出成 markdown。
local scan = require("codemap.scan")

local M = {}

M.config = {
  max_files = 20000,         -- 超過就只掃前面這些（kernel 等級的專案請對子目錄跑）
  max_file_size = 1024 * 1024, -- 比這大的檔不讀內容（只算檔數）
  hot_commits = 500,         -- 熱點看最近幾個 commit
  hot_limit = 10,            -- 熱點列幾個
  depth = 1,                 -- 目錄樹一開始展開幾層
  files_per_dir = 8,         -- 展開的目錄底下最多列幾個檔（依行數）
  export_file = ".codemap.md",
  window = { position = "left", width = 64 },
  keymaps = false,           -- true = 套用預設 <leader>m* 鍵位
}

M.maps = {}                  -- root -> 掃描結果（同一個 nvim 裡重開不用重掃）
M.current = nil              -- 最近一次打開的 root

--- 專案根目錄：給了 dir 就用它，否則從 cwd 往上找 .git，找不到就用 cwd
function M.root(dir)
  if dir and dir ~= "" then
    local p = vim.fs.normalize(vim.fn.fnamemodify(vim.fn.expand(dir), ":p"))
    if #p > 1 and not p:match("^%a:/$") then p = p:gsub("/$", "") end
    return p
  end
  local cwd = vim.fs.normalize(vim.fn.getcwd())
  local git = vim.fs.find(".git", { path = cwd, upward = true })[1]
  return git and vim.fs.normalize(vim.fs.dirname(git)) or cwd
end

--- 掃描（有快取就用快取；force = 重掃）
function M.get(root, force)
  root = vim.fs.normalize(root or M.root())
  if force or not M.maps[root] then
    M.maps[root] = scan.build(root, M.config)
  end
  M.current = root
  return M.maps[root]
end

function M.abspath(map, rel)
  return vim.fs.joinpath(map.root, rel)
end

--- 入口點與熱點灌進 quickfix
function M.to_quickfix(map, open)
  map = map or M.get(M.current)
  local items = {}
  for _, e in ipairs(map.entries) do
    items[#items + 1] = { filename = M.abspath(map, e.file), lnum = e.lnum, text = "[入口] " .. e.label }
  end
  for _, h in ipairs(map.hot) do
    items[#items + 1] = { filename = M.abspath(map, h.file), lnum = 1,
      text = string.format("[常改] 近 %d 個 commit 裡改了 %d 次", M.config.hot_commits, h.count) }
  end
  for _, b in ipairs(map.build) do
    items[#items + 1] = { filename = M.abspath(map, b.file), lnum = 1, text = "[建置] " .. b.label }
  end
  vim.fn.setqflist({}, " ", { title = "codemap: " .. vim.fn.fnamemodify(map.root, ":t"), items = items })
  if open ~= false and #items > 0 then vim.cmd("copen") end
  return #items
end

--- 記進 readtrail（當成這次讀碼的起點）
function M.to_readtrail(map, file, lnum, note)
  local ok, rt = pcall(require, "readtrail")
  if not ok then
    vim.notify("codemap: 沒有 readtrail，記不了", vim.log.levels.WARN)
    return nil
  end
  return rt.add({ file = M.abspath(map, file), lnum = lnum or 1, note = note or "", tag = "entry" })
end

function M.open(dir, force)
  local root = M.root(dir)
  if not vim.uv.fs_stat(root) then
    vim.notify("codemap: 找不到 " .. root, vim.log.levels.WARN)
    return nil
  end
  local t0 = vim.uv.hrtime()
  local map = M.get(root, force)
  local ms = (vim.uv.hrtime() - t0) / 1e6
  if ms > 1000 then
    vim.notify(string.format("codemap: 掃了 %d 個檔，花了 %.1f 秒（結果會留著，R 重掃）", map.total.files, ms / 1000))
  end
  return require("codemap.ui").open(map)
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  if M.config.keymaps then
    local map = function(lhs, rhs, desc) vim.keymap.set("n", lhs, rhs, { desc = desc }) end
    map("<leader>mm", function() M.open() end, "codemap: 專案鳥瞰")
    map("<leader>mq", function() M.to_quickfix() end, "codemap: 入口與熱點灌進 quickfix")
    map("<leader>mx", function()
      local path = require("codemap.export").write()
      if path then vim.notify("codemap: 已匯出 " .. path) end
    end, "codemap: 匯出 markdown")
  end
  return M
end

return M
