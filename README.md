# ariadne.nvim

> 阿里阿德涅給了忒修斯一團線，讓他從迷宮裡走得出來。

六個外掛，一個目的：**讀懂陌生的 codebase 與 binary**。純 Lua、零外部 Lua 依賴、
在 WSL nvim 0.12.4 上 headless 真跑驗證（380 個斷言）。

| 外掛 | 一句話 | 補的是哪個洞 |
|---|---|---|
| [readtrail](./docs/readtrail.md) | 讀碼軌跡外化：標點 + 註記 + 排序 + 匯出 markdown 筆記 | harpoon 只管「常用檔切換」，沒有「這次攻堅的線索鏈」 |
| [callchain](./docs/callchain.md) | LSP call hierarchy 遞迴展開成可走的樹，跟著 call 跳、匯出 | 內建 `incoming_calls` 只給一層丟 quickfix |
| [hexpeek](./docs/hexpeek.md) | 分頁 hex 檢視 + 位元組多型別解讀 + `??` 萬用搜尋 + patch | `:%!xxd` 會把整個檔灌進 buffer，也沒有 offset/型別概念 |
| [binlens](./docs/binlens.md) | nvim 內跑 readelf/objdump/nm/strings，符號表、反組譯、xrefs、位址↔offset | 逆向時一直在 nvim 和終端之間切換 |
| [cheatsheet](./docs/cheatsheet.md) | 浮動視窗速查表，內建 7 份（nvim 讀碼鍵位 / gdb / binutils / radare2 / tags / x86-64 / 本套） | 卡住的常常不是觀念，是「那個指令怎麼打」 |
| [keyhint](./docs/keyhint.md) | which-key 風格前綴提示 + `g?` 情境說明 + `<leader>?` 可執行指令面板 | 速查表要「想起來去查」；提示應該自己出現 |

前兩個服務**讀 source**，中間兩個服務**讀 binary**，最後兩個服務**你的記性**——
`cheatsheet` 是你主動去查，`keyhint` 是它主動跳出來。

## 安裝

一個 repo、一行 spec，六個外掛一起進來（也可以只挑幾個）。

**lazy.nvim**

```lua
{
  "ariadne.nvim",                     -- 本機開發的話寫 dir = "/path/to/ariadne.nvim"
  config = function()
    require("ariadne").setup({
      keyhint = { timeoutlen = 300 },
      readtrail = { context_lines = 4 },
      -- disable = { "binlens" },     -- 不想載的
    })
  end,
}
```

**packer / vim-plug / 手動**

```lua
vim.opt.rtp:prepend("/path/to/ariadne.nvim")
require("ariadne").setup({})
```

六個外掛也可以各自單獨用，不透過 `ariadne`：

```lua
require("hexpeek").setup({})
require("readtrail").setup({ keymaps = true })
```

完整整合範例（含建議設定與說明）：[example-config.lua](./example-config.lua)

> **鍵位交給 keyhint 綁**（`apply_keymaps = true`，預設開），所以其他外掛的 `keymaps`
> 保持預設的 `false`——這樣「提示上寫的」和「按下去發生的」永遠是同一份資料。
> 不想用 keyhint 就把各外掛的 `keymaps = true` 打開，各綁各的。

## 環境需求

- **Neovim 0.12+**（用到 `vim.uv`、`vim.system`、`vim.fs.joinpath`、winbar `%{% %}`、float 的 `footer`）
- **callchain** 需要支援 call hierarchy 的 LSP（C/C++ 用 clangd，要有 `compile_commands.json`）
- **binlens** 需要 binutils（`readelf` `objdump` `nm` `strings`；Ubuntu: `apt install binutils`）
- 其他四個零依賴（keyhint 的指令面板會用 cheatsheet 的速查表，沒有就只列 nvim 動作）

## 不用背指令

```
按 <leader> 停一下   →  底部彈出「接下來能按什麼」，再按一鍵繼續往下鑽
在任何視窗按 g?      →  「這個視窗現在能按什麼」（含這個 buffer 專屬的鍵）
按 <leader>?         →  指令面板，用中文搜尋、Enter 直接執行
                        （gdb / objdump / r2 那些終端指令也在裡面，
                          Enter 丟進 :terminal 的命令列讓你改參數，不會偷跑）
```

nvim 裡也查得到：`:help ariadne`、`:help readtrail`、`:help hexpeek` …

