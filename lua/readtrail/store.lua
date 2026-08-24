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

local function empty(root)
  return { version = 1, root = root, entries = {} }
end

function M.load(root)
  local fd = io.open(M.path_for(root), "r")
  if not fd then return empty(root) end
  local raw = fd:read("*a")
  fd:close()
  local ok, data = pcall(vim.json.decode, raw)
  if not ok or type(data) ~= "table" or type(data.entries) ~= "table" then
    return empty(root)
  end
  -- vim.json 把 [] 解成 empty dict，正規化成真陣列
  if vim.tbl_isempty(data.entries) then data.entries = {} end
  data.root = root
  data.version = 1
  return data
end

--- 原子寫入：先寫 .tmp 再 rename，避免中途壞檔
function M.save(state)
  local path = M.path_for(state.root)
  local tmp = path .. ".tmp"
  local fd, err = io.open(tmp, "w")
  if not fd then return nil, err end
  fd:write(vim.json.encode({ version = 1, root = state.root, entries = state.entries }))
  fd:close()
  local ok, rerr = os.rename(tmp, path)
  if not ok then
    os.remove(tmp)
    return nil, rerr
  end
  return path
end

function M.wipe(root)
  os.remove(M.path_for(root))
end

return M
