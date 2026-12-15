-- codemap.scan — 掃一次專案，算出鳥瞰需要的所有數字（不碰 UI）
--
-- 一趟走完：列檔 → 每個檔讀一次（算行數、順便找入口點）→ 目錄加總 → git 熱點。
-- 外部指令都走 M.run，測試時可以換掉。
local M = {}

---------------------------------------------------------------- 分類表

--- 副檔名 -> 語言
M.LANGS = {
  c = "C", h = "C",
  cc = "C++", cpp = "C++", cxx = "C++", hh = "C++", hpp = "C++", hxx = "C++",
  s = "Assembly", S = "Assembly", asm = "Assembly",
  py = "Python", go = "Go", rs = "Rust", zig = "Zig",
  lua = "Lua", vim = "Vim script",
  js = "JavaScript", mjs = "JavaScript", cjs = "JavaScript", jsx = "JavaScript",
  ts = "TypeScript", tsx = "TypeScript",
  java = "Java", kt = "Kotlin", scala = "Scala", cs = "C#", swift = "Swift", m = "Objective-C",
  rb = "Ruby", php = "PHP", pl = "Perl", ex = "Elixir", exs = "Elixir", hs = "Haskell",
  sh = "Shell", bash = "Shell", zsh = "Shell", ps1 = "PowerShell",
  html = "HTML", css = "CSS", scss = "CSS",
  md = "Markdown", rst = "reStructuredText", txt = "Text",
  json = "JSON", yaml = "YAML", yml = "YAML", toml = "TOML", xml = "XML",
  cmake = "CMake", mk = "Makefile", proto = "Protobuf", sql = "SQL",
}

--- 沒有副檔名、靠檔名認的
M.NAMES = {
  Makefile = "Makefile", makefile = "Makefile", GNUmakefile = "Makefile",
  Kbuild = "Makefile", Dockerfile = "Dockerfile", ["CMakeLists.txt"] = "CMake",
}

--- 不算「程式碼」的語言（文件與設定），入口點與提示不看它們
M.NOT_CODE = {
  Markdown = true, reStructuredText = true, Text = true,
  JSON = true, YAML = true, TOML = true, XML = true,
}

--- 入口點：quick 先用純字串篩一遍，命中了才逐行比 pat
M.ENTRY_RULES = {
  { langs = { "C", "C++" }, quick = "main", pat = "^%s*int%s+main%s*%(", label = "main" },
  { langs = { "C", "C++" }, quick = "main", pat = "^%s*void%s+main%s*%(", label = "main" },
  { langs = { "C", "C++" }, quick = "main", pat = "^main%s*%(", label = "main（K&R 寫法）" },
  { langs = { "C" }, quick = "module_init", pat = "^%s*module_init%s*%(", label = "module_init（kernel 模組載入）",
    statement = true },   -- 這個本來就是一行巨集呼叫，結尾有分號
  { langs = { "C", "C++" }, quick = "constructor", pat = "__attribute__%s*%(%(%s*constructor",
    label = "constructor（main 之前就執行）" },
  { langs = { "Python" }, quick = "__main__", pat = "^if%s+__name__%s*==%s*[\"']__main__[\"']", label = "__main__" },
  { langs = { "Go" }, quick = "func main", pat = "^func%s+main%s*%(%s*%)", label = "main" },
  { langs = { "Go" }, quick = "func init", pat = "^func%s+init%s*%(%s*%)", label = "init（import 時執行）" },
  { langs = { "Rust" }, quick = "main", pat = "^[%a%s]*fn%s+main%s*%(", label = "main" },
  { langs = { "Java", "Kotlin" }, quick = "main", pat = "static%s+void%s+main%s*%(", label = "main" },
  { langs = { "Kotlin" }, quick = "fun main", pat = "^%s*fun%s+main%s*%(", label = "main" },
}

--- 建置與說明檔：檔名 -> 標籤。只看根目錄與下一層（kernel 那種每層都有 Makefile 的會淹掉）
M.BUILD_FILES = {
  Makefile = "make", makefile = "make", GNUmakefile = "make",
  ["CMakeLists.txt"] = "CMake", ["meson.build"] = "Meson", ["configure.ac"] = "autotools",
  configure = "autotools", Kconfig = "Kconfig", ["Cargo.toml"] = "Cargo", ["go.mod"] = "Go module",
  ["package.json"] = "npm", ["pyproject.toml"] = "Python", ["setup.py"] = "Python",
  ["requirements.txt"] = "pip", ["build.gradle"] = "Gradle", ["build.gradle.kts"] = "Gradle",
  ["pom.xml"] = "Maven", Dockerfile = "Docker", ["BUILD.bazel"] = "Bazel", WORKSPACE = "Bazel",
  ["flake.nix"] = "Nix", justfile = "just", Justfile = "just",
  ["compile_commands.json"] = "clangd 編譯資料庫", ["compile_flags.txt"] = "clangd 編譯參數",
  [".clangd"] = "clangd 設定",
}

