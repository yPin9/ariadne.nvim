# keyhint.nvim

> [ariadne.nvim](../README.md) 的一部分。安裝與整體設定見 [README](../README.md)；
> nvim 裡查 `:help keyhint`。

把鍵位提示放進畫面，不要放進腦袋。

## 為什麼

其他六個外掛加起來幾十個命令與鍵位。速查表（`:Cheat`）解決了「查得到」，
但沒解決「要先想起來去查」。keyhint 讓提示自己跳出來：

- **按下前綴鍵停頓一下** → 底部彈出「接下來能按什麼」，再按一鍵繼續往下鑽
- **任何視窗按 `g?`** → 跳出「這個視窗現在能按什麼」（含 buffer 專屬鍵位）
- **`<leader>?`** → 可搜尋、可執行的指令面板，連 gdb / objdump / r2 那些終端指令都在裡面

打得快的時候它完全不出現（vim 會直接匹配更長的鍵位），只有你猶豫時才跳出來。

## 安裝

```lua
require("ariadne").setup({ keyhint = { timeoutlen = 300 } })
```

> **重要**：keyhint 預設會**幫你把登錄表裡的動作綁成鍵位**（`apply_keymaps = true`），
> 所以其他六個外掛的 `keymaps` 請保持 `false`（預設值）。
> 這樣「畫面上寫的」和「按下去發生的」永遠是同一份資料，不會各寫各的。
> 已經被你自己綁走的鍵 keyhint 不會覆蓋。

## 三個入口

### 1. 前綴提示（主力）

按 `<leader>` 停頓一下：

```
╭─ <ldr>  ·  38 個動作 ──────────────────────────────────────────╮
│     r ▸ readtrail 讀碼軌跡        c ▸ callchain 呼叫鏈         │
│     b ▸ binlens 讀 binary         h ▸ hexpeek hex 檢視         │
│     f ▸ 找檔案 / 搜尋             q ▸ quickfix 工作清單        │
│     ? 　指令面板：這裡能做什麼    k 　速查表                   │
╰────────────────────────────── <Esc> 取消 · <BS> 退回上一層 ───╯
```

再按 `r`：

```
╭─ <ldr>r  readtrail 讀碼軌跡  ·  7 個動作 ─────────────────────╮
│     a 　記一個點                  A 　記一個點並輸入註記      │
│     l 　打開軌跡清單              n 　改這個點的註記          │
│     q 　整條軌跡灌進 quickfix     x 　匯出成 markdown 讀碼筆記│
│     C 　清空這個專案的軌跡                                    │
╰───────────────────────────────────────────────────────────────╯
```

預設監看的前綴：`<leader>` `g` `]` `[` `z`。
`<Esc>` 取消、`<BS>` 退回上一層、沒登錄過的鍵**原樣交還給 vim**（所以 `gg`、`zz` 照常）。

### 2. `g?` 情境說明

```
 這裡是：callchain 呼叫鏈側欄

 這個視窗專屬
   <CR>               跳到這個節點的呼叫點
   <Tab>              展開 / 收合這個節點
   d                  反轉方向（誰呼叫我 ↔ 我呼叫誰）
   ...
 前綴（按了會自己跳提示）
   <leader>…          前綴（38 個動作，按下去會跳提示）
 移動 / 跳轉與回溯 / 選一個結構 / 看與查
   Ctrl-o / Ctrl-i    jumplist 往回 / 往前（跨檔案，最重要的兩個鍵）
   vif / vaf          選函式內 / 整個函式（treesitter）
   ...
```

視窗專屬那段是直接讀 buffer-local 鍵位的 `desc`，所以你自己裝的外掛只要有寫 desc 也會出現。

### 3. `<leader>?` 指令面板

```
╭─ 這裡能做什麼  ·  12 項 ───────────────────────────────────────╮
│ ❯ ▸ :CallchainIn                誰呼叫這個函式（往上追） [<leader>ci]
│   ▸ :BinXrefs                   誰 call/jmp 到游標下的符號 [<leader>bx]
│   $ objdump -d --disassemble=foo prog   只反組譯 foo（需 symtab）
│   $ global -rx main             找所有 reference / caller
│   : :InspectTree                看目前檔案的語法樹
╰──── <CR> 執行 · <C-y> 複製 · <C-n>/<C-p> 上下 · <Esc> 關 ─────╯
```

用**中文說明**搜尋（空白分隔多關鍵字，全部命中才留下）。三種項目：

| 圖示 | 來源 | 按 `<CR>` 會怎樣 |
|---|---|---|
| `▸` | 登錄表的動作 | 直接執行 |
| `:` | 速查表裡的 nvim 命令 | 直接執行（有 `{參數}` 佔位就先放進命令列） |
| `$` | 速查表裡的終端指令 | 放進 `:terminal` 的命令列讓你改參數再按 Enter——**不會偷偷執行** |

終端指令來自 `cheatsheet.nvim` 的 gdb / binutils / radare2 / tags 四份，
所以你改速查表，面板跟著變。

## 命令

| 命令 | 做什麼 |
|---|---|
| `:KeyHint [前綴]` | 手動彈出提示（預設 `<leader>`） |
| `:KeyHelp` | 同 `g?` |
| `:KeyPalette` | 同 `<leader>?` |
| `:KeyList` | 列出所有登錄的鍵位 |

## 設定

