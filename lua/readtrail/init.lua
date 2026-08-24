-- readtrail.nvim — 讀碼軌跡外化
--
-- 讀陌生 codebase 時，腦子裝不下「我剛剛看過哪些關鍵點、為什麼關鍵」。
-- 這個 plugin 把那條軌跡外化成可持久化、可排序、可匯出成 markdown 筆記的清單。
-- 和 harpoon 的差別：harpoon 是「常用檔快速切換」，readtrail 是「一次攻堅的線索鏈」——
-- 每一筆帶註記與 tag，順序有意義，最後要能變成一篇讀碼筆記交出去。
local store = require("readtrail.store")

local M = {}

M.config = {
  sign = { enable = true, hl = "DiagnosticSignInfo" },
  virt_note = true,          -- 行尾用虛擬文字顯示註記
  context_lines = 3,         -- 匯出 markdown 時每筆帶幾行上下文
  auto_save = true,          -- 每次異動就寫檔
  export_file = ".readtrail.md",
  default_tag = "mark",
  keymaps = false,           -- true = 套用預設 <leader>r* 鍵位
  window = { width = 0.75, height = 0.6, border = "rounded" },
}

M.ns = vim.api.nvim_create_namespace("readtrail")

local state = nil

---------------------------------------------------------------- 路徑工具

