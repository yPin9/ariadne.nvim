-- binlens.tools — 呼叫外部 binutils，統一錯誤處理
local M = {}

M.names = { objdump = "objdump", readelf = "readelf", nm = "nm", strings = "strings" }

local have_cache = {}

function M.have(tool)
  local exe = M.names[tool] or tool
  if have_cache[exe] == nil then
    have_cache[exe] = vim.fn.executable(exe) == 1
  end
  return have_cache[exe]
end

--- 同步跑一個工具。回傳 lines（stdout 逐行），失敗回 nil, err
function M.run(tool, args, opts)
  opts = opts or {}
  local exe = M.names[tool] or tool
  if not M.have(exe) then
    return nil, exe .. " 不在 PATH 裡（Ubuntu: apt install binutils）"
  end
  local cmd = { exe }
  vim.list_extend(cmd, args)
  local res = vim.system(cmd, { text = true }):wait(opts.timeout or 60000)
  if res.code ~= 0 and (res.stdout == nil or res.stdout == "") then
    return nil, string.format("%s 失敗 (exit %d): %s", exe, res.code, vim.trim(res.stderr or ""))
  end
  local lines = vim.split(res.stdout or "", "\n", { trimempty = false })
  if lines[#lines] == "" then table.remove(lines) end
  return lines, nil, res
end

return M
