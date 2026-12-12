-- callchain.export — 把整棵 call 樹寫成 markdown
local cc = require("callchain")
local tree = require("callchain.tree")

local M = {}

function M.build(root)
  root = root or cc.tree
  if not root then return { "_（沒有樹）_" } end

  local dir_label = root.direction == "incoming" and "誰呼叫它（incoming）" or "它呼叫誰（outgoing）"
  local out = {}
  local function put(s) out[#out + 1] = s end

  put("# call chain：" .. root.name)
  put("")
  put(string.format("> 方向：%s · %s · 產生於 %s", dir_label,
    string.format("`%s:%d`", vim.fn.fnamemodify(root.def.file, ":."), root.def.lnum),
    os.date("%Y-%m-%d %H:%M")))
  put("")

  tree.walk(root, function(n, depth)
    local t = tree.target(n)
    local mark = tree.is_ref(n) and " _(不是呼叫，是引用)_" or n.recursive and " _(遞迴，停在這)_" or ""
    if n.truncated then mark = mark .. " _(超過節點上限，未展開完)_" end
    if n.error then mark = mark .. " _(錯誤：" .. n.error .. ")_" end
    put(string.format("%s- `%s` — %s:%d%s",
      string.rep("  ", depth), tree.label(n), vim.fn.fnamemodify(t.file, ":."), t.lnum, mark))
  end)

  put("")
  return out
end

--- 寫檔；預設 cwd/.callchain.md
function M.write(path, root)
  root = root or cc.tree
  if not root then
    vim.notify("callchain: 還沒有樹可以匯出", vim.log.levels.WARN)
    return nil
  end
  path = path or vim.fs.joinpath(vim.fn.getcwd(), cc.config.export_file)
  local fd, err = io.open(path, "w")
  if not fd then
    vim.notify("callchain: 寫不了 " .. path .. " (" .. tostring(err) .. ")", vim.log.levels.ERROR)
    return nil
  end
  fd:write(table.concat(M.build(root), "\n"), "\n")
  fd:close()
  return path
end

return M
