-- cheatsheet.nvim — 一鍵叫出速查表
--
-- 讀碼／逆向時卡住的常常不是觀念，是「那個指令怎麼打」。
-- 這個 plugin 把速查表放在浮動視窗裡（純 markdown，隨你改），
-- 內建 nvim 讀碼鍵位、gdb、binutils、radare2、tags 幾份，
-- 也可以指向你自己的筆記資料夾。
local M = {}

M.config = {
  dirs = {},              -- 額外的 markdown 速查表資料夾（你自己的筆記）
  builtin = true,         -- 是否載入內建的幾份
  window = { width = 0.8, height = 0.8, border = "rounded" },
  keymaps = false,        -- true = 綁 <leader>? 開清單、<leader>K 開側欄

  --- 常駐側欄（:CheatSide）：內容跟著游標所在的視窗自動換
  side = {
    width = 60,
    position = "right",       -- right | left
    --- filetype -> 疊哪幾份（原生／外部工具那份排前面，這套外掛自己的排後面）
    context = {
      asm = { "binutils", "myplugins" },        -- binlens 反組譯
      binlens = { "binutils", "myplugins" },    -- 符號表 / sections / header
      hexpeek = { "binutils", "myplugins" },
      codemap = { "nvim-reading", "myplugins" },
      readtrail = { "nvim-reading", "myplugins" },
      callchain = { "nvim-reading", "myplugins" },
      qf = { "nvim-reading", "myplugins" },
      help = { "nvim-reading" },
    },
    --- terminal buffer：比對名稱與 term_title（依序，先中先贏）
    terminal = {
      { match = "gdb", sheets = { "gdb", "myplugins" } },
      { match = "radare", sheets = { "radare2", "myplugins" } },
      { match = "r2", sheets = { "radare2", "myplugins" } },
    },
    default = { "nvim-reading", "myplugins" },
  },
}

--- name -> { name, title, path }
M.sheets = {}

local function plugin_cheats_dir()
  local src = debug.getinfo(1, "S").source:sub(2)          -- .../lua/cheatsheet/init.lua
  local root = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(src)))
  return vim.fs.joinpath(root, "cheats")
end

local function title_of(path)
  local fd = io.open(path, "r")
  if not fd then return nil end
  for _ = 1, 10 do
    local line = fd:read("*l")
    if not line then break end
    local t = line:match("^#%s+(.+)$")
    if t then
      fd:close()
      return t
    end
  end
  fd:close()
  return vim.fn.fnamemodify(path, ":t:r")
end

local function scan(dir)
  local out = {}
  local ok, entries = pcall(vim.fn.readdir, dir)
  if not ok or not entries then return out end
  for _, f in ipairs(entries) do
    if f:match("%.md$") then
      local path = vim.fs.joinpath(dir, f)
      out[#out + 1] = { name = f:gsub("%.md$", ""), path = path, title = title_of(path) }
    end
  end
  return out
end

--- 重新掃描所有來源
function M.reload()
  M.sheets = {}
  local dirs = {}
  if M.config.builtin then dirs[#dirs + 1] = plugin_cheats_dir() end
  vim.list_extend(dirs, M.config.dirs)
  for _, d in ipairs(dirs) do
    for _, s in ipairs(scan(vim.fn.expand(d))) do
      M.sheets[s.name] = s        -- 後面的來源同名時覆蓋內建，方便你改成自己的版本
    end
  end
  return M.sheets
end

function M.list()
  if vim.tbl_isempty(M.sheets) then M.reload() end
  local names = vim.tbl_keys(M.sheets)
  table.sort(names)
  local out = {}
  for _, n in ipairs(names) do out[#out + 1] = M.sheets[n] end
  return out
end

function M.get(name)
  if vim.tbl_isempty(M.sheets) then M.reload() end
  return M.sheets[name]
end

function M.lines(name)
  local s = M.get(name)
  if not s then return nil end
  local ok, lines = pcall(vim.fn.readfile, s.path)
  if not ok then return nil end
  return lines
end

--- 關鍵字過濾：留下命中的行，並保留它上面最近的標題當上下文
function M.filter(lines, pattern)
  if not pattern or pattern == "" then return lines end
  local pat = pattern:lower()
  local out, heading, heading_shown = {}, nil, false
  for _, l in ipairs(lines) do
    if l:match("^#+%s") then
      heading, heading_shown = l, false
    elseif l:lower():find(pat, 1, true) then
      if heading and not heading_shown then
        out[#out + 1] = heading
        heading_shown = true
      end
      out[#out + 1] = l
    end
  end
  if #out == 0 then out[1] = "（沒有命中「" .. pattern .. "」）" end
  return out
end

function M.open(name, pattern)
  return require("cheatsheet.ui").open(name, pattern)
end

--- 常駐側欄：不給名字就跟著情境自動換
function M.side(name)
  return require("cheatsheet.side").toggle(name)
end

function M.pick()
  local sheets = M.list()
  if #sheets == 0 then
    vim.notify("cheatsheet: 找不到任何速查表", vim.log.levels.WARN)
    return
  end
  local items = {}
  for _, s in ipairs(sheets) do items[#items + 1] = string.format("%-14s %s", s.name, s.title or "") end
  vim.ui.select(items, { prompt = "速查表：" }, function(_, idx)
    if idx then M.open(sheets[idx].name) end
  end)
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  M.reload()
  if M.config.keymaps then
    vim.keymap.set("n", "<leader>?", M.pick, { desc = "cheatsheet: 選一份速查表" })
    vim.keymap.set("n", "<leader>K", function() M.side() end,
      { desc = "cheatsheet: 常駐速查側欄（跟著情境換）" })
  end
  return M
end

return M
