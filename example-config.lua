-- ariadne.nvim 的整合範例
--
-- 把這段接進你的 lazy.nvim spec，或直接當成獨立的一份 config 讀。
-- 路徑改成你 clone 的位置。
--
-- 鍵位策略：全部交給 keyhint 綁，所以其他外掛的 keymaps 都是 false。
-- 好處是「按 <leader> 跳出來的提示」和「實際按下去的行為」是同一份資料。

return {
  {
    dir = vim.fn.expand("~/ariadne.nvim"),   -- 改成你的路徑
    -- 想從 GitHub 裝就換成 "你的帳號/ariadne.nvim"

    config = function()
      require("ariadne").setup({

        ---------------------------------------------------------------- 讀 source

        codemap = {
          keymaps = false,          -- <leader>mm 由 keyhint 綁
          hot_commits = 500,        -- 「最常改的程式碼」看最近幾個 commit
          window = { position = "left", width = 64 },
          -- 記得把 .codemap.md 加進 .gitignore（或 commit 成交接文件）
        },

        readtrail = {
          keymaps = false,          -- 鍵位交給 keyhint
          context_lines = 4,        -- 匯出時每筆帶幾行上下文
          export_file = ".readtrail.md",
          -- 記得把 .readtrail.md 加進 .gitignore
          -- （或不加，當成可以 commit 的讀碼筆記）
        },

        callchain = {
          keymaps = false,
          depth = 3,                -- 一次展開三層；追深的用 :CallchainIn 5
          max_nodes = 200,
          window = { position = "right", width = 70 },
        },

        ---------------------------------------------------------------- 讀 binary

        hexpeek = {
          page_size = 4096,
          width = 16,
          auto = false,             -- true = 打開二進位檔自動切 hex 檢視
          backup_on_patch = true,   -- patch 前先存 .bak（強烈建議留著）
        },

        binlens = {
          objdump_args = { "-C", "-M", "intel", "-w" },   -- 拿掉 -M intel 就是 AT&T
          strings_min = 6,
          window = { split = "botright vsplit", width = 80 },
          -- 交叉編譯的目標換工具鏈：
          -- tools = {
          --   objdump = "aarch64-linux-gnu-objdump",
          --   readelf = "aarch64-linux-gnu-readelf",
          --   nm = "aarch64-linux-gnu-nm",
          -- },
        },

        ---------------------------------------------------------------- 不用背

        cheatsheet = {
          keymaps = false,          -- <leader>k / <leader>K 由 keyhint 綁
          -- dirs = { "~/notes/cheats" },   -- 你自己的速查表（同名會蓋掉內建那份）；資料夾要先建好

          -- 常駐側欄（<leader>K）：內容跟著游標所在的視窗自動換
          side = {
            width = 60,
            position = "right",
            -- 只想改其中一兩個情境的話，寫你要改的那幾個就好
            context = {
              -- rust = { "nvim-reading", "myplugins" },
            },
          },
        },

        keyhint = {
          timeoutlen = 300,         -- 停頓多久跳提示（會設 vim.o.timeoutlen）
          prefixes = { "<leader>", "g", "]", "[", "z" },
          apply_keymaps = true,     -- 幫你把登錄表裡的動作綁成真的鍵位
          help_key = "g?",          -- 任何視窗按 g? = 這個視窗能按什麼

          -- 你自己的東西丟這裡，就會一起出現在提示與指令面板
          -- （git 的 <leader>g… 已經內建，下面裝了 fugitive / gitsigns / diffview 就會出現）
          spec = {
            { lhs = "<leader>e", desc = "檔案樹（停在目前這個檔）", cmd = "Neotree toggle reveal" },
            { lhs = "<leader>a", desc = "這個檔的函式大綱", cmd = "AerialToggle!" },
            -- 只想顯示、不要它幫你綁的，用 keys：
            -- { lhs = "<leader>x", desc = "你自己綁的東西", keys = "<leader>x" },
          },
        },

        ---------------------------------------------------------------- LSP 跳轉鍵

        -- LSP 掛上時自動綁（:help ariadne-navigation）：gd gD grr gri gy K <leader>vd <leader>sd
        -- 不寫這段也有；想改鍵或關掉某一個才寫。你自己綁過的鍵不會被蓋掉
        navigation = {
          override_existing = false,   -- true = 你或別的外掛綁過的也蓋掉
          keymaps = {
            -- definition = "gd",
            -- vsplit_definition = "<leader>vd",
            -- declaration = false,    -- 設 false 就不綁
          },
        },
        -- navigation = false,         -- 整個不要

        -- 不想載的：
        -- disable = { "binlens" },
      })

      ---------------------------------------------------------------- LSP（C/C++ 與 Python）
      --
      -- 跳定義、callchain、aerial 都靠它。用 nvim 內建的設定方式，不需要 nvim-lspconfig。
      -- gd / K / <leader>vd 這些跳轉鍵 ariadne 會在 LSP 掛上時綁好（上面的 navigation）。
      -- 其實不寫這段也行：ariadne 找得到 clangd / pyright 就會自己啟用（:help ariadne-lsp）。
      -- 寫了的話以這裡為準，ariadne 不會再碰。
      --   C/C++   clangd（apt install clangd / brew install llvm）
      --           專案根目錄要有 compile_commands.json，不然大型專案會一堆找不到：
      --             CMake       cmake -B build -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
      --                         ln -s build/compile_commands.json .
      --             Makefile    bear -- make
      --   Python  npm install -g pyright（或 pip install basedpyright，cmd 換成 basedpyright-langserver）
      --           pylsp / jedi-language-server 沒有 call hierarchy，callchain 用不了
      vim.lsp.config("clangd", {
        cmd = { "clangd", "--background-index" },
        filetypes = { "c", "cpp" },
        root_markers = { "compile_commands.json", "compile_flags.txt", ".clangd", ".git" },
      })
      vim.lsp.config("pyright", {
        cmd = { "pyright-langserver", "--stdio" },
        filetypes = { "python" },
        root_markers = { "pyrightconfig.json", "pyproject.toml", "setup.py", "requirements.txt", ".git" },
        settings = { python = { analysis = { autoSearchPaths = true, useLibraryCodeForTypes = true } } },
      })
      -- 沒裝的就不啟用，免得每開一個檔都報錯
      if vim.fn.executable("clangd") == 1 then vim.lsp.enable("clangd") end
      if vim.fn.executable("pyright-langserver") == 1 then vim.lsp.enable("pyright") end
    end,
  },

  ------------------------------------------------------------------ 搭配的外掛：讀大型專案

  -- 東西在哪？找檔案 / 全文搜尋 / 找符號。
  -- <leader>ff fg fw fb fs 由 keyhint 綁好了，裝了就會出現。全文搜尋要有 ripgrep。
  {
    "nvim-telescope/telescope.nvim",
    dependencies = { "nvim-lua/plenary.nvim" },
    opts = {
      defaults = { path_display = { "truncate" } },   -- 路徑太長時保留檔名那一端
    },
  },

  -- 這個檔裡有什麼？側欄列出函式與類別，跟著游標走（<leader>a）
  {
    "stevearc/aerial.nvim",
    opts = {
      backends = { "lsp", "treesitter" },
      layout = { default_direction = "prefer_right", min_width = 30 },
    },
  },

  -- 我在哪個函式裡？往下捲時把函式開頭與外層 if / for 釘在頂端
  {
    "nvim-treesitter/nvim-treesitter-context",
    opts = { max_lines = 4, multiline_threshold = 1 },
  },
  -- 上面那個要有語法解析器；nvim 只內建 C，C++ 與 Python 由這裡裝。
  -- 需要 tree-sitter CLI（npm install -g tree-sitter-cli）與 C 編譯器。
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function() require("nvim-treesitter").install({ "cpp", "python" }) end,
  },

  ------------------------------------------------------------------ 搭配的外掛：這段為什麼長這樣（git）
  --
  -- 讀不懂的程式碼，答案常常在 blame 與提交訊息裡。
  -- 下面三個裝了哪個，<leader>g 底下就出現哪些鍵（keyhint 內建、會幫你綁好）：
  --   <leader>gs / gb / gl    git 狀態 / 整檔 blame / 這個檔的提交歷史進 quickfix（fugitive）
  --   <leader>gB / gp         這一行是哪個 commit 改的 / 預覽這段改動（gitsigns）
  --   ]h / [h                 上下一段改動（gitsigns）
  --   <leader>gh / gH / gq    這個檔 / 整個專案逐 commit 看 diff / 關掉（diffview）

  -- :Git blame 之後在那一行按 <CR> 看那個 commit，o 開在新視窗，- 一路往前追
  { "tpope/vim-fugitive" },

  -- 行號旁標出改過的行；這一行是誰在哪個 commit 改的
  {
    "lewis6991/gitsigns.nvim",
    opts = {
      signs = {                                    -- 沒裝 Nerd Font 也看得清楚
        add = { text = "+" }, change = { text = "~" }, delete = { text = "_" },
        topdelete = { text = "‾" }, changedelete = { text = "~" },
      },
      -- current_line_blame = true,                -- 想要游標行尾隨時顯示 blame 就打開
    },
  },

  -- 一個檔怎麼演變成現在這樣：逐個 commit 看 diff
  { "sindrets/diffview.nvim" },

  ------------------------------------------------------------------ 搭配的外掛：quickfix 更好用

  -- callchain / readtrail / binlens / hexpeek 的結果都灌進 quickfix；
  -- 這個讓 quickfix 視窗移到哪一筆就在浮動視窗預覽那裡，不用真的跳過去。
  --   p 開關預覽 · <C-f>/<C-b> 捲動預覽 · <Tab> 選取 · zn/zN 只留 / 拿掉選取的項目 · < / > 上一份 / 下一份清單
  {
    "kevinhwang91/nvim-bqf",
    ft = "qf",
    opts = { preview = { winblend = 0 } },
  },

  -- 專案長什麼樣？檔案樹（<leader>e）
  {
    "nvim-neo-tree/neo-tree.nvim",
    branch = "v3.x",
    dependencies = { "nvim-lua/plenary.nvim", "MunifTanjim/nui.nvim" },
    opts = {
      filesystem = { follow_current_file = { enabled = true } },   -- 換檔時檔案樹跟著走
      -- 沒裝 Nerd Font 也看得清楚；有裝的話刪掉這段，再加 nvim-web-devicons
      default_component_configs = {
        icon = { folder_closed = "+", folder_open = "-", folder_empty = "-", default = " " },
      },
    },
  },
}