local function relpath(abs, root)
  abs = vim.fs.normalize(abs)
  if abs:sub(1, #root + 1) == root .. "/" then
    return abs:sub(#root + 2)
  end
  return abs
end

function M.abspath(file)
  if file:sub(1, 1) == "/" or file:match("^%a:/") then return file end
  return vim.fs.joinpath(M.state().root, file)
end

---------------------------------------------------------------- 狀態

function M.state()
  if not state then
    state = store.load(store.root())
  end
  return state
end

--- 換專案 / 測試用：丟掉快取重載
function M.reload()
  state = nil
  return M.state()
end

local function persist()
  if M.config.auto_save then
    local ok, err = store.save(M.state())
    if not ok then vim.notify("readtrail: 存檔失敗 " .. tostring(err), vim.log.levels.ERROR) end
  end
end

function M.list()
  return M.state().entries
end

---------------------------------------------------------------- extmark 顯示

--- 把某個 buffer 上屬於它的軌跡點重畫（sign 顯示序號，行尾顯示註記）
function M.refresh(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_loaded(buf) then return end
  vim.api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return end
  local st = M.state()
  local rel = relpath(name, st.root)
  local total = vim.api.nvim_buf_line_count(buf)
  for i, e in ipairs(st.entries) do
    if e.file == rel and e.lnum <= total then
      local opts = { id = i, right_gravity = false }
      if M.config.sign.enable then
        opts.sign_text = (i <= 9 and tostring(i) or "*") .. "\u{25b8}"
        opts.sign_hl_group = M.config.sign.hl
      end
      if M.config.virt_note and e.note ~= "" then
        opts.virt_text = { { "  " .. e.note, "Comment" } }
        opts.virt_text_pos = "eol"
      end
      pcall(vim.api.nvim_buf_set_extmark, buf, M.ns, e.lnum - 1, 0, opts)
    end
  end
end

--- 檔案被編輯過的話 extmark 會跟著飄；把飄過的位置寫回 entry
function M.sync(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return end
  local st = M.state()
  local rel = relpath(name, st.root)
  local dirty = false
  for i, e in ipairs(st.entries) do
    if e.file == rel then
      local ok, m = pcall(vim.api.nvim_buf_get_extmark_by_id, buf, M.ns, i, {})
      if ok and m and m[1] and (m[1] + 1) ~= e.lnum then
        e.lnum = m[1] + 1
        dirty = true
      end
    end
  end
  if dirty then persist() end
  return dirty
end

---------------------------------------------------------------- 主要操作

--- 記一個點。opts: { note, tag, file, lnum, col, text }（後面幾個給程式/測試用）
function M.add(opts)
  opts = opts or {}
  local st = M.state()
  local file, lnum, col, text

  if opts.file then
    file = relpath(opts.file, st.root)
    lnum = opts.lnum or 1
    col = opts.col or 1
    text = opts.text
  else
    local buf = vim.api.nvim_get_current_buf()
    local name = vim.api.nvim_buf_get_name(buf)
    if name == "" then
      vim.notify("readtrail: 這個 buffer 沒有檔名，記不了", vim.log.levels.WARN)
      return nil
    end
    local pos = vim.api.nvim_win_get_cursor(0)
    file, lnum, col = relpath(name, st.root), pos[1], pos[2] + 1
    text = vim.api.nvim_buf_get_lines(buf, pos[1] - 1, pos[1], false)[1]
  end

  if not text then
    -- 沒開在 buffer 裡就從磁碟撈那一行
    local ok, lines = pcall(vim.fn.readfile, M.abspath(file), "", lnum)
    text = (ok and lines and lines[lnum]) or ""
  end

  local e = {
    file = file,
    lnum = lnum,
    col = col,
    text = vim.trim(text or ""),
    note = opts.note or "",
    tag = opts.tag or M.config.default_tag,
  }
  table.insert(st.entries, e)
  persist()
  if not opts.file then M.refresh() end
  return #st.entries, e
end

function M.remove(i)
  local st = M.state()
  if not st.entries[i] then return false end
  table.remove(st.entries, i)
  persist()
  M.refresh_all()
  return true
end

function M.set_note(i, note)
  local st = M.state()
  if not st.entries[i] then return false end
  st.entries[i].note = note or ""
  persist()
  M.refresh_all()
  return true
end

function M.set_tag(i, tag)
  local st = M.state()
  if not st.entries[i] then return false end
  st.entries[i].tag = tag or M.config.default_tag
  persist()
  return true
end

--- 在清單裡上下搬（delta = -1 / 1）；軌跡的順序就是你的敘事順序
function M.move(i, delta)
  local st = M.state()
  local j = i + delta
  if not st.entries[i] or not st.entries[j] then return nil end
  st.entries[i], st.entries[j] = st.entries[j], st.entries[i]
  persist()
  M.refresh_all()
  return j
end

function M.clear()
  local st = M.state()
  st.entries = {}
  persist()
  M.refresh_all()
end

function M.refresh_all()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then M.refresh(buf) end
  end
end

--- 跳到第 i 個點（先壓 jumplist，Ctrl-O 回得來）
function M.jump(i)
  local e = M.state().entries[i]
  if not e then
    vim.notify("readtrail: 沒有第 " .. tostring(i) .. " 個點", vim.log.levels.WARN)
    return false
  end
  local path = M.abspath(e.file)
  if vim.fn.filereadable(path) == 0 then
    vim.notify("readtrail: 檔案不見了 " .. path, vim.log.levels.ERROR)
    return false
  end
  vim.cmd("normal! m'")
  vim.cmd.edit(vim.fn.fnameescape(path))
  local last = vim.api.nvim_buf_line_count(0)
  vim.api.nvim_win_set_cursor(0, { math.min(e.lnum, last), math.max(e.col - 1, 0) })
  vim.cmd("normal! zz")
  M.refresh()
  return true
end

--- 游標所在的軌跡點索引（給 ]t / [t 用）
function M.current_index()
  local st = M.state()
  local name = vim.api.nvim_buf_get_name(0)
  if name == "" then return nil end
  local rel = relpath(name, st.root)
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  for i, e in ipairs(st.entries) do
    if e.file == rel and e.lnum == lnum then return i end
  end
  return nil
end

function M.next()
  local st = M.state()
  if #st.entries == 0 then return end
  local i = M.current_index()
  M.jump(i and (i % #st.entries) + 1 or 1)
end

function M.prev()
  local st = M.state()
  if #st.entries == 0 then return end
  local i = M.current_index()
  M.jump(i and ((i - 2) % #st.entries) + 1 or #st.entries)
end

--- 整條軌跡灌進 quickfix：接上讀碼課 Ch12 的 ]q / [q 工作流
function M.to_quickfix(open)
  local st = M.state()
  local items = {}
  for i, e in ipairs(st.entries) do
    items[#items + 1] = {
      filename = M.abspath(e.file),
      lnum = e.lnum,
      col = e.col,
      text = string.format("[%s] %s", e.tag, e.note ~= "" and e.note or e.text),
      nr = i,
    }
  end
  vim.fn.setqflist({}, " ", { title = "readtrail: " .. vim.fn.fnamemodify(st.root, ":t"), items = items })
  if open ~= false then vim.cmd("copen") end
  return #items
end

---------------------------------------------------------------- 入口

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})

  local grp = vim.api.nvim_create_augroup("readtrail", { clear = true })
  vim.api.nvim_create_autocmd({ "BufWinEnter", "BufReadPost" }, {
    group = grp,
    callback = function(ev) M.refresh(ev.buf) end,
  })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = grp,
    callback = function(ev) M.sync(ev.buf) end,
  })

  if M.config.keymaps then
    local map = function(lhs, rhs, desc) vim.keymap.set("n", lhs, rhs, { desc = desc }) end
    map("<leader>ra", function() M.add() end, "readtrail: 記一個點")
    map("<leader>rA", function()
      vim.ui.input({ prompt = "註記: " }, function(note)
        if note then M.add({ note = note }) end
      end)
    end, "readtrail: 記一個點（帶註記）")
    map("<leader>rl", function() require("readtrail.ui").open() end, "readtrail: 清單")
    map("<leader>rq", function() M.to_quickfix() end, "readtrail: 灌 quickfix")
    map("<leader>rx", function() require("readtrail.export").write() end, "readtrail: 匯出筆記")
    map("]t", M.next, "readtrail: 下一個點")
    map("[t", M.prev, "readtrail: 上一個點")
  end

  return M
end

return M
