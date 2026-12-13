-- readtrail.store — 每個專案一份 JSON 軌跡，存在 stdpath('data')/readtrail/
local M = {}

local root_cache = {}

local function data_dir()
  local dir = vim.fs.joinpath(vim.fn.stdpath("data"), "readtrail")
  vim.fn.mkdir(dir, "p")
  return dir
end

--- 專案根目錄：往上找 .git，找不到就用 cwd
function M.root()
  local cwd = vim.fs.normalize(vim.fn.getcwd())
  if root_cache[cwd] then return root_cache[cwd] end
  local r = cwd
  local git = vim.fs.find(".git", { path = cwd, upward = true })[1]
  if git then r = vim.fs.normalize(vim.fs.dirname(git)) end
  root_cache[cwd] = r
  return r
end

--- 該專案的軌跡檔路徑（名字可讀 + hash 防撞）
function M.path_for(root)
  local name = vim.fn.fnamemodify(root, ":t")
  if name == "" then name = "root" end
  name = name:gsub("[^%w%-_.]", "_")
  return vim.fs.joinpath(data_dir(), name .. "-" .. vim.fn.sha256(root):sub(1, 12) .. ".json")
end

---------------------------------------------------------------- 讀

local counter = 0
function M.new_id()
  counter = counter + 1
  return vim.fn.sha256(table.concat({ vim.uv.hrtime(), vim.uv.os_getpid(), counter }, ":")):sub(1, 12)
end

--- 舊版沒有 id：從內容算，兩個 nvim 讀同一份檔案才會算出一樣的
local function legacy_id(e, i)
  return vim.fn.sha256(vim.json.encode({ i, e.file or "", e.lnum or 0, e.text or "", e.note or "", e.tag or "" }))
    :sub(1, 12)
end

--- 讀磁碟上的 entries；檔案不存在回空陣列。
--- 解不開就搬去旁邊並警告：當成空的繼續用，下次存檔就會把還救得回來的記號蓋掉。
--- 連搬都搬不走時回 nil, err
local function read_entries(root)
  local path = M.path_for(root)
  if not vim.uv.fs_stat(path) then return {} end
  local fd = io.open(path, "r")
  local raw = fd and fd:read("*a")
  if fd then fd:close() end
  local ok, data = pcall(vim.json.decode, raw or "")
  if ok and type(data) == "table" and type(data.entries) == "table" then
    local entries = {}                 -- vim.json 把 [] 解成 empty dict，重建成真陣列
    for i, e in ipairs(data.entries) do
      e.id = e.id or legacy_id(e, i)
      entries[i] = e
    end
    return entries
  end

  local aside = path .. ".corrupt-" .. os.date("%Y%m%d-%H%M%S") .. "-" .. vim.uv.os_getpid()
  local moved, err = os.rename(path, aside)
  if not moved then return nil, "記號檔讀不懂，也搬不開：" .. tostring(err) end
  vim.notify("readtrail: 記號檔讀不懂，已另存成 " .. aside .. "，從空的軌跡開始", vim.log.levels.ERROR)
  return {}
end

--- 記下「上次和磁碟一致時」的樣子，合併時才分得出誰改了什麼
local function remember(state)
  state.base, state.order = {}, {}
  for i, e in ipairs(state.entries) do
    state.base[e.id], state.order[i] = vim.deepcopy(e), e.id
  end
end

function M.load(root)
  local entries, err = read_entries(root)
  if not entries then vim.notify("readtrail: " .. err, vim.log.levels.ERROR) end
  local state = { version = 1, root = root, entries = entries or {} }
  remember(state)
  return state
end

---------------------------------------------------------------- 合併

-- 位置、內容、前後文是一組，要嘛整組用我的，要嘛整組用對方的
local GROUPS = { { "file", "lnum", "col", "text", "ctx" }, { "note" }, { "tag" } }

--- 把別的 nvim 在這段期間寫進磁碟的改動併進 state.entries（保留原本的 table）。
--- 同一筆兩邊都改了以我的為準。
local function merge(state, disk)
  local base, mine, theirs = state.base, {}, {}
  for _, e in ipairs(state.entries) do mine[e.id] = e end
  for _, e in ipairs(disk) do theirs[e.id] = e end

  local function changed(e, b, fields)
    for _, f in ipairs(fields) do
      if not vim.deep_equal(e[f], b[f]) then return true end
    end
    return false
  end

  local keep = {}
  for id, e in pairs(mine) do
    local b, d = base[id], theirs[id]
    if b and d then
      for _, g in ipairs(GROUPS) do
        if not changed(e, b, g) then
          for _, f in ipairs(g) do e[f] = d[f] end
        end
      end
      keep[id] = e
    elseif not b then
      keep[id] = e                     -- 我新增的
    else
      for _, g in ipairs(GROUPS) do    -- 對方刪了：我沒動過才跟著刪
        if changed(e, b, g) then keep[id] = e end
      end
    end
  end
  for id, d in pairs(theirs) do
    if not mine[id] and not base[id] then keep[id] = d end    -- 對方新增的；base 裡有的是我刪的
  end

  -- 順序：我搬過就用我的，沒搬過就用磁碟上的；另一邊多出來的接在後面
  local now, before = {}, {}
  for _, e in ipairs(state.entries) do
    if base[e.id] then now[#now + 1] = e.id end
  end
  for _, id in ipairs(state.order) do
    if mine[id] then before[#before + 1] = id end
  end
  local lists = vim.deep_equal(now, before) and { disk, state.entries } or { state.entries, disk }
  local out = {}
  for _, list in ipairs(lists) do
    for _, e in ipairs(list) do
      if keep[e.id] then
        out[#out + 1] = keep[e.id]
        keep[e.id] = nil
      end
    end
  end
  state.entries = out
end

--- 併進磁碟上的新內容，不寫檔
function M.pull(state)
  local disk, err = read_entries(state.root)
  if not disk then return nil, err end
  -- 檔案整個不見（不是別的 nvim 刪的，它只會寫成空陣列）：留著手上的
  if #disk == 0 and not vim.uv.fs_stat(M.path_for(state.root)) then return true end
  merge(state, disk)
  -- base 換成磁碟的樣子；我還沒寫出去的改動，相對於它仍然是「我改的」
  state.base, state.order = {}, {}
  for i, d in ipairs(disk) do state.base[d.id], state.order[i] = vim.deepcopy(d), d.id end
  return true
end

--- 先合併再寫。原子寫入：先寫暫存檔再 rename，避免中途壞檔
function M.save(state)
  for _, e in ipairs(state.entries) do e.id = e.id or M.new_id() end
  local pulled, perr = M.pull(state)
  if not pulled then return nil, perr end

  local path = M.path_for(state.root)
  local tmp = path .. ".tmp" .. vim.uv.os_getpid()
  local fd, err = io.open(tmp, "w")
  if not fd then return nil, err end
  local wrote, werr = fd:write(vim.json.encode({ version = 1, root = state.root, entries = state.entries }))
  local closed, cerr = fd:close()
  if not (wrote and closed) then
    os.remove(tmp)
    return nil, werr or cerr
  end
  local ok, rerr = os.rename(tmp, path)
  if not ok then
    os.remove(tmp)
    return nil, rerr
  end
  remember(state)
  return path
end

function M.wipe(root)
  os.remove(M.path_for(root))
end

return M