## 三條工作流

**讀 source**

```
telescope 找到入口
  → gd / gr 跳定義與 reference
  → :CallchainIn 3        誰最後觸發了這個函式（遞迴三層）
  → <CR> 跟著鏈跳，看懂一層就 :ReadtrailAdd +key 記一筆
  → :ReadtrailExport      產出一篇帶程式碼片段的讀碼筆記
```

**讀 binary**

```
:BinLens ./prog           掛上 binary，開符號表
  → f 過濾找到目標函式
  → <CR> 反組譯，<CR> 再跟著 call 往下走，<BS> 退回
  → X 看誰呼叫它（xrefs）
  → x 跳進 hexpeek 看那幾個 byte 長什麼樣
  → :HexFind e8 ?? ?? ?? ??  掃 signature
  → :HexPatch 0x1f6 90 90    改掉判斷（自動備份 .bak）
```

**忘記怎麼用**：`<leader>` 等它跳出來 · `g?` 看當下 · `<leader>?` 搜尋並執行

兩條讀碼流水線的結果都會灌進 quickfix，用 `]q` / `[q` 走完。

## 看 demo（不用裝就能看）

```bash
./demo.sh              # 六個外掛全跑一遍
./demo.sh keyhint      # 只看某一段
make demo              # 同上
```

headless 載入六個外掛、真的渲染，把每個視窗的實際內容印在終端。素材是臨時建的假專案
加上系統上真的 ELF，跑完自己清掉。

## 測試

```bash
./tests/run.sh              # 全跑
./tests/run.sh hexpeek      # 只跑一個
make test
```

跑在真的 nvim 上（不是 mock），`XDG_DATA_HOME` 導到暫存目錄，不會弄髒你的環境。

```
binlens    75 passed
callchain  52 passed
cheatsheet 41 passed
hexpeek    77 passed
keyhint    85 passed
readtrail  50 passed
ALL GREEN                  (380 個斷言)
```

測試素材用系統上真的東西：`binlens` 拿 libc 與 `/bin/true`（順便驗 strip 過的檔案怎麼處理），
`hexpeek` 拿 nvim 自己的 ELF，`callchain` 用可注入的假 LSP provider（不需要真的跑 clangd），
`keyhint` 把 `getcharstr` 換成假的按鍵佇列，所以連互動迴圈（往下鑽 / `<BS>` 退回 /
按錯鍵交還給 vim）都測得到。

## 設計上的幾個決定

- **不依賴 plenary / telescope / which-key**：只用 nvim 內建 API。要接 telescope 的話，
  各外掛的 `list()` / `lines()` 都是純資料函式，包一層 picker 很容易。
- **邏輯與 UI 分開**：核心模組都能在沒有視窗的情況下呼叫（測試就是這樣跑的）。
- **能被注入**：`callchain.lsp.provider`（不必真的起 clangd）、`binlens.tools.names`
  （交叉編譯工具鏈）、`keyhint.popup.getchar` / `.feed`（互動迴圈才測得起來）。
- **提示不騙人**：keyhint 只綁沒人用的鍵；被既有鍵位（含 nvim 0.11+ 內建預設）擋掉時，
  提示會改成顯示「實際會發生的事」，從提示選它也會執行既有的那個 mapping。
- **破壞性操作要留退路**：`hexpeek` 的 patch 預設先備份 `.bak`，`readtrail` 的清空要二次確認。

## 已知限制

- `callchain` 的展開受 LSP 品質限制：clangd 對巨集內的呼叫、函式指標、虛擬函式的 caller
  常常追不到。追不到時退回 `binlens` 的 xrefs 或 gtags。
- `binlens` 的位址↔offset 換算只支援 ELF；`objdump` / `nm` 那幾條路徑本身跨格式。
- `hexpeek` 是唯讀檢視 + 明確的 `:HexPatch`，不支援像編輯文字那樣改 hex 再存檔（刻意的）。
- `keyhint` 的前綴提示只認自己的登錄表；別的外掛自己綁的鍵不會出現在提示裡
  （但 `g?` 讀的是真實 buffer-local 鍵位，那裡看得到）。
- Windows 原生 nvim 沒測過（開發與驗證都在 WSL）。路徑處理走 `vim.fs`，理論上可行。

## 授權

MIT，見 [LICENSE](./LICENSE)。
