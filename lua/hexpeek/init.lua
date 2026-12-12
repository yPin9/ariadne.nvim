-- hexpeek.nvim — 在 Neovim 裡讀二進位檔
--
-- 為什麼不是 `:%!xxd`：xxd 把整個檔案灌進 buffer（幾百 MB 直接卡死），
-- 而且轉完就只是一堆文字——沒有 offset 對應、沒有型別解讀、沒有 pattern 搜尋。
-- hexpeek 分頁讀檔（只載入你在看的那一頁）、游標所在位元組即時多型別解讀、
-- 支援 ?? 萬用的 signature 搜尋，以及帶備份的 patch。
local B = require("hexpeek.bytes")
local dump = require("hexpeek.dump")
local magic = require("hexpeek.magic")

local M = {}

M.config = {
  page_size = 4096,          -- 一頁載入幾個位元組
  width = 16,                -- 一行幾個位元組
  group = 8,                 -- 每幾個位元組空一格
  auto = false,              -- true = 打開二進位檔時自動切 hex 檢視
  backup_on_patch = true,    -- patch 前先備份成 <file>.bak
  keymaps = true,            -- hex buffer 內的鍵位（不是全域鍵位）
}

--- bufnr -> { path, size, base, pattern, matches }
M.states = {}

function M.state(buf)
  return M.states[buf or vim.api.nvim_get_current_buf()]
end

function M.dump_opts()
  return { width = M.config.width, group = M.config.group }
end

---------------------------------------------------------------- 頁面

local function page_base(offset)
  local per_page = M.config.page_size
  return math.floor(offset / per_page) * per_page
end

--- 產生 base 這一頁的畫面行
function M.page_lines(st, base)
  base = base or st.base
  local data = B.read(st.path, base, M.config.page_size) or ""
  return dump.lines(base, data, M.dump_opts()), data
end

--- 目前游標對應的檔案 offset
function M.cursor_offset(win)
  win = win or 0
  local buf = vim.api.nvim_win_get_buf(win)
  local st = M.states[buf]
  if not st then return nil end
  local pos = vim.api.nvim_win_get_cursor(win)
  return dump.offset_at(st.base, pos[1] - 1, pos[2], M.dump_opts())
end

---------------------------------------------------------------- 開檔

--- 開一個 hex 檢視 buffer。path 省略時用目前 buffer 的檔案。
function M.open(path)
  path = path and vim.fn.expand(path) or vim.api.nvim_buf_get_name(0)
  if path == "" then
    vim.notify("hexpeek: 沒有檔案可以看", vim.log.levels.WARN)
    return nil
  end
  local size = B.size(path)
  if not size then
    vim.notify("hexpeek: 讀不到 " .. path, vim.log.levels.ERROR)
    return nil
  end
  local st = { path = path, size = size, base = 0, info = magic.detect(path) }
  return require("hexpeek.ui").open(st)
end

