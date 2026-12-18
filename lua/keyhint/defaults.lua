-- keyhint.defaults — 內建的鍵位登錄內容
--
-- 兩類：
--   1. 這套自刻外掛的動作（有 cmd/fn）→ keyhint 會幫你綁鍵，所以其他外掛的 keymaps 請保持 false
--   2. nvim 內建與 LSP 的讀碼鍵位（有 keys）→ 只顯示不綁鍵，避免覆蓋你既有的設定
local M = {}

local function has(mod)
  return function() return pcall(require, mod) end
end

--- vimscript 外掛沒有 lua 模組可以 require，改看它的命令或檔案在不在。
--- 三種情況都要算「有裝」：
---   1. 已經載入（命令存在）
---   2. 原生 packages（pack/*/start）：init.lua 跑的時候還沒 source，但已經在 runtime 路徑裡
---   3. lazy.nvim 管的、這時還沒輪到載入：lazy 的設定表裡有它
local function plugin(command, file, lazy_name)
  return function()
    if vim.fn.exists(":" .. command) == 2 then return true end
    if #vim.api.nvim_get_runtime_file(file, false) > 0 then return true end
    local ok, cfg = pcall(require, "lazy.core.config")
    return ok and type(cfg.plugins) == "table" and cfg.plugins[lazy_name] ~= nil
  end
end

local has_fugitive = plugin("Git", "plugin/fugitive.vim", "vim-fugitive")
local has_gitsigns = has("gitsigns")
local has_diffview = has("diffview")
local function has_git_plugin()
  return has_fugitive() or has_gitsigns() or has_diffview()
end

--- 這個鍵真的被綁了才顯示（避免提示寫的和實際行為對不上）
local function mapped(lhs)
  return function() return vim.fn.maparg(lhs, "n") ~= "" end
end

--- 這個 buffer 有 LSP 支援 method，而且 lhs 還按得到（沒被拿走）才顯示
local function lsp(method, lhs)
  return function()
    return #vim.lsp.get_clients({ bufnr = 0, method = method }) > 0 and vim.fn.maparg(lhs, "n") ~= ""
  end
end

--- gr 前綴：有 LSP 才是群組；沒有 LSP 時 gr{字} 是內建的虛擬取代，讓它照原樣送出去。
--- 你自己把 gr 綁成別的東西也不當群組（grr 那些本來就按不到了）
local function lsp_group()
  return #vim.lsp.get_clients({ bufnr = 0 }) > 0 and vim.fn.maparg("gr", "n") == ""
end

M.spec = {
  ---------------------------------------------------------------- <leader> 群組

  { lhs = "<leader>m", group = true, desc = "codemap 專案鳥瞰", cond = has("codemap") },
  { lhs = "<leader>r", group = true, desc = "readtrail 讀碼軌跡", cond = has("readtrail") },
  { lhs = "<leader>c", group = true, desc = "callchain 呼叫鏈", cond = has("callchain") },
  { lhs = "<leader>b", group = true, desc = "binlens 讀 binary", cond = has("binlens") },
  { lhs = "<leader>h", group = true, desc = "hexpeek hex 檢視", cond = has("hexpeek") },
  { lhs = "<leader>f", group = true, desc = "找檔案 / 搜尋" },
  { lhs = "<leader>q", group = true, desc = "quickfix 工作清單" },
  { lhs = "<leader>g", group = true, desc = "git：誰改的、為什麼改", cond = has_git_plugin },

  ---------------------------------------------------------------- codemap

  { lhs = "<leader>mm", desc = "專案鳥瞰：語言、入口點、目錄、熱點", cmd = "Codemap", cond = has("codemap") },
  { lhs = "<leader>mr", desc = "重新掃描再打開鳥瞰", cmd = "Codemap!", cond = has("codemap") },
  { lhs = "<leader>mq", desc = "入口點與熱點灌進 quickfix", cmd = "CodemapQf", cond = has("codemap") },
  { lhs = "<leader>mx", desc = "鳥瞰匯出成 markdown", cmd = "CodemapExport", cond = has("codemap") },

  ---------------------------------------------------------------- readtrail

  { lhs = "<leader>ra", desc = "記一個點", cmd = "ReadtrailAdd", cond = has("readtrail") },
  { lhs = "<leader>rA", desc = "記一個點並輸入註記", cond = has("readtrail"),
    fn = function()
      vim.ui.input({ prompt = "註記: " }, function(note)
        if note then require("readtrail").add({ note = note }) end
      end)
    end },
  { lhs = "<leader>rl", desc = "打開軌跡清單", cmd = "ReadtrailList", cond = has("readtrail") },
  { lhs = "<leader>rn", desc = "改這個點的註記", cmd = "ReadtrailNote", cond = has("readtrail") },
  { lhs = "<leader>rq", desc = "整條軌跡灌進 quickfix", cmd = "ReadtrailQf", cond = has("readtrail") },
  { lhs = "<leader>rx", desc = "匯出成 markdown 讀碼筆記", cmd = "ReadtrailExport", cond = has("readtrail") },
  { lhs = "<leader>rC", desc = "清空這個專案的軌跡", cmd = "ReadtrailClear", cond = has("readtrail") },

  ---------------------------------------------------------------- callchain

  { lhs = "<leader>ci", desc = "誰呼叫這個函式（往上追）", cmd = "CallchainIn", cond = has("callchain") },
  { lhs = "<leader>co", desc = "這個函式呼叫了誰（往下追）", cmd = "CallchainOut", cond = has("callchain") },
  { lhs = "<leader>cc", desc = "開關呼叫鏈側欄", cmd = "CallchainToggle", cond = has("callchain") },
  { lhs = "<leader>cq", desc = "整棵呼叫樹灌進 quickfix", cmd = "CallchainQf", cond = has("callchain") },
  { lhs = "<leader>cx", desc = "匯出呼叫鏈 markdown", cmd = "CallchainExport", cond = has("callchain") },
  { lhs = "<leader>cI", desc = "誰呼叫（追 5 層，慢）", cmd = "CallchainIn 5", cond = has("callchain") },

  ---------------------------------------------------------------- binlens

  { lhs = "<leader>bl", desc = "掛上這個 binary 並開符號表", cmd = "BinLens", cond = has("binlens") },
  { lhs = "<leader>bs", desc = "符號表", cmd = "BinSymbols", cond = has("binlens") },
  { lhs = "<leader>bd", desc = "反組譯游標下的符號", cond = has("binlens"),
    fn = function() require("binlens").disasm_view(vim.fn.expand("<cword>")) end },
  { lhs = "<leader>bx", desc = "誰 call/jmp 到游標下的符號", cond = has("binlens"),
    fn = function() vim.cmd("BinXrefs " .. vim.fn.expand("<cword>")) end },
  { lhs = "<leader>bh", desc = "游標下符號 -> 檔案 offset -> hex", cond = has("binlens"),
    fn = function() vim.cmd("BinHex " .. vim.fn.expand("<cword>")) end },
  { lhs = "<leader>be", desc = "section 表（位址與 offset）", cmd = "BinSections", cond = has("binlens") },
  { lhs = "<leader>bH", desc = "ELF header", cmd = "BinHeader", cond = has("binlens") },
  { lhs = "<leader>bt", desc = "strings 灌進 quickfix", cmd = "BinStrings", cond = has("binlens") },

  ---------------------------------------------------------------- hexpeek

  { lhs = "<leader>hh", desc = "用 hex 檢視打開這個檔", cmd = "HexPeek", cond = has("hexpeek") },
  { lhs = "<leader>hg", desc = "跳到某個 offset", cond = has("hexpeek"),
    fn = function()
      vim.ui.input({ prompt = "offset (0x… 或十進位): " }, function(s)
        if s and s ~= "" then vim.cmd("HexGoto " .. s) end
      end)
    end },
  { lhs = "<leader>hf", desc = "搜尋位元組（支援 ?? 萬用）", cond = has("hexpeek"),
    fn = function()
      vim.ui.input({ prompt = "bytes: " }, function(s)
        if s and s ~= "" then vim.cmd("HexFind " .. s) end
      end)
    end },
  { lhs = "<leader>hi", desc = "檔案格式資訊（ELF header 等）", cmd = "HexInfo", cond = has("hexpeek") },
  { lhs = "<leader>hk", desc = "解讀游標位元組", cmd = "HexInspect", cond = has("hexpeek") },

  ---------------------------------------------------------------- 找東西（telescope 有裝才顯示）

  { lhs = "<leader>ff", desc = "找檔案", cmd = "Telescope find_files", cond = has("telescope") },
  { lhs = "<leader>fg", desc = "全文搜尋（live grep）", cmd = "Telescope live_grep", cond = has("telescope") },
  { lhs = "<leader>fw", desc = "搜尋游標下的字", cmd = "Telescope grep_string", cond = has("telescope") },
  { lhs = "<leader>fb", desc = "切換 buffer", cmd = "Telescope buffers", cond = has("telescope") },
  { lhs = "<leader>fs", desc = "全專案找符號（LSP）", cmd = "Telescope lsp_dynamic_workspace_symbols",
    cond = has("telescope") },
  { lhs = "<leader>fr", desc = "grep 這個字進 quickfix（不用 telescope）",
    fn = function()
      vim.cmd("silent grep! " .. vim.fn.expand("<cword>"))
      vim.cmd("copen")
    end },

  ---------------------------------------------------------------- git（有裝才顯示）
  -- 讀陌生程式碼常卡在「這段為什麼長這樣」：答案通常在 blame 與提交訊息裡。

  -- vim-fugitive
  { lhs = "<leader>gs", desc = "git 狀態", cmd = "Git", cond = has_fugitive },
  { lhs = "<leader>gb", desc = "整個檔的 blame（每行誰改的）", cmd = "Git blame", cond = has_fugitive },
  { lhs = "<leader>gl", desc = "這個檔的提交歷史灌進 quickfix", cmd = "0Gclog", cond = has_fugitive },
  -- gitsigns.nvim
  { lhs = "<leader>gB", desc = "這一行是哪個 commit 改的（含提交訊息）", cmd = "Gitsigns blame_line full=true",
    cond = has_gitsigns },
  { lhs = "<leader>gp", desc = "預覽游標所在的改動", cmd = "Gitsigns preview_hunk", cond = has_gitsigns },
  { lhs = "]h", desc = "下一段改動（gitsigns）", cmd = "Gitsigns nav_hunk next", cond = has_gitsigns },
  { lhs = "[h", desc = "上一段改動（gitsigns）", cmd = "Gitsigns nav_hunk prev", cond = has_gitsigns },
  -- diffview.nvim
  { lhs = "<leader>gh", desc = "這個檔逐個 commit 看 diff", cmd = "DiffviewFileHistory %", cond = has_diffview },
  { lhs = "<leader>gH", desc = "整個專案逐個 commit 看 diff", cmd = "DiffviewFileHistory", cond = has_diffview },
  { lhs = "<leader>gq", desc = "關掉 diffview", cmd = "DiffviewClose", cond = has_diffview },

  ---------------------------------------------------------------- quickfix

  { lhs = "<leader>qo", desc = "打開 quickfix", cmd = "copen" },
  { lhs = "<leader>qc", desc = "關掉 quickfix", cmd = "cclose" },
  { lhs = "<leader>ql", desc = "打開 location list", cmd = "lopen" },
  { lhs = "<leader>qh", desc = "回到上一份 quickfix 清單", cmd = "colder" },
  { lhs = "<leader>qn", desc = "回到下一份 quickfix 清單", cmd = "cnewer" },

  ---------------------------------------------------------------- 面板與說明

  { lhs = "<leader>?", desc = "指令面板：這裡能做什麼（可搜尋、可執行）",
    fn = function() require("keyhint.palette").open() end },
  { lhs = "<leader>k", desc = "速查表（gdb / binutils / r2 / tags …）",
    cmd = "Cheat", cond = has("cheatsheet") },
  { lhs = "<leader>K", desc = "常駐速查側欄（跟著情境換）",
    cmd = "CheatSide", cond = has("cheatsheet") },

  ---------------------------------------------------------------- g 前綴（只顯示，不綁鍵）

  { lhs = "g?", desc = "這個視窗現在能按什麼",
    fn = function() require("keyhint.help").open() end },
  -- gd / gD / gy / grr / gri（與 K、<leader>vd、<leader>sd）由 ariadne.navigation 在 LSP 掛上時綁，
  -- 提示也從那裡來（:help ariadne-navigation）。下面兩條是沒用 ariadne.setup、自己在 config 綁的情況；
  -- 沒綁就不顯示，免得提示騙人
  { lhs = "gd", desc = "跳到定義", keys = "gd", cond = mapped("gd") },
  { lhs = "gD", desc = "跳到宣告", keys = "gD", cond = mapped("gD") },
  { lhs = "gi", desc = "跳到實作", keys = "gi", cond = mapped("gi") },

  -- nvim 0.11+ 內建的 LSP 鍵位（不用自己綁就有）：這個 buffer 的 server 支援才顯示
  { lhs = "gr", group = true, desc = "LSP：引用 / 實作 / 改名 / code action", cond = lsp_group },
  { lhs = "grr", desc = "所有引用（內建 LSP）", keys = "grr", cond = lsp("textDocument/references", "grr") },
  { lhs = "gri", desc = "跳到實作（內建 LSP）", keys = "gri", cond = lsp("textDocument/implementation", "gri") },
  { lhs = "grt", desc = "跳到型別定義（內建 LSP）", keys = "grt", cond = lsp("textDocument/typeDefinition", "grt") },
  { lhs = "grn", desc = "重新命名符號（內建 LSP）", keys = "grn", cond = lsp("textDocument/rename", "grn") },
  { lhs = "gra", desc = "code action（內建 LSP）", keys = "gra", cond = lsp("textDocument/codeAction", "gra") },
  { lhs = "gO", desc = "這個檔的符號大綱（內建 LSP）", keys = "gO", cond = lsp("textDocument/documentSymbol", "gO") },
  { lhs = "gcc", desc = "註解 / 取消註解這一行", keys = "gcc" },
  { lhs = "gx", desc = "用外部程式打開游標下的網址", keys = "gx" },
  { lhs = "gg", desc = "跳到檔頭", keys = "gg" },
  { lhs = "g;", desc = "跳到上一次編輯的地方", keys = "g;" },
  { lhs = "g,", desc = "跳到下一次編輯的地方", keys = "g," },
  { lhs = "gv", desc = "重新選取上次的視覺選取", keys = "gv" },

  ---------------------------------------------------------------- ] 與 [ 前綴

  { lhs = "]q", desc = "quickfix 下一筆", keys = "]q" },
  { lhs = "[q", desc = "quickfix 上一筆", keys = "[q" },
  { lhs = "]d", desc = "下一個診斷", keys = "]d" },
  { lhs = "[d", desc = "上一個診斷", keys = "[d" },
  -- 用 ]r/[r 不用 ]t/[t：nvim 0.11 起 ]t/[t 是內建的 :tnext/:tprev
  { lhs = "]r", desc = "下一個軌跡點（readtrail）", cmd = "ReadtrailNext", cond = has("readtrail") },
  { lhs = "[r", desc = "上一個軌跡點（readtrail）", cmd = "ReadtrailPrev", cond = has("readtrail") },
  { lhs = "]t", desc = "下一個 tag（nvim 內建）", keys = "]t" },
  { lhs = "[t", desc = "上一個 tag（nvim 內建）", keys = "[t" },
  { lhs = "]f", desc = "下一個函式（treesitter）", keys = "]f" },
  { lhs = "[f", desc = "上一個函式（treesitter）", keys = "[f" },
  { lhs = "]]", desc = "下一個區塊 / section", keys = "]]" },
  { lhs = "[[", desc = "上一個區塊 / section", keys = "[[" },

  ---------------------------------------------------------------- z 前綴

  { lhs = "zz", desc = "把游標行捲到畫面正中", keys = "zz" },
  { lhs = "zt", desc = "把游標行捲到畫面最上", keys = "zt" },
  { lhs = "zb", desc = "把游標行捲到畫面最下", keys = "zb" },
  { lhs = "za", desc = "開關這個 fold", keys = "za" },
  { lhs = "zR", desc = "全部展開", keys = "zR" },
  { lhs = "zM", desc = "全部收合", keys = "zM" },
}

--- 沒有前綴、按不出彈出視窗，但讀碼一定會用到的鍵。
--- 只出現在 g? 說明與指令面板裡。
M.hints = {
  { group = "移動", items = {
    { keys = "w / b / e", desc = "下一個詞首 / 上一個詞首 / 詞尾" },
    { keys = "W / B / E", desc = "以空白分隔的大詞（跳過標點）" },
    { keys = "f{字} / t{字}", desc = "跳到本行下一個字元 / 它前面；; 重複、, 反向" },
    { keys = "%", desc = "跳到配對的括號" },
    { keys = "{ / }", desc = "上 / 下一個空行（段落）" },
    { keys = "H / M / L", desc = "畫面上 / 中 / 下" },
    { keys = "Ctrl-d / Ctrl-u", desc = "下 / 上半頁" },
    { keys = "Ctrl-e / Ctrl-y", desc = "捲一行（游標不動）" },
  } },
  { group = "跳轉與回溯", items = {
    { keys = "Ctrl-o / Ctrl-i", desc = "jumplist 往回 / 往前（跨檔案，最重要的兩個鍵；gd 之後按 Ctrl-o 回來）" },
    { keys = "Ctrl-w h/j/k/l", desc = "切到左 / 下 / 上 / 右邊的視窗（<leader>vd 開的分割也是）" },
    { keys = "``", desc = "跳回上一個位置" },
    { keys = "`.", desc = "跳到最後一次編輯處" },
    { keys = "Ctrl-^", desc = "在目前與上一個 buffer 之間切換" },
    { keys = "* / #", desc = "跳到游標下這個字的下 / 上一次出現" },
    { keys = "Ctrl-] / Ctrl-t", desc = "tags：跳到定義 / 跳回來" },
  } },
  { group = "選一個結構（text object）", items = {
    { keys = "vi{ / va{", desc = "選 block 內 / 含大括號" },
    { keys = "vif / vaf", desc = "選函式內 / 整個函式（treesitter）" },
    { keys = "via / vaa", desc = "選一個參數 / 含逗號" },
    { keys = "vi( vi\" vi'", desc = "選括號 / 字串內容" },
    { keys = "vip", desc = "選一個段落" },
  } },
  { group = "看與查", items = {
    { keys = "K", desc = "hover：型別與文件" },
    { keys = "m{a-z} / `{a-z}", desc = "設 mark / 跳過去（大寫可跨檔案）" },
    { keys = ":InspectTree", desc = "看這個檔的語法樹" },
    { keys = ":LspInfo", desc = "LSP 掛上了沒、根目錄在哪" },
    { keys = ":messages", desc = "看剛剛閃過去的訊息" },
    { keys = ":verbose map {鍵}", desc = "這個鍵是被誰綁走的" },
  } },
}

return M
