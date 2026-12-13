-- readtrail.nvim — 讀碼軌跡外化
--
-- 讀陌生 codebase 時，腦子裝不下「我剛剛看過哪些關鍵點、為什麼關鍵」。
-- 這個 plugin 把那條軌跡外化成可持久化、可排序、可匯出成 markdown 筆記的清單。
-- 和 harpoon 的差別：harpoon 是「常用檔快速切換」，readtrail 是「一次攻堅的線索鏈」——
-- 每一筆帶註記與 tag，順序有意義，最後要能變成一篇讀碼筆記交出去。
local store = require("readtrail.store")
local locate = require("readtrail.locate")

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

---------------------------------------------------------------- 核對位置

-- 執行期資訊，不寫進 JSON。key 是 entry 本身，所以排序、刪除都不會對錯人
local ids = setmetatable({}, { __mode = "k" })      -- entry -> extmark id
local stale = setmetatable({}, { __mode = "k" })    -- entry -> true：在目前的檔案裡認不出來
local next_id = 0

local function id_of(e)
  if not ids[e] then
    next_id = next_id + 1
    ids[e] = next_id
  end
  return ids[e]
end

--- 這個點的程式碼已經找不到了（檔案被改過、不見了）
function M.is_stale(e)
  return stale[e] == true
end

--- 拿檔案目前的內容核對一個點，有搬家就更新行號。回傳 entry 有沒有變
--- 認不出來時只標 stale，entry 原封不動：切回原本的分支就會自己恢復
local function verify(e, lines)
  local lnum = locate.find(e, lines)
  stale[e] = lnum == nil or nil
  if not lnum then return false end
  local changed = lnum ~= e.lnum
  e.lnum = lnum
  local hit, total = locate.score(lines, lnum, e.ctx)
  if not e.ctx or (hit < total and hit * 2 >= total) then
    e.ctx = locate.context(lines, lnum)      -- 補上，或跟著周圍的小改動更新
    changed = true
  end
  return changed
end

--- 核對全部的點（清單、quickfix、匯出之前用）。沒開的檔案直接讀磁碟
function M.check()
  if M.config.auto_save then
    local ok, err = store.pull(M.state())      -- 別的 nvim 記的點也要看得到
    if not ok then vim.notify("readtrail: " .. tostring(err), vim.log.levels.ERROR) end
  end
  local dirty, cache = false, {}
  for _, e in ipairs(M.state().entries) do
    local path = M.abspath(e.file)
    if cache[path] == nil then
      local b = vim.fn.bufnr(path)
      if b ~= -1 and vim.api.nvim_buf_is_loaded(b) then
        -- 有未存檔的修改時位置以 extmark 為準，存檔時 sync 會處理
        cache[path] = vim.bo[b].modified and "modified" or vim.api.nvim_buf_get_lines(b, 0, -1, false)
      else
        local ok, lines = pcall(vim.fn.readfile, path)
        cache[path] = vim.fn.filereadable(path) == 1 and ok and lines or false
      end
    end
    local lines = cache[path]
    if not lines then
      stale[e] = true
    elseif type(lines) == "table" and verify(e, lines) then
      dirty = true
    end
  end
  if dirty then persist() end
end

---------------------------------------------------------------- extmark 顯示

--- 這個點在 buffer 裡現在的行號：編輯中以 extmark 為準，它會跟著飄
local function live_lnum(buf, e)
  local ok, m = pcall(vim.api.nvim_buf_get_extmark_by_id, buf, M.ns, id_of(e), {})
  return ok and m[1] and m[1] + 1 or e.lnum
end

