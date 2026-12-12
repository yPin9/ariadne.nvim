-- binlens.nvim — 不離開 Neovim 讀 binary
--
-- 逆向的日常是 objdump / readelf / nm / strings 一直來回，外加人腦換算位址與 offset。
-- binlens 把這串工作流搬進 nvim：符號表可搜尋、反組譯可以「跟著 call 走」再退回來、
-- 位址一鍵換算成檔案 offset（配 hexpeek 直接跳到那幾個 byte）。
local tools = require("binlens.tools")
local elf = require("binlens.elf")
local symbols = require("binlens.symbols")
local disasm = require("binlens.disasm")

local M = {}

M.config = {
  objdump_args = { "-C", "-M", "intel", "-w" },   -- 想看 AT&T 語法就拿掉 -M intel
  strings_min = 6,
  window = { split = "botright vsplit", width = 80 },
  keymaps = true,        -- binlens buffer 內的鍵位
}

--- 目前掛上的 binary：{ path, sections, symbols, source }
M.target = nil
M.history = {}

---------------------------------------------------------------- 掛載

function M.attach(path)
  path = path and vim.fn.expand(path) or vim.api.nvim_buf_get_name(0)
  -- hexpeek 的 buffer 名字是 hexpeek://<path>，順手接過來
  path = path:gsub("^hexpeek://", ""):gsub("^hexpeek%-at://0x%x+/", "")
  if path == "" or vim.fn.filereadable(path) == 0 then
    vim.notify("binlens: 讀不到檔案 " .. path, vim.log.levels.ERROR)
    return nil
  end
  if M.target and M.target.path == path then return M.target end

  local secs, serr = elf.sections(path)
  if not secs then
    vim.notify("binlens: " .. tostring(serr), vim.log.levels.ERROR)
    return nil
  end
  local syms, source, nerr = symbols.list(path)
  if not syms then
    vim.notify("binlens: " .. tostring(nerr), vim.log.levels.WARN)
    syms, source = {}, "none"
  end
  M.target = { path = path, sections = secs, symbols = syms, source = source }
  M.history = {}
  return M.target
end

function M.require_target()
  if M.target then return M.target end
  return M.attach(nil)
end

---------------------------------------------------------------- 位址換算

--- 虛擬位址 -> 檔案 offset
function M.file_offset(addr)
  local t = M.require_target()
  if not t then return nil end
  return elf.addr_to_offset(t.sections, addr)
end

--- 開 hexpeek 跳到某個位址對應的位元組（hexpeek 沒裝就只提示）
function M.hex_at(addr)
  local t = M.require_target()
  if not t then return end
  local off, sec = M.file_offset(addr)
  if not off then
    vim.notify(string.format("binlens: 0x%x 不在任何有內容的 section 裡（.bss？）", addr),
      vim.log.levels.WARN)
    return
  end
  local ok, hp = pcall(require, "hexpeek")
  if not ok then
    vim.notify(string.format("binlens: 0x%x -> 檔案 offset 0x%x（%s）；裝 hexpeek.nvim 可以直接跳過去",
      addr, off, sec and sec.name or "?"))
    return
  end
  hp.open(t.path)
  hp.goto_offset(off)
end

---------------------------------------------------------------- 檢視

function M.symbols_view(pattern)
  local t = M.require_target()
  if not t then return end
  local list = symbols.filter(t.symbols, pattern)
  local header = string.format("%s  ·  %d/%d symbols (%s)  ·  <CR> 反組譯 · x hex · f 過濾 · q 關",
    vim.fn.fnamemodify(t.path, ":t"), #list, #t.symbols,
    t.source == "dynamic" and "動態符號：這個檔 strip 過" or t.source)
  local ui = require("binlens.ui")
  return ui.open("symbols", header, symbols.lines(list), { list = list, filetype = "binlens" })
end

