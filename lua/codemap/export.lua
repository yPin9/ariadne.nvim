-- codemap.export — 鳥瞰寫成 markdown（交接文件、讀碼筆記的開頭）
local cm = require("codemap")
local num = function(n) return require("codemap.ui").num(n) end

local M = {}

local function cell(s)
  return (tostring(s):gsub("|", "\\|"))
end

function M.build(map)
  map = map or cm.get(cm.current)
  local out = {}
  local function put(s) out[#out + 1] = s or "" end

  put("# 專案鳥瞰：" .. vim.fn.fnamemodify(map.root, ":t"))
  put()
  local summary = string.format("> %s 檔 · %s 行", num(map.total.files), num(map.total.lines))
  if map.git then
    summary = summary .. string.format(" · %s 個 commit（%s ～ %s）", num(map.git.commits), map.git.first, map.git.last)
  end
  put(summary .. " · 掃描於 " .. os.date("%Y-%m-%d %H:%M", map.scanned_at))
  if map.truncated then put(">\n> ⚠ 檔案太多，只掃了前 " .. num(map.total.files) .. " 個") end
  put()

  if #map.hints > 0 then
    put("## 下一步")
    put()
    for _, h in ipairs(map.hints) do put("- " .. h.text) end
    put()
  end

  put("## 語言")
  put()
  put("| 語言 | 檔 | 行 | 佔比 |")
  put("|---|--:|--:|--:|")
  local total = math.max(map.total.lines, 1)
  for _, l in ipairs(map.langs) do
    put(string.format("| %s | %s | %s | %d%% |", cell(l.name), num(l.files), num(l.lines),
      math.floor(l.lines * 100 / total + 0.5)))
  end
  put()

  put("## 入口點")
  put()
  if #map.entries == 0 then put("_（沒找到：可能是函式庫，或語言不在規則裡）_") end
  for _, e in ipairs(map.entries) do
    put(string.format("- **%s** `%s:%d`%s", e.label, e.file, e.lnum, e.text ~= "" and (" — `" .. e.text .. "`") or ""))
  end
  put()

  put("## 建置與說明")
  put()
  if #map.build == 0 and #map.docs == 0 then put("_（沒找到）_") end
  for _, b in ipairs(map.build) do put(string.format("- %s：`%s`", b.label, b.file)) end
  for _, d in ipairs(map.docs) do put(string.format("- 說明：`%s`", d.file)) end
  put()

  put("## 目錄（前兩層，依行數）")
  put()
  put("| 目錄 | 檔 | 行 | 主要語言 |")
  put("|---|--:|--:|---|")
  local function walk(d, depth)
    if depth > 0 then
      put(string.format("| %s`%s/` | %s | %s | %s |", string.rep("&nbsp;&nbsp;", depth - 1), cell(d.path),
        num(d.files), num(d.lines), d.main_lang or ""))
    end
    if depth < 2 then
      for _, c in ipairs(d.dirs) do walk(c, depth + 1) end
    end
  end
  walk(map.tree, 0)
  if #map.tree.file_list > 0 then
    put(string.format("| `./`（根目錄的檔） | %d | %s | |", #map.tree.file_list,
      num((function() local n = 0 for _, f in ipairs(map.tree.file_list) do n = n + f.lines end return n end)())))
  end
  put()

  if map.git then
    put(string.format("## 最常改的程式碼（近 %d 個 commit）", cm.config.hot_commits))
    put()
    if #map.hot == 0 then put("_（沒有）_") end
    for _, h in ipairs(map.hot) do put(string.format("- %d 次 `%s`", h.count, h.file)) end
    put()
  end

  return out
end

--- 寫到檔案；預設 <root>/.codemap.md
function M.write(path, map)
  map = map or cm.get(cm.current)
  path = path or vim.fs.joinpath(map.root, cm.config.export_file)
  local lines = M.build(map)
  local fd, err = io.open(path, "w")
  if not fd then
    vim.notify("codemap: 寫不了 " .. path .. " (" .. tostring(err) .. ")", vim.log.levels.ERROR)
    return nil
  end
  fd:write(table.concat(lines, "\n"), "\n")
  fd:close()
  return path
end

return M