-- ─────────────────────────────────────────────────────────────────
-- 設定完之後，你不用背任何東西：
--
--   按 <leader> 停一下   → 底部彈出「接下來能按什麼」，再按一鍵繼續鑽
--   在任何視窗按 g?      → 「這個視窗現在能按什麼」（含這個 buffer 專屬的鍵）
--   按 <leader>?         → 指令面板，用中文搜尋，Enter 直接執行
--                          （gdb / objdump / r2 那些終端指令也在裡面，
--                            Enter 丟進 :terminal 的命令列讓你改參數，不會偷跑）
--   :help ariadne        → 完整說明
--
-- keyhint 幫你綁好的鍵（節錄，完整清單按 :KeyList）：
--   <leader>mm / mx         專案鳥瞰（剛接手先按這個）/ 匯出成 markdown
--   <leader>ra / rl / rx    記一個點 / 軌跡清單 / 匯出讀碼筆記
--   <leader>ci / co / cc    誰呼叫我 / 我呼叫誰 / 開關呼叫鏈側欄
--   <leader>bl / bd / bx    掛上 binary / 反組譯游標下的符號 / 它的 xrefs
--   <leader>hh / hg / hf    hex 檢視 / 跳 offset / 搜尋位元組
--   <leader>ff / fg / fs    找檔案 / 全文搜尋 / 全專案找符號（要有 telescope）
--   <leader>gB / gh         這一行是哪個 commit 改的 / 這個檔逐 commit 看 diff（要有 gitsigns / diffview）
--   <leader>e / a           檔案樹 / 函式大綱（上面 spec 裡加的）
--   <leader>k / K           速查表選單 / 常駐側欄（跟著情境換）
--   ]r / [r                 上下一個軌跡點（]t/[t 是 nvim 內建的 :tnext/:tprev）
--
-- LSP 掛上後 ariadne 綁的跳轉鍵（只在那個 buffer、server 支援才有）：
--   gd / gD / gy            定義 / 宣告 / 型別定義，Ctrl-o 回來
--   grr / gri               引用 / 實作（nvim 內建，原樣保留）
--   K                       hover：函式說明與型別
--   <leader>vd / sd         右邊 / 下面開分割看定義
--
-- 這些你的 config 可能已經有了，重複設定沒關係（keyhint 不會蓋掉既有的鍵）：
--   vim.keymap.set("n", "]q", "<cmd>cnext<cr>zz")
--   vim.keymap.set("n", "[q", "<cmd>cprev<cr>zz")
