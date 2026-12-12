-- 極簡測試框架：不依賴 plenary，nvim -l 直接跑
local T = { pass = 0, fail = 0, name = "?" }

local function loc()
  local info = debug.getinfo(3, "Sl")
  return string.format("%s:%d", (info.short_src or "?"):match("[^/\\]+$"), info.currentline or 0)
end

function T.ok(cond, msg)
  if cond then
    T.pass = T.pass + 1
    print(string.format("  ok   %s", msg))
  else
    T.fail = T.fail + 1
    print(string.format("  FAIL %s   (%s)", msg, loc()))
  end
end

function T.eq(got, want, msg)
  local same = vim.deep_equal(got, want)
  if same then
    T.pass = T.pass + 1
    print(string.format("  ok   %s", msg))
  else
    T.fail = T.fail + 1
    print(string.format("  FAIL %s   (%s)", msg, loc()))
    print("       got  = " .. vim.inspect(got))
    print("       want = " .. vim.inspect(want))
  end
end

function T.match(got, pat, msg)
  local s = type(got) == "table" and table.concat(got, "\n") or tostring(got)
  T.ok(s:find(pat) ~= nil, msg)
end

function T.start(name)
  T.name = name
  print("== " .. name .. " ==")
end

function T.finish()
  print(string.format("-- %s: %d passed, %d failed", T.name, T.pass, T.fail))
  if T.fail > 0 then os.exit(1) end
  os.exit(0)
end

--- 建一個假專案（含 .git，讓 store.root() 認得），回傳路徑
function T.tmp_project(name)
  local dir = vim.fs.joinpath(vim.uv.os_tmpdir(), name .. "-" .. tostring(vim.uv.os_getpid()))
  vim.fn.delete(dir, "rf")
  vim.fn.mkdir(vim.fs.joinpath(dir, ".git"), "p")
  return vim.uv.fs_realpath(dir)   -- macOS 的 /var 是 /private/var 的 symlink
end

function T.write_file(path, lines)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(lines, path)
  return path
end

function T.read_file(path)
  return vim.fn.readfile(path)
end

return T
