-- keyhint.help — g?：這個視窗現在能按什麼
local registry = require("keyhint.registry")
local defaults = require("keyhint.defaults")

local M = {}

M.win = nil
M.buf = nil

--- filetype -> 這是什麼視窗（自刻外掛的視窗都在這）
M.window_kinds = {
  codemap = "codemap 專案鳥瞰",
  readtrail = "readtrail 軌跡清單",
  callchain = "callchain 呼叫鏈側欄",
  hexpeek = "hexpeek hex 檢視",
  binlens = "binlens 結果視窗",
  asm = "反組譯（binlens）",
  qf = "quickfix / location list",
  markdown = "markdown（速查表也是這個）",
  keyhint = "keyhint 提示視窗",
  help = "nvim 說明文件",
}

--- 幾個內建視窗的鍵位（nvim 沒有 desc 可以撈的那些）
M.builtin_hints = {
  qf = {
    { keys = "<CR>", desc = "跳到這一筆" },
    { keys = "]q / [q", desc = "下一筆 / 上一筆（在程式碼視窗也能按）" },
    { keys = ":cdo {命令}", desc = "對每一筆執行命令" },
    { keys = ":colder / :cnewer", desc = "上一份 / 下一份 quickfix 清單" },
  },
  help = {
    { keys = "Ctrl-]", desc = "跳到標籤" },
    { keys = "Ctrl-o", desc = "跳回來" },
  },
}

--- 目前 buffer 的 buffer-local 鍵位（只列有寫 desc 的，rhs 是程式碼看了也沒用）
function M.buffer_maps(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local out = {}
  for _, mode in ipairs({ "n", "x" }) do
    for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
      if m.desc and m.desc ~= "" then
        out[#out + 1] = { keys = m.lhs, desc = m.desc, mode = mode }
      end
    end
  end
  table.sort(out, function(a, b) return a.keys < b.keys end)
  return out
end

--- 組出這個視窗的說明結構
function M.context(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local ft = vim.bo[buf].filetype
  local sections = {}

  -- LSP 導航（ariadne.navigation）：只列這個 buffer 現在真的按得到的
  local nav_items, nav_desc = {}, {}
  local nav = package.loaded["ariadne.navigation"]
  if nav and nav.configured then
    for _, a in ipairs(nav.actions) do
      if nav.available(buf, a.name) then
        nav_items[#nav_items + 1] = { keys = nav.lhs(a.name), desc = a.desc }
        nav_desc[a.desc] = true
      end
    end
  end

  local local_items = vim.tbl_filter(function(it) return not nav_desc[it.desc] end, M.buffer_maps(buf))
  vim.list_extend(local_items, M.builtin_hints[ft] or {})
  if #local_items > 0 then
    sections[#sections + 1] = { title = "這個視窗專屬", items = local_items }
  end
  if #nav_items > 0 then
    sections[#sections + 1] = { title = "LSP 導航（Ctrl-o 跳回來）", items = nav_items }
  end

  -- 全域前綴：每個前綴列一行，說明底下有幾個動作
  local prefixes = {}
  for _, p in ipairs(registry.prefixes()) do
    local node = registry.get(p)
    local n = registry.count_under({ p })
    prefixes[#prefixes + 1] = {
      keys = p == "<leader>" and "<leader>…" or (p .. "…"),
      desc = string.format("%s（%d 個動作，按下去會跳提示）", node and node.desc or "前綴", n),
    }
  end
  if #prefixes > 0 then
    sections[#sections + 1] = { title = "前綴（按了會自己跳提示）", items = prefixes }
  end

  for _, g in ipairs(defaults.hints) do
    sections[#sections + 1] = { title = g.group, items = g.items }
  end

  return {
    title = M.window_kinds[ft] or (ft ~= "" and (ft .. " 檔案") or "一般 buffer（沒有 filetype）"),
    sections = sections,
  }
end

--- 用顯示寬度補空白：中文一個字佔兩格，%-18s 那種按 byte 算的會歪掉
local function pad(s, width)
  local n = width - vim.fn.strdisplaywidth(s)
  return s .. string.rep(" ", math.max(n, 1))
end

function M.lines(buf)
  local ctx = M.context(buf)
  local out = { " 這裡是：" .. ctx.title, "" }
  for _, sec in ipairs(ctx.sections) do
    out[#out + 1] = " " .. sec.title
    for _, it in ipairs(sec.items) do
      out[#out + 1] = "   " .. pad(it.keys, 20) .. it.desc
    end
    out[#out + 1] = ""
  end
  out[#out + 1] = " <leader>? 打開可搜尋、可執行的指令面板"
  return out
end

function M.close()
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_win_close(M.win, true)
  end
  M.win, M.buf = nil, nil
end

function M.open(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local lines = M.lines(buf)
  local width = 0
  for _, l in ipairs(lines) do width = math.max(width, vim.fn.strdisplaywidth(l)) end
  width = math.min(width + 2, vim.o.columns - 4)
  local height = math.min(#lines, vim.o.lines - 6)

  M.buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(M.buf, 0, -1, false, lines)
  vim.bo[M.buf].modifiable = false
  vim.bo[M.buf].filetype = "keyhint-help"

  M.win = vim.api.nvim_open_win(M.buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    border = "rounded",
    title = " 這個視窗能按什麼 ",
    title_pos = "center",
    footer = " q 關 · <leader>? 指令面板 ",
    footer_pos = "center",
  })
  vim.wo[M.win].cursorline = true

  -- 段落標題上色
  local ns = vim.api.nvim_create_namespace("keyhint_help")
  for i, l in ipairs(lines) do
    if l:match("^ %S") and not l:match("^   ") then
      vim.api.nvim_buf_set_extmark(M.buf, ns, i - 1, 0, { end_col = #l, hl_group = "Title" })
    else
      local s, e = l:find("^   %S[^%s]*")
      if s then
        vim.api.nvim_buf_set_extmark(M.buf, ns, i - 1, 3, { end_col = e, hl_group = "Number" })
      end
    end
  end

  vim.keymap.set("n", "q", M.close, { buffer = M.buf, nowait = true })
  vim.keymap.set("n", "<Esc>", M.close, { buffer = M.buf, nowait = true })
  return M.win, M.buf
end

return M
