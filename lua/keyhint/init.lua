-- keyhint.nvim — 把鍵位提示放進畫面，不要放進腦袋
--
-- 三件事：
--   1. 按下前綴鍵（<leader> / g / ] / [ / z）停頓一下，底部彈出「接下來能按什麼」
--   2. 任何視窗按 g?，跳出「這個視窗現在能按什麼」
--   3. <leader>? 打開可搜尋、可執行的指令面板（含 gdb/objdump/r2 那些終端指令）
--
-- 所有內容來自同一份登錄表（registry），所以畫面上寫的和實際按下去的行為不會不一致。
local registry = require("keyhint.registry")
local defaults = require("keyhint.defaults")
local popup = require("keyhint.popup")

local M = {}

M.config = {
  builtin = true,                 -- 載入內建登錄內容
  spec = nil,                     -- 你自己要加的項目（list，格式同 defaults.spec）
  prefixes = { "<leader>", "g", "]", "[", "z" },
  apply_keymaps = true,           -- 把有 cmd/fn 的項目真的綁成鍵位
  help_key = "g?",                -- 情境說明；false = 不綁
  timeoutlen = nil,               -- 給數字的話會設 vim.o.timeoutlen（提示跳出來的延遲）
  border = "rounded",
  max_height = 14,
  icons = { group = "\u{25b8}", action = " " },
}

M.registry = registry
M.popup = popup
M._applied = {}

local function popup_cfg()
  return { border = M.config.border, max_height = M.config.max_height, icons = M.config.icons }
end

---------------------------------------------------------------- 綁鍵

local function modes_of(e)
  local m = e.mode or "n"
  return type(m) == "table" and m or { m }
end

--- 把登錄表裡有 cmd/fn 的項目綁上去。
--- 已經被別人綁走的鍵（含 nvim 0.11+ 的內建預設鍵位）不動它，
--- 但會把提示改成「實際會發生的事」——提示寧可醜，也不能騙人。
function M.apply_keymaps()
  local skipped = {}
  for _, e in ipairs(registry.entries) do
    if not e.group and not e.doc_only and (e.cmd or e.fn) then
      if registry.enabled(e) then
        for _, mode in ipairs(modes_of(e)) do
          local existing = vim.fn.maparg(e.lhs, mode, false, true)
          local taken = type(existing) == "table" and existing.lhs ~= nil
          if not taken or M._applied[mode .. e.lhs] then
            vim.keymap.set(mode, e.lhs, function() popup.execute(e) end, { desc = e.desc, silent = true })
            M._applied[mode .. e.lhs] = true
            e.shadowed_desc = nil
          else
            skipped[#skipped + 1] = e.lhs
            local real = existing.desc
            if not real or real == "" then real = existing.rhs or "既有鍵位" end
            e.shadowed_desc = string.format("%s ← 這個鍵已經是「%s」", e.desc or "", real)
          end
        end
      end
    end
  end
  return skipped
end

--- 前綴鍵：打得快不會觸發，停頓超過 timeoutlen 才跳提示
function M.install_prefixes()
  for _, p in ipairs(M.config.prefixes) do
    if registry.count_under({ p }) > 0 then
      local modes = p:lower() == "<leader>" and { "n", "x" } or { "n" }
      for _, mode in ipairs(modes) do
        vim.keymap.set(mode, p, function()
          popup.run({ p }, popup_cfg())
        end, { desc = "keyhint: " .. p .. " 提示", silent = true })
      end
    end
  end
end

---------------------------------------------------------------- API

--- 補自己的項目（格式同 defaults.spec）
function M.add(spec)
  registry.add(spec)
  if M.config.apply_keymaps then M.apply_keymaps() end
  M.install_prefixes()
  return registry.entries
end

function M.show(prefix)
  popup.run({ prefix or "<leader>" }, popup_cfg())
end

function M.help(buf)
  return require("keyhint.help").open(buf)
end

function M.palette()
  return require("keyhint.palette").open()
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})

  registry.reset()
  if M.config.builtin then registry.add(defaults.spec) end
  -- ariadne.navigation 在 LSP 掛上時綁的 gd / grr / <leader>vd …：從同一份定義長出提示
  local nav = package.loaded["ariadne.navigation"]
  if M.config.builtin and nav and nav.configured then nav.register(registry) end
  if M.config.spec then registry.add(M.config.spec) end

  if M.config.timeoutlen then
    vim.o.timeout = true
    vim.o.timeoutlen = M.config.timeoutlen
  end

  local skipped = M.config.apply_keymaps and M.apply_keymaps() or {}
  M.install_prefixes()

  if M.config.help_key then
    vim.keymap.set("n", M.config.help_key, function() M.help() end,
      { desc = "keyhint: 這個視窗能按什麼", silent = true })
  end

  if #skipped > 0 then
    vim.schedule(function()
      vim.notify("keyhint: 這些鍵已經有人綁了，保留原設定：" .. table.concat(skipped, " "),
        vim.log.levels.DEBUG)
    end)
  end
  return M
end

return M