--- what 可以是符號名字或位址（number）
function M.disasm_view(what, push_history)
  local t = M.require_target()
  if not t then return end

  -- 先把 what 解析成 { name, addr, size }
  local sym
  if type(what) == "number" then
    sym = symbols.by_addr(symbols.functions(t.symbols), what)
  else
    sym = symbols.by_name(t.symbols, what)
  end

  local title, lines, err
  if type(what) == "string" then
    title = what
    lines, err = disasm.of_symbol(t.path, what, M.config.objdump_args)
  end

  -- strip 過的檔案：objdump --disassemble=<name> 認的是 symtab，
  -- 名字只存在 .dynsym 時它會吐一個空殼。這時改用位址範圍硬切。
  if (not lines or #disasm.parse(lines) == 0) and sym then
    local from = sym.addr
    local to = from + ((sym.size and sym.size > 0) and sym.size or 128)
    lines, err = disasm.of_range(t.path, from, to, M.config.objdump_args)
    title = string.format("%s  (0x%x, 用位址範圍反組譯)", sym.name, from)
  elseif not lines and type(what) == "number" then
    title = string.format("0x%x .. 0x%x", what, what + 128)
    lines, err = disasm.of_range(t.path, what, what + 128, M.config.objdump_args)
  end

  if not lines then
    vim.notify("binlens: " .. tostring(err), vim.log.levels.ERROR)
    return
  end
  if #disasm.parse(lines) == 0 then
    vim.notify("binlens: 反組譯不出東西（符號不存在？或它不在 .text？）", vim.log.levels.WARN)
    return
  end

  if push_history ~= false and M.current_view then
    table.insert(M.history, M.current_view)
  end
  M.current_view = { kind = "disasm", what = what }

  local header = string.format("%s  ·  %s  ·  <CR> 跟著 call 走 · <BS> 退回 · x hex · q 關",
    vim.fn.fnamemodify(t.path, ":t"), title)
  return require("binlens.ui").open("disasm", header, lines, { filetype = "asm" })
end

function M.back()
  local prev = table.remove(M.history)
  if not prev then
    vim.notify("binlens: 沒有可以退回的地方")
    return
  end
  M.current_view = nil
  M.disasm_view(prev.what, false)
end

function M.sections_view()
  local t = M.require_target()
  if not t then return end
  return require("binlens.ui").open("sections",
    vim.fn.fnamemodify(t.path, ":t") .. "  ·  section 表  ·  x 跳到該 section 的 hex · q 關",
    elf.section_lines(t.sections), { filetype = "binlens" })
end

function M.header_view()
  local t = M.require_target()
  if not t then return end
  local h, err = elf.header(t.path)
  if not h then
    vim.notify("binlens: " .. tostring(err), vim.log.levels.ERROR)
    return
  end
  local keys = vim.tbl_keys(h)
  table.sort(keys)
  local lines = {}
  for _, k in ipairs(keys) do lines[#lines + 1] = string.format("%-32s %s", k, h[k]) end
  return require("binlens.ui").open("header",
    vim.fn.fnamemodify(t.path, ":t") .. "  ·  ELF header  ·  q 關", lines, { filetype = "binlens" })
end

--- quickfix 只顯示 text：檔名是 binlens://asm/… 之類的內部名稱，印出來只會把畫面塞滿
local function qf_text(info)
  local items = vim.fn.getqflist({ id = info.id, items = 1 }).items
  local out = {}
  for i = info.start_idx, info.end_idx do out[#out + 1] = items[i].text end
  return out
end

--- strings -t x 灌進 quickfix；text 帶檔案 offset，跳過去是那個字串的 hex
function M.strings_qf(minlen)
  local t = M.require_target()
  if not t then return 0 end
  local lines, err = tools.run("strings", { "-t", "x", "-n", tostring(minlen or M.config.strings_min), t.path })
  if not lines then
    vim.notify("binlens: " .. tostring(err), vim.log.levels.ERROR)
    return 0
  end
  local has_hex, hp = pcall(require, "hexpeek")
  local items = {}
  for _, l in ipairs(lines) do
    local off, s = l:match("^%s*(%x+)%s(.*)$")
    if off then
      local o = tonumber(off, 16)
      local addr = elf.offset_to_addr(t.sections, o)
      local item = has_hex and hp.qf_pos(t.path, o) or { filename = t.path, lnum = 1 }
      item.text = string.format("0x%08x%s  %s", o, addr and string.format(" (va 0x%x)", addr) or "", s)
      items[#items + 1] = item
    end
  end
  vim.fn.setqflist({}, " ", {
    title = "binlens strings: " .. vim.fn.fnamemodify(t.path, ":t"),
    items = items,
    quickfixtextfunc = qf_text,
  })
  return #items
end

local XREF_CONTEXT = 20      -- 沒有符號範圍可用時，命中點前面帶幾條指令

--- 交叉參照：誰 call 了這個位址（掃整個 .text 的反組譯）
--- 每筆的 range = { from, to } 是跳過去時要反組譯的範圍
function M.xrefs(addr)
  local t = M.require_target()
  if not t then return {} end
  local lines, err = tools.run("objdump", vim.list_extend({ "-d" },
    vim.list_extend(vim.deepcopy(M.config.objdump_args), { t.path })))
  if not lines then
    vim.notify("binlens: " .. tostring(err), vim.log.levels.ERROR)
    return {}
  end
  local out = {}
  local funcs = symbols.functions(t.symbols)
  local insns = disasm.parse(lines)
  for i, item in ipairs(insns) do
    if item.target and item.target.addr == addr then
      local from = symbols.by_addr(funcs, item.addr)
      local range
      if from and from.size and from.size > 0 then
        range = { from.addr, from.addr + from.size }
      else
        -- 起點一定要落在指令邊界上，不然 x86 會整段解錯，所以從掃過的指令裡挑
        range = { insns[math.max(1, i - XREF_CONTEXT)].addr, item.addr + 128 }
      end
      out[#out + 1] = {
        addr = item.addr, text = item.text, from = from and from.name or "?", range = range,
      }
    end
  end
  return out
end

--- 每筆指到 binlens://asm/<from>-<to>/<path>，跳過去時才反組譯（見 ui.load_asm），
--- 再用 pattern 停在那條指令上。<CR>、]q、:cnext 走的都是 nvim 原生的 quickfix 跳轉。
function M.xrefs_qf(addr)
  local hits = M.xrefs(addr)
  local items = {}
  for _, h in ipairs(hits) do
    items[#items + 1] = {
      filename = string.format("binlens://asm/0x%x-0x%x/%s", h.range[1], h.range[2],
        vim.fn.fnamemodify(M.target.path, ":p")),
      pattern = string.format([[^\s*0*%x:\t]], h.addr),
      text = string.format("0x%x  在 %s：%s", h.addr, h.from, h.text),
    }
  end
  vim.fn.setqflist({}, " ", {
    title = string.format("binlens xrefs 0x%x", addr),
    items = items,
    quickfixtextfunc = qf_text,
  })
  return #items
end

vim.api.nvim_create_autocmd("BufReadCmd", {
  group = vim.api.nvim_create_augroup("binlens_asm", { clear = true }),
  pattern = "binlens://asm/*",
  nested = true,      -- 讓 filetype=asm 觸發得了 FileType
  callback = function(ev) require("binlens.ui").load_asm(ev.buf) end,
})

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  if opts and opts.tools then
    for k, v in pairs(opts.tools) do tools.names[k] = v end
  end
  return M
end

return M
