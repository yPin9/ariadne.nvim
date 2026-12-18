# Changelog

格式參考 [Keep a Changelog](https://keepachangelog.com/zh-TW/1.1.0/)，
版號依 [Semantic Versioning](https://semver.org/lang/zh-TW/)。

## [Unreleased]

### 新增

- **第七個外掛 codemap**（`:Codemap`、`<leader>mm`）：剛接手專案時的第一眼。
  一個側欄列出用了哪些語言、入口點在哪（`main`、`module_init`、`__main__`、Go 的 `init`…，
  越像真正入口的越前面）、建置檔與 README、依行數排的目錄樹、git 歷史裡最常改的程式碼，
  以及根據這些給的「下一步」（例如 C 專案缺 `compile_commands.json` 就提醒 callchain 會追不到）。
  `<CR>` 跳過去、`a` 記進 readtrail 當起點、`Q` 灌 quickfix、`x` 匯出 `.codemap.md`。
- **互動教材** `tutorial/index.html`：瀏覽器裡的模擬 Neovim，八課（含 codemap 的「剛接手，先看全貌」），照任務實際按鍵練習。
  單一檔案，不用安裝、不用連網。
  - 新增「上一步」按鈕：按錯了或想再看一次，退回上一步（畫面一起退回），不用整課重來
  - 「查定義，再回得來」加上空白鍵 v d 在右邊開分割看定義、Ctrl-w 回原本的視窗，
    以及從 quickfix 跳過去之後用 Ctrl-o 回來
  - 要按 Ctrl-w 的步驟註明請點按鈕（瀏覽器裡實際按 Ctrl-w 會關掉分頁）
- **cheatsheet 常駐側欄**（`:CheatSide`、`<leader>K`）——浮動視窗按 `q` 就沒了，
  側欄則一直掛在旁邊，而且**內容跟著游標所在的視窗自動換**：
  反組譯與 hex 檢視顯示 `binutils`、原始碼與 quickfix 顯示 `nvim-reading`、
  terminal 跑 gdb / r2 就顯示對應那份。每個情境同時疊兩份
  （原生或外部工具那份在前，`myplugins` 在後）。
  側欄內 `<Tab>` 換一份會釘住、`a` 回自動、`f` 過濾、`]]` / `[[` 跳章節。
  對應設定在 `cheatsheet.config.side`（`width` / `position` / `context` /
  `terminal` / `default`）。

- **callchain 分得出呼叫與註冊**：`.read = my_read`、`set_cb(my_read)` 這類
  函式指標 / callback 標成 `◇` 並附上那一行原始碼，不再混在 caller 裡（C/C++）
  或完全看不到（Python）。樹視窗新增 `r` 鍵，設定新增 `references`。

- **callchain 的 Python 支援**（pyright / basedpyright，用真的 pyright 驗證過）：
  - 游標停在 `def`、decorator 或函式內部也追得到（pyright 只認名字，以前會說「游標下沒有可以追的符號」）
  - 往上追 `__init__` 改追它的 class，因為 `Store(path)` 算在 class 身上，以前永遠是空的
  - `@app.route(...)`、`@register(...)` 這類註冊用的 decorator 列成 `◇`，鏈不再無聲無息斷掉
  - class 出現在型別標註裡不再列成引用
  - 只裝了 pylsp / jedi 時，錯誤訊息直接說要換成 pyright，不再問「clangd 起來了嗎？」
- **裝好就能跨檔案跳**（`ariadne.navigation`）：LSP 掛上時在那個 buffer 綁
  `gd` 定義、`gD` 宣告、`gy` 型別定義、`K` hover、`<leader>vd` / `<leader>sd` 右邊 / 下面開分割看定義；
  `grr` / `gri` 用 nvim 內建的、不重綁。以前這些只寫在 `example-config.lua`，用 `install.sh` 裝的人
  按 `gd` 只會跳到檔內第一次出現的地方。
  - 只綁 server 支援的功能；同一個 buffer 有好幾個 client 時任何一個支援就綁，`LspDetach` 後才拿掉
  - 你或別的外掛綁過的鍵不動（`override_existing = true` 才蓋），只拿掉自己綁的
  - help、terminal、hexpeek、binlens 這些視窗不綁；不限 clangd / pyright，任何 LSP 都能用
  - 分割看定義等 server 回來才開視窗：找不到不留空視窗，好幾個定義時讓你選
  - 設定 `navigation = { keymaps = { definition = "gd", … } }`，單一個設 false 或 `navigation = false` 關掉
  - keyhint 的提示（`g` / `<leader>` 停一下、`g?`、`<leader>?`）從同一份定義產生，只顯示這個 buffer 真的按得到的；
    `gr` 前綴在有 LSP 時是群組（grr / gri / grn / gra 只在 server 支援時出現）
  - e2e 用真的 pyright / clangd 驗證：零設定下 `gd` 從 `main.py` 跳到 `utils.py`、`main.c` 跳到 `parse.c`，
    `Ctrl-o` 回來，`<leader>vd` 開分割
- **一鍵安裝就能追 C 與 Python**：
  - `install.sh` 會裝 Python 的 LSP（有 npm 就裝 pyright，沒有就用 pipx 裝自帶 Node 的 basedpyright），
    結束前確認 callchain 找得到 server。裝過了再跑一次就是更新。
  - ariadne 找得到 clangd / pyright / basedpyright 就自動啟用，不用再自己寫 `vim.lsp.config`。
    以前 `install.sh` 產生的設定沒有啟用任何 LSP，裝完 callchain 什麼都追不到。
    你自己啟用過的不碰；`setup({ lsp = false })` 關掉。
  - CI 在全新的 `ubuntu:24.04` 容器與有 Node 的機器上各跑兩次 `install.sh`，再用裝好的
    clangd / pyright 實際追一次 C 與 Python 的呼叫鏈。
- **callchain 不再鑽進專案外的程式碼**：往下追時標準庫、`site-packages`、系統標頭的節點照樣列出（淡色），
  但不自動展開，要看按 `<Tab>`。以前往下追一個用了 `threading.Thread` 的函式，一半的節點是 `threading.py`。
  設定新增 `expand_external`。同一個呼叫點的多載（`print`）只列一次。

- **keyhint 認得 git 外掛**：裝了 vim-fugitive / gitsigns.nvim / diffview.nvim，
  `<leader>g` 底下就出現對應的鍵（blame、這一行是哪個 commit 改的、這個檔的提交歷史、
  逐 commit 看 diff），`]h` / `[h` 跳改動。沒裝的不顯示也不綁；
  lazy.nvim 管著但還沒載入的也認得。
- **example-config 加入搭配外掛**：fugitive、gitsigns、diffview（看「這段為什麼長這樣」），
  以及 nvim-bqf（quickfix 移到哪筆就預覽哪裡，callchain / readtrail / binlens 的結果都受惠）。

- **CI**：GitHub Actions 在 Linux（Neovim 0.12.0 與 stable）和 macOS 上跑測試。

### 修正

- keyhint：在 Python 檔按 `]` 停一下、跳出提示後再按 `]`（或 `]m`），報
  `E81: Using <SID> not in a script context`、游標不動。Python 內建的 `]]` 是用 `<SID>` 綁的，
  keyhint 把它原樣送出去；現在換成 `<SNR>{編號}_` 再送，`<expr>` 的鍵位也先算出結果。
- keyhint：停頓後按了提示裡沒有的鍵（例如你自己綁的 `gz`），以前一律當內建鍵送出去；
  現在整串有人綁就照綁的做。指令面板（`<leader>?`）以前只在第一次打開時算一次哪些項目能用，
  現在每次打開都依目前的 buffer 重算；從面板執行跳轉後不會停在插入模式。
- `install.sh` 以 root 執行時（容器、雲端 VM）從來沒裝成任何 apt 套件：`$SUDO` 是空的，
  `DEBIAN_FRONTEND=...` 被當成指令名稱，錯誤又被吞掉。現在裝失敗會警告。
- `install.sh` 在沒有 curl 的最小系統（容器、新開的 VM）上第一步就失敗：下載 Neovim 要 curl，但 curl 排在後面才裝。
- **hexpeek 第二次 patch 會蓋掉原檔的備份**：既有的 `.bak` 不再覆蓋。
- **兩個 nvim 同時開時，readtrail 的記號會互相蓋掉**：存檔前先合併磁碟上的改動。
- **readtrail 的記號檔壞掉時會被當成空的覆蓋掉**：改成另存並警告。
- **readtrail 的點在 `git pull`、切分支之後不再指錯行**：記點時多存前後各兩行，
  打開檔案、清單、quickfix、匯出時重新核對。認不出來就標 `⚠ 可能已失效`，不猜。
- readtrail 在有未存檔修改時重畫，會把已經跟著飄的點打回舊行號。
- **xrefs 的 quickfix 跳得到地方了**：原本每一筆都指向 binary 的第 1 行，
  現在 `<CR>`、`]q` 會打開呼叫者的反組譯，游標停在那條 call/jmp 上。
- **`:BinStrings` 與 `:HexFindAll` 的 quickfix 也跳得到地方了**：
  `<CR>`、`]q` 會打開 hex 檢視，游標停在那個位元組上，不再打開原始 binary。
- keyhint 更新提示視窗時，在 Neovim 0.11 上因 `noautocmd` 報錯。

### 移除

- **`x86-64` 速查表**。內建速查表從七份變六份。想留著的話，把它放進自己的資料夾即可
  （`require("cheatsheet").setup({ dirs = { "~/notes/cheats" } })`），
  內容可從 git 歷史取回：`git show f7d7069:cheats/x86-64.md`。

## [0.1.0] - 2026-08-24

第一版。六個外掛從 Learning-with-Claude 的 `dev_tools/nvim_plugins/` 獨立出來成為本專案。

### 新增

- **readtrail** — 讀碼軌跡外化：標點＋註記＋tag、順序可搬、extmark 讓行號跟著檔案編輯飄、
  per-project JSON 持久化（原子寫入）、灌 quickfix、匯出帶程式碼片段的 markdown 讀碼筆記。
- **callchain** — LSP call hierarchy 遞迴展開成側欄樹：跳到真正的呼叫點、`<Tab>` 懶展開、
  遞迴偵測與節點上限、方向反轉、整棵樹或單一條鏈灌 quickfix、匯出 markdown。
  LSP 請求層抽成可注入的 provider。
- **hexpeek** — 分頁 hex 檢視（對齊 `hexdump -C` 排版）、winbar 即時 offset、
  游標位元組多型別解讀（u8/bits/u16/u32/u64/f32/f64＋字串，含大小端）、
  支援 `??` 萬用的 signature 搜尋（分塊掃描，跨區塊邊界安全）、
  自行解析 ELF header 與 20＋ 種檔案 magic、帶 `.bak` 備份的 `:HexPatch`。
- **binlens** — 在 nvim 內驅動 readelf/objdump/nm/strings：符號表可過濾、
  反組譯可「跟著 call 走」與退回、xrefs、strings 帶 offset 與虛擬位址、
  section 表與 ELF header、虛擬位址↔檔案 offset 換算（接 hexpeek）。
  strip 過的檔案自動退回 `.dynsym`，並改用位址範圍反組譯；動態符號的版本後綴正規化。
- **cheatsheet** — 浮動視窗速查表與關鍵字過濾，內建七份：
  `nvim-reading` / `gdb` / `binutils` / `radare2` / `tags` / `x86-64` / `myplugins`；
  可指向自己的 markdown 資料夾，同名覆蓋內建。
- **keyhint** — which-key 風格前綴提示（`<leader>` `g` `]` `[` `z`）、
  `g?` 情境說明（讀真實 buffer-local 鍵位的 desc）、
  `<leader>?` 可搜尋可執行的指令面板（含速查表裡的終端指令，Enter 丟進 `:terminal`
  命令列不偷跑）。一份登錄表同時餵提示與實際鍵位；只綁沒人用的鍵，
  被既有鍵位擋掉時提示會改成顯示實際行為。
- **ariadne** — 一次設定六個外掛的入口（`require("ariadne").setup{}`），可個別停用。
- vimdoc 說明（`:help ariadne`）、Makefile、實機 demo 腳本、380 個斷言的 headless 測試。

[Unreleased]: https://example.com/compare/v0.1.0...HEAD
[0.1.0]: https://example.com/releases/v0.1.0