M.DOC_PREFIXES = { "README", "ARCHITECTURE", "HACKING", "CONTRIBUTING", "DESIGN", "INSTALL" }

--- 不是 git repo 時自己走目錄，這些不進去
M.SKIP_DIRS = {
  node_modules = true, build = true, dist = true, out = true, target = true,
  __pycache__ = true, venv = true, vendor = true, third_party = true,
}

---------------------------------------------------------------- 小工具

--- 執行外部指令，成功回 stdout，失敗回 nil（測試會換掉這個）
function M.run(cmd, cwd)
  local ok, obj = pcall(function() return vim.system(cmd, { cwd = cwd, text = true }):wait() end)
  if not ok or obj.code ~= 0 then return nil end
  return obj.stdout
end

function M.lang_of(rel)
  local name = rel:match("[^/]+$") or rel
  if M.NAMES[name] then return M.NAMES[name] end
  local ext = name:match("%.([^.]+)$")
  if not ext then return nil end
  return M.LANGS[ext] or M.LANGS[ext:lower()]
end

local function depth_of(rel)
  return select(2, rel:gsub("/", ""))
end

local DOC_EXTS = { [""] = true, md = true, markdown = true, txt = true, rst = true, adoc = true, org = true }

local function is_doc(rel)
  if depth_of(rel) > 1 then return false end
  local name = (rel:match("[^/]+$") or rel):upper()
  if not DOC_EXTS[(name:match("%.([^.]+)$") or ""):lower()] then return false end   -- install.sh 不是說明
  for _, p in ipairs(M.DOC_PREFIXES) do
    if name:sub(1, #p) == p then return true end
  end
  return false
end

--- 行數：換行數，最後一行沒換行也算一行
function M.count_lines(s)
  if s == "" then return 0 end
  local n = select(2, s:gsub("\n", ""))
  if s:sub(-1) ~= "\n" then n = n + 1 end
  return n
end

function M.read(path, max_size)
  local st = vim.uv.fs_stat(path)
  if not st or st.type ~= "file" then return nil, "missing" end
  if st.size > max_size then return nil, "large", st.size end
  local fd = io.open(path, "rb")
  if not fd then return nil, "missing" end
  local s = fd:read("*a") or ""
  fd:close()
  if s:sub(1, 8000):find("\0", 1, true) then return nil, "binary", st.size end
  return s, nil, st.size
end

--- 這個檔裡的入口點（一個檔可以有好幾個）
function M.find_entries(rel, lang, content)
  local rules = {}
  for _, r in ipairs(M.ENTRY_RULES) do
    if vim.tbl_contains(r.langs, lang) and content:find(r.quick, 1, true) then rules[#rules + 1] = r end
  end
  local out = {}
  if lang == "Python" and rel:match("__main__%.py$") then
    out[#out + 1] = { file = rel, lnum = 1, label = "__main__.py（python -m 的入口）", text = "", lang = lang }
  end
  if #rules == 0 then return out end
  local lnum = 0
  for line in (content .. "\n"):gmatch("([^\n]*)\n") do
    lnum = lnum + 1
    for _, r in ipairs(rules) do
      if line:find(r.pat) and (r.statement or not line:find(";%s*$")) then   -- 結尾分號 = 宣告不是定義
        out[#out + 1] = { file = rel, lnum = lnum, label = r.label, text = vim.trim(line), lang = lang }
        break
      end
    end
  end
  return out
end

---------------------------------------------------------------- 列檔

--- 回傳相對路徑（/ 分隔）清單，以及是不是 git repo
function M.list_files(root, max_files)
  local out = M.run({ "git", "ls-files", "-z", "--cached", "--others", "--exclude-standard" }, root)
  if out then
    local files = {}
    for f in out:gmatch("([^%z]+)") do files[#files + 1] = f end
    return files, true
  end

  local files = {}
  for name, kind in vim.fs.dir(root, {
    depth = math.huge,
    skip = function(dir)
      local base = dir:match("[^/]+$") or dir
      return not (base:sub(1, 1) == "." or M.SKIP_DIRS[base])
    end,
  }) do
    if kind == "file" and not (name:match("[^/]+$") or ""):match("^%.") then
      files[#files + 1] = name
      if #files > max_files then break end
    end
  end
  return files, false
end

---------------------------------------------------------------- 目錄樹

local function new_dir(path)
  return { path = path, name = path == "" and "." or (path:match("[^/]+$") or path),
    files = 0, lines = 0, langs = {}, dirs = {}, file_list = {} }
end

local function sort_tree(d)
  local dirs = {}
  for _, c in pairs(d.dirs) do
    sort_tree(c)
    dirs[#dirs + 1] = c
  end
  table.sort(dirs, function(a, b)
    if a.lines ~= b.lines then return a.lines > b.lines end
    return a.path < b.path
  end)
  d.dirs = dirs
  table.sort(d.file_list, function(a, b)
    if a.lines ~= b.lines then return a.lines > b.lines end
    return a.path < b.path
  end)
  -- 主要語言：這個目錄裡行數最多的程式語言
  local best, best_n = nil, 0
  for lang, n in pairs(d.langs) do
    if not M.NOT_CODE[lang] and (n > best_n or (n == best_n and best and lang < best)) then
      best, best_n = lang, n
    end
  end
  d.main_lang = best
end

---------------------------------------------------------------- git

local function git_info(root, opts, existing)
  local count = M.run({ "git", "rev-list", "--count", "HEAD" }, root)
  if not count then return nil, {} end
  -- 可能有好幾個 root commit（合併過別的歷史），取最早的那個
  local first = ""
  for d in (M.run({ "git", "log", "--max-parents=0", "--format=%cs", "HEAD" }, root) or ""):gmatch("%S+") do
    if first == "" or d < first then first = d end
  end
  local info = {
    commits = tonumber(vim.trim(count)) or 0,
    last = vim.trim(M.run({ "git", "log", "-1", "--format=%cs" }, root) or ""),
    first = first,
  }

  local log = M.run({ "git", "log", "--no-merges", "--format=", "--name-only", "-n", tostring(opts.hot_commits) }, root)
  -- 只算程式碼：README、CHANGELOG 每次都會動，放進來只會把真正的熱點擠掉
  local counts = {}
  for f in (log or ""):gmatch("[^\n]+") do
    local lang = existing[f] and M.lang_of(f)
    if existing[f] and not (lang and M.NOT_CODE[lang]) then counts[f] = (counts[f] or 0) + 1 end
  end
  local hot = {}
  for f, n in pairs(counts) do hot[#hot + 1] = { file = f, count = n } end
  table.sort(hot, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.file < b.file
  end)
  while #hot > opts.hot_limit do table.remove(hot) end
  return info, hot
end

---------------------------------------------------------------- 下一步建議

local function hints_for(map)
  local out = {}
  local readme
  for _, d in ipairs(map.docs) do
    if d.file:upper():match("^README") then readme = d.file break end
  end
  if readme then out[#out + 1] = { text = "先讀 " .. readme .. "：作者想讓你知道的事", file = readme } end

  local c_lines = 0
  for _, l in ipairs(map.langs) do
    if l.name == "C" or l.name == "C++" then c_lines = c_lines + l.lines end
  end
  local has_db = false
  for _, b in ipairs(map.build) do
    if b.file:match("compile_commands%.json$") or b.file:match("compile_flags%.txt$") then has_db = true end
  end
  if c_lines > 0 and not has_db then
    out[#out + 1] = { text = "沒有 compile_commands.json：clangd（callchain、跳定義）看不到跨檔的 caller。"
      .. "CMake 加 -DCMAKE_EXPORT_COMPILE_COMMANDS=ON，Makefile 用 bear -- make" }
  end

  if #map.entries > 0 then
    local e = map.entries[1]
    out[#out + 1] = { text = string.format("從入口 %s（%s:%d）開始，<leader>co 看它呼叫了誰", e.label, e.file, e.lnum),
      file = e.file, lnum = e.lnum }
  elseif map.total.files > 0 then
    out[#out + 1] = { text = "沒找到入口點，可能是函式庫：從公開的標頭檔 / API 開始讀，<leader>ci 看誰呼叫它" }
  end

  if map.hot[1] then
    out[#out + 1] = { text = string.format("最常改的是 %s（%d 次）：通常是核心，也通常最難懂",
      map.hot[1].file, map.hot[1].count), file = map.hot[1].file }
  end
  if map.truncated then
    out[#out + 1] = { text = string.format("檔案太多，只掃了前 %d 個：對子目錄跑 :Codemap <dir> 看細節", map.total.files) }
  end
  return out
end

---------------------------------------------------------------- 主流程

--- opts：max_files / max_file_size / hot_commits / hot_limit
function M.build(root, opts)
  root = vim.fs.normalize(root)
  local files, is_git = M.list_files(root, opts.max_files)
  table.sort(files)
  local truncated = #files > opts.max_files
  while #files > opts.max_files do table.remove(files) end

  local map = {
    root = root, is_git = is_git, truncated = truncated, scanned_at = os.time(),
    total = { files = 0, lines = 0 }, langs = {}, entries = {}, build = {}, docs = {},
    skipped = { binary = 0, large = 0 }, hot = {},
  }
  local tree = new_dir("")
  local lang_acc, existing = {}, {}

  for _, rel in ipairs(files) do
    local abs = vim.fs.joinpath(root, rel)
    local content, why = M.read(abs, opts.max_file_size)
    if why ~= "missing" then
      existing[rel] = true
      local lang = M.lang_of(rel)
      local lines = content and M.count_lines(content) or 0
      if why == "binary" or why == "large" then map.skipped[why] = map.skipped[why] + 1 end

      map.total.files = map.total.files + 1
      map.total.lines = map.total.lines + lines
      if lang then
        local acc = lang_acc[lang] or { name = lang, files = 0, lines = 0 }
        acc.files, acc.lines = acc.files + 1, acc.lines + lines
        lang_acc[lang] = acc
        if content and not M.NOT_CODE[lang] then
          vim.list_extend(map.entries, M.find_entries(rel, lang, content))
        end
      end

      local name = rel:match("[^/]+$") or rel
      if M.BUILD_FILES[name] and (depth_of(rel) <= 1 or name == "compile_commands.json") then
        map.build[#map.build + 1] = { file = rel, label = M.BUILD_FILES[name] }
      end
      if is_doc(rel) then map.docs[#map.docs + 1] = { file = rel } end

      -- 一路往上加到每一層目錄
      local d = tree
      local function add(dir)
        dir.files, dir.lines = dir.files + 1, dir.lines + lines
        if lang then dir.langs[lang] = (dir.langs[lang] or 0) + lines end
      end
      add(d)
      local parts = vim.split(rel, "/", { plain = true })
      for i = 1, #parts - 1 do
        local path = table.concat(parts, "/", 1, i)
        d.dirs[path] = d.dirs[path] or new_dir(path)
        d = d.dirs[path]
        add(d)
      end
      d.file_list[#d.file_list + 1] = { path = rel, lines = lines, lang = lang, skipped = why }
    end
  end

  sort_tree(tree)
  map.tree = tree
  for _, acc in pairs(lang_acc) do map.langs[#map.langs + 1] = acc end
  table.sort(map.langs, function(a, b)
    if a.lines ~= b.lines then return a.lines > b.lines end
    return a.name < b.name
  end)
  -- 入口點排序，越像「真正的入口」越前面：
  --   不在 test 裡 → 專案主要語言的（C 專案裡附帶的 python 腳本排後面）→ 淺的檔案
  local lang_rank = {}
  for i, l in ipairs(map.langs) do lang_rank[l.name] = i end
  table.sort(map.entries, function(a, b)
    local ta = a.file:find("test") and 1 or 0
    local tb = b.file:find("test") and 1 or 0
    if ta ~= tb then return ta < tb end
    local la, lb = lang_rank[a.lang] or 99, lang_rank[b.lang] or 99
    if la ~= lb then return la < lb end
    local da, db = depth_of(a.file), depth_of(b.file)
    if da ~= db then return da < db end
    if a.file ~= b.file then return a.file < b.file end
    return a.lnum < b.lnum
  end)
  table.sort(map.build, function(a, b) return a.file < b.file end)
  table.sort(map.docs, function(a, b) return a.file < b.file end)

  if is_git then map.git, map.hot = git_info(root, opts, existing) end
  map.hot = map.hot or {}
  map.hints = hints_for(map)
  return map
end

return M