--- 跳到某個 offset（會自動換頁）
function M.goto_offset(offset, buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local st = M.states[buf]
  if not st then return false end
  if offset < 0 or offset >= st.size then
    vim.notify(string.format("hexpeek: offset 0x%x 超出檔案（size = 0x%x）", offset, st.size),
      vim.log.levels.WARN)
    return false
  end
  local base = page_base(offset)
  local ui = require("hexpeek.ui")
  if base ~= st.base and st.fixed then
    -- quickfix 的位置是照這一頁算的，不能在原地換頁，改開一般的 hex 檢視
    local nbuf = M.open(st.path)
    if not nbuf then return false end
    local nst = M.states[nbuf]
    nst.pattern, nst.pattern_spec = st.pattern, st.pattern_spec
    buf, st = nbuf, nst
  end
  if base ~= st.base then
    st.base = base
    ui.render(buf)
  end
  local row, col = dump.pos_of_offset(st.base, offset, M.dump_opts())
  local win = vim.fn.bufwinid(buf)
  if win ~= -1 then
    pcall(vim.api.nvim_win_set_cursor, win, { row + 1, col })
  end
  return true
end

function M.page(delta, buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local st = M.states[buf]
  if not st then return end
  local target = st.base + delta * M.config.page_size
  if target < 0 then target = 0 end
  if target >= st.size then target = page_base(st.size - 1) end
  M.goto_offset(target, buf)
end

---------------------------------------------------------------- 搜尋

--- spec 例子： "7f 45 4c 46" / "e8 ?? ?? ?? ??" / '"/bin/sh"'
function M.find(spec, buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local st = M.states[buf]
  if not st then return nil end
  local pat, err = B.parse_pattern(spec)
  if not pat then
    vim.notify("hexpeek: " .. err, vim.log.levels.ERROR)
    return nil
  end
  st.pattern = pat
  st.pattern_spec = spec
  local from = (M.cursor_offset() or st.base) + 1
  local hit = B.find(st.path, pat, from)
  if not hit then
    hit = B.find(st.path, pat, 0)   -- 繞回檔頭
    if hit then vim.notify("hexpeek: 找到檔尾，從頭繼續") end
  end
  if not hit then
    vim.notify("hexpeek: 找不到 " .. spec, vim.log.levels.WARN)
    return nil
  end
  M.goto_offset(hit, buf)
  return hit
end

function M.find_next(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local st = M.states[buf]
  if not (st and st.pattern) then
    vim.notify("hexpeek: 還沒有搜尋過（用 :HexFind）", vim.log.levels.WARN)
    return nil
  end
  local from = (M.cursor_offset() or st.base) + 1
  local hit = B.find(st.path, st.pattern, from) or B.find(st.path, st.pattern, 0)
  if hit then M.goto_offset(hit, buf) end
  return hit
end

--- offset 對應的 quickfix 位置。每一頁一個 buffer（hexpeek-at://0x<頁首>/<path>），
--- 跳過去時才由 BufReadCmd 讀檔（見 ui.load_page）。binlens 的 strings 也用這個。
--- 用 pattern 不用 lnum：載入時填內容算是「插入行」，nvim 會跟著把 quickfix 的 lnum 往後推。
function M.qf_pos(path, offset)
  local base = page_base(offset)
  local row, col = dump.pos_of_offset(base, offset, M.dump_opts())
  return {
    filename = string.format("hexpeek-at://0x%x/%s", base, vim.fn.fnamemodify(path, ":p")),
    pattern = string.format([[^%08x .*\zs\%%%dc.]], base + row * M.config.width, col + 1),
  }
end

--- quickfix 只顯示 text（裡面已經有真正的 offset），不印內部檔名
function M.qf_text(info)
  local items = vim.fn.getqflist({ id = info.id, items = 1 }).items
  local out = {}
  for i = info.start_idx, info.end_idx do out[#out + 1] = items[i].text end
  return out
end

vim.api.nvim_create_autocmd("BufReadCmd", {
  group = vim.api.nvim_create_augroup("hexpeek_at", { clear = true }),
  pattern = "hexpeek-at://*",
  nested = true,      -- 讓 filetype=hexpeek 觸發得了 FileType
  callback = function(ev) require("hexpeek.ui").load_page(ev.buf) end,
})

--- 所有命中灌進 quickfix
function M.find_all_qf(spec, buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local st = M.states[buf]
  if not st then return 0 end
  local pat, err = B.parse_pattern(spec)
  if not pat then
    vim.notify("hexpeek: " .. err, vim.log.levels.ERROR)
    return 0
  end
  local hits = B.find_all(st.path, pat)
  local items = {}
  for _, off in ipairs(hits) do
    local ctx = B.read(st.path, off, math.min(#pat + 4, 16)) or ""
    local hex = {}
    for i = 1, #ctx do hex[i] = string.format("%02x", ctx:byte(i)) end
    local item = M.qf_pos(st.path, off)
    item.text = string.format("0x%08x  %s", off, table.concat(hex, " "))
    items[#items + 1] = item
  end
  vim.fn.setqflist({}, " ", { title = "hexpeek: " .. spec, items = items, quickfixtextfunc = M.qf_text })
  return #items
end

---------------------------------------------------------------- patch

--- 把 offset 的位元組改掉（預設先備份）。回頭記得 :HexReload。
function M.patch(offset, spec, buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local st = M.states[buf]
  if not st then return nil end
  local pat, err = B.parse_pattern(spec)
  if not pat then
    vim.notify("hexpeek: " .. err, vim.log.levels.ERROR)
    return nil
  end
  local before = B.read(st.path, offset, #pat)
  local res, perr = B.patch(st.path, offset, pat, { backup = M.config.backup_on_patch })
  if not res then
    vim.notify("hexpeek: patch 失敗 " .. tostring(perr), vim.log.levels.ERROR)
    return nil
  end
  local old = {}
  for i = 1, #(before or "") do old[i] = string.format("%02x", before:byte(i)) end
  vim.notify(string.format("hexpeek: 0x%x 已改（原本 %s）%s", offset, table.concat(old, " "),
    res.backup and ("，備份 " .. res.backup) or ""))
  st.size = B.size(st.path) or st.size
  require("hexpeek.ui").render(buf)
  return res
end

function M.reload(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local st = M.states[buf]
  if not st then return end
  st.size = B.size(st.path) or st.size
  st.info = magic.detect(st.path)
  require("hexpeek.ui").render(buf)
end

---------------------------------------------------------------- 檔案資訊

function M.info_lines(st)
  st = st or M.state()
  if not st then return {} end
  local out = {
    "檔案    " .. st.path,
    string.format("大小    %d bytes  (0x%x)", st.size, st.size),
    "格式    " .. (st.info and st.info.desc or "?"),
  }
  if st.info and st.info.elf then
    local e = st.info.elf
    out[#out + 1] = "ELF     " .. e.class .. " · " .. e.endian
    out[#out + 1] = "型別    " .. e.type
    out[#out + 1] = "架構    " .. e.machine
    out[#out + 1] = "entry   " .. e.entry
  end
  return out
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  if M.config.auto then
    vim.api.nvim_create_autocmd("BufReadPost", {
      group = vim.api.nvim_create_augroup("hexpeek_auto", { clear = true }),
      callback = function(ev)
        local name = vim.api.nvim_buf_get_name(ev.buf)
        if name ~= "" and not M.states[ev.buf] and B.looks_binary(name) then
          vim.schedule(function() M.open(name) end)
        end
      end,
    })
  end
  return M
end

return M