--- 把某個 buffer 上屬於它的軌跡點重畫（sign 顯示序號，行尾顯示註記）
function M.refresh(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_loaded(buf) then return end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return end
  local st = M.state()
  local rel = relpath(name, st.root)

  local lines = not vim.bo[buf].modified and vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local dirty, at = false, {}
  for _, e in ipairs(st.entries) do
    if e.file == rel then
      if lines then
        dirty = verify(e, lines) or dirty
        at[e] = e.lnum
      else
        at[e] = live_lnum(buf, e)
      end
    end
  end
  if dirty then persist() end       -- 可能會併進別的 nvim 的點，所以 at 的 key 用 entry 不用索引

  vim.api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  local total = vim.api.nvim_buf_line_count(buf)
  for i, e in ipairs(st.entries) do
    if at[e] and at[e] <= total then
      local lost = M.is_stale(e)
      local opts = { id = id_of(e), right_gravity = false }
      if M.config.sign.enable then
        opts.sign_text = (lost and "?" or i <= 9 and tostring(i) or "*") .. "\u{25b8}"
        opts.sign_hl_group = lost and "DiagnosticSignWarn" or M.config.sign.hl
      end
      local note = e.note .. (lost and "（可能已失效）" or "")
      if M.config.virt_note and note ~= "" then
        opts.virt_text = { { "  " .. note, lost and "WarningMsg" or "Comment" } }
        opts.virt_text_pos = "eol"
      end
      pcall(vim.api.nvim_buf_set_extmark, buf, M.ns, at[e] - 1, 0, opts)
    end
  end
end

--- 檔案被編輯過的話 extmark 會跟著飄；存檔時把飄過的位置與新內容寫回 entry
function M.sync(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then return end
  local st = M.state()
  local rel = relpath(name, st.root)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local dirty = false
  for _, e in ipairs(st.entries) do
    if e.file == rel and not M.is_stale(e) then
      local lnum = live_lnum(buf, e)
      local text = vim.trim(lines[lnum] or "")
      if text ~= e.text then
        -- 那一行搬到別處了就跟過去；就地改寫就接受新內容；被刪掉就留給 refresh 標失效
        local moved = locate.find(e, lines)
        if moved then
          lnum, text = moved, e.text
        elseif not locate.edited_in_place(e, lines, lnum) then
          lnum = nil
        end
      end
      if lnum then
        local ctx = locate.context(lines, lnum)
        if lnum ~= e.lnum or text ~= e.text or not vim.deep_equal(ctx, e.ctx) then
          e.lnum, e.text, e.ctx = lnum, text, ctx
          dirty = true
        end
      end
    end
  end
  if dirty then persist() end
  M.refresh(buf)
  return dirty
end

---------------------------------------------------------------- 主要操作

--- 存檔可能併進別的 nvim 的點，索引要重新找
local function index_of(e)
  for i, x in ipairs(M.state().entries) do
    if x == e then return i end
  end
  return nil
end

--- 記一個點。opts: { note, tag, file, lnum, col, text }（後面幾個給程式/測試用）
function M.add(opts)
  opts = opts or {}
  local st = M.state()
  local file, lnum, col, text, lines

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
    lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end

  if not lines then
    -- 沒開在 buffer 裡就從磁碟撈
    local ok, disk = pcall(vim.fn.readfile, M.abspath(file), "", lnum + 2)
    lines = ok and disk or {}
  end
  text = vim.trim(text or lines[lnum] or "")

  local e = {
    file = file,
    lnum = lnum,
    col = col,
    text = text,
    ctx = vim.trim(lines[lnum] or "") == text and locate.context(lines, lnum) or nil,
    note = opts.note or "",
    tag = opts.tag or M.config.default_tag,
  }
  table.insert(st.entries, e)
  persist()
  if not opts.file then M.refresh() end
  return index_of(e), e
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
  local e = st.entries[i]
  st.entries[i], st.entries[j] = st.entries[j], e
  persist()
  M.refresh_all()
  return index_of(e)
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
  M.refresh()          -- 先核對過才知道該停在哪
  local last = vim.api.nvim_buf_line_count(0)
  vim.api.nvim_win_set_cursor(0, { math.min(live_lnum(0, e), last), math.max(e.col - 1, 0) })
  vim.cmd("normal! zz")
  if M.is_stale(e) then
    vim.notify(string.format("readtrail: 第 %d 個點的程式碼已經變了，停在原本的行號。當時是：%s", i, e.text),
      vim.log.levels.WARN)
  end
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
    if e.file == rel and live_lnum(0, e) == lnum then return i end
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
  M.check()
  local st = M.state()
  local items = {}
  for i, e in ipairs(st.entries) do
    items[#items + 1] = {
      filename = M.abspath(e.file),
      lnum = e.lnum,
      col = e.col,
      text = string.format("[%s] %s%s", e.tag, M.is_stale(e) and "⚠ 可能已失效 " or "", e.note ~= "" and e.note or e.text),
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