```lua
require("keyhint").setup({
  builtin = true,                       -- 載入內建登錄內容
  prefixes = { "<leader>", "g", "]", "[", "z" },
  apply_keymaps = true,                 -- 幫你把有 cmd/fn 的項目綁成鍵位
  help_key = "g?",                      -- false = 不綁
  timeoutlen = 300,                     -- 提示延遲；nil = 不動你的設定
  border = "rounded",
  max_height = 14,
  icons = { group = "▸", action = " " },
  spec = {                              -- 你自己的項目
    { lhs = "<leader>n", group = true, desc = "筆記" },
    { lhs = "<leader>nn", desc = "打開筆記", cmd = "edit ~/notes/index.md" },
    { lhs = "<leader>nt", desc = "今天的筆記", fn = function() vim.cmd("edit ~/notes/" .. os.date("%F") .. ".md") end },
    { lhs = "<leader>nd", desc = "只顯示不綁", keys = "<leader>nd" },
  },
})
```

### 搭配外掛的內建項目

這些外掛**有裝才出現**，沒裝的不顯示也不綁（提示不寫按了沒用的鍵）。
用 lazy.nvim 管、還沒輪到載入的也算有裝。安裝方式見 [example-config.lua](../example-config.lua)。

| 外掛 | 鍵 | 做什麼 |
|---|---|---|
| [vim-fugitive](https://github.com/tpope/vim-fugitive) | `<leader>gs` | git 狀態 |
| | `<leader>gb` | 整個檔的 blame（每行誰改的） |
| | `<leader>gl` | 這個檔的提交歷史灌進 quickfix（`:0Gclog`） |
| [gitsigns.nvim](https://github.com/lewis6991/gitsigns.nvim) | `<leader>gB` | 這一行是哪個 commit 改的（含提交訊息） |
| | `<leader>gp` | 預覽游標所在的改動 |
| | `]h` / `[h` | 上 / 下一段改動 |
| [diffview.nvim](https://github.com/sindrets/diffview.nvim) | `<leader>gh` | 這個檔逐個 commit 看 diff |
| | `<leader>gH` | 整個專案逐個 commit 看 diff |
| | `<leader>gq` | 關掉 diffview |
| [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) | `<leader>ff` `fg` `fw` `fb` `fs` | 找檔案 / 全文 / 游標下的字 / buffer / 全專案符號 |

### entry 的欄位

| 欄位 | 說明 |
|---|---|
| `lhs` | 鍵位，用 `<leader>ra` 這種寫法 |
| `desc` | 中文說明（提示與面板顯示的就是這個） |
| `group` | `true` = 這是前綴群組不是動作 |
| `cmd` | 要執行的 ex 命令（不含冒號） |
| `fn` | 要執行的 lua 函式 |
| `keys` | 要送出的按鍵（給內建或別人已經綁好的鍵；預設 `doc_only`） |
| `doc_only` | 只顯示不綁鍵 |
| `cond` | `function() -> boolean`，false 就整條不出現（內建拿它判斷外掛裝了沒） |
| `mode` | `"n"`（預設）/ `"x"` / `{ "n", "x" }` |

同一個 `lhs` 重複註冊是**覆蓋**，所以要改內建的說明或行為，直接在 `spec` 裡寫同一個 lhs。

## 它是怎麼不打擾你的

- **打字快 → 不出現**：前綴鍵是一般 mapping，vim 會優先匹配更長的鍵位；只有你停頓超過
  `timeoutlen` 才輪到 keyhint。
- **按錯 → 不吃掉你的按鍵**：沒登錄過的鍵會連同前綴一起送回去：整串有人綁（例如你自己的 `gz`）
  就照綁的做，沒有就用 noremap 送，所以 `gg`、`zz`、`]]` 這些內建照常運作。
- **不搶你的鍵**：已經有 mapping 的 lhs 一律跳過，只把沒人用的綁上去。
- **執行時尊重既有 mapping**：`keys` 類型的項目會先查 `maparg`，有人綁過就呼叫那個
  mapping（例如你的 LSP `gd`），沒有才當內建鍵送出去。
- **LSP 跳轉鍵只在按得到時出現**：`gd`、`gy`、`<leader>vd` 這些由 `ariadne.navigation` 在 LSP
  掛上時綁（`:help ariadne-navigation`），提示也從同一份定義產生；目前的 buffer 沒有 LSP、
  server 不支援、或鍵被你拿走了，`g` 的提示、`g?`、`<leader>?` 都不會列。
  `gr` 在有 LSP 時是群組（`grr` / `gri` / `grn` / `gra`），沒有 LSP 時照內建的 `gr{字}` 送出去。

## API

```lua
local kh = require("keyhint")
kh.add({ { lhs = "<leader>zz", desc = "…", cmd = "…" } })   -- 加項目並立刻生效
kh.show("<leader>")     -- 手動彈提示
kh.help()               -- g? 的內容
kh.palette()            -- 指令面板

local registry = require("keyhint.registry")
registry.children({ "<leader>" })    -- 某層底下有什麼（純資料）
registry.actions()                   -- 所有動作
require("keyhint.help").context()    -- { title, sections }
require("keyhint.palette").filter(items, "位元組")
```

## 限制

- 前綴提示只認**登錄表裡的東西**。別的外掛自己綁的 `<leader>xx` 不會自動出現在提示裡
  （要嘛用 `spec` 補一條，要嘛看 `g?`——那裡讀的是真實的 buffer-local 鍵位）。
- 目前只做 normal 模式（`<leader>` 另外含 visual），operator-pending 沒做。
- 沒有 which-key.nvim 那些花俏功能（動態群組、註冊表同步、presets）。
  這裡是刻意的小：一份登錄表 + 三個入口，看得懂也改得動。
