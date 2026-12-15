# 這套 plugin 自己的命令與鍵位

> codemap / readtrail / callchain / hexpeek / binlens / cheatsheet / keyhint 七個的完整介面。
> 記不起來也沒關係：按 `<leader>` 停一下會自己跳提示，任何視窗按 `g?` 看當下能按什麼。

## codemap — 剛接手專案，先看全貌

- `:Codemap [dir]`                   打開鳥瞰：語言、入口點、建置與說明、目錄、最常改的程式碼、下一步
- `:Codemap!`                        重新掃描（平常有快取）
- `:CodemapQf`                       入口點、熱點、建置檔灌進 quickfix
- `:CodemapExport [path]`            匯出 markdown（預設 `.codemap.md`）
- 鳥瞰視窗內：`<CR>` 開檔 / 展開目錄 · `p` 預覽 · `<Tab>` 展開 · `a` 記進 readtrail · `Q` 灌 qf · `x` 匯出 · `R` 重掃 · `]]`/`[[` 跳段落 · `q` 關
- 鍵位（keyhint 綁的）：`<leader>mm` 鳥瞰 · `<leader>mr` 重掃 · `<leader>mq` quickfix · `<leader>mx` 匯出

## readtrail — 讀碼軌跡外化

- `:ReadtrailAdd`                    記下游標所在位置
- `:ReadtrailAdd 這裡開始解析`       記下並附註記
- `:ReadtrailAdd +entry main 入口`   `+tag` 開頭可以指定 tag
- `:ReadtrailList`                   開軌跡清單（浮動視窗）
- `:ReadtrailNote [文字]`            改註記（不帶參數會跳輸入框）
- `:ReadtrailQf`                     整條軌跡灌進 quickfix
- `:ReadtrailExport [path]`          匯出 markdown 讀碼筆記
- `:ReadtrailNext` / `:ReadtrailPrev`  在軌跡點之間跳
- `:ReadtrailClear`                  清空這個專案的軌跡
- 清單視窗內：`<CR>` 跳 · `o` 分割開 · `dd` 刪 · `r` 改註記 · `t` 改 tag · `J`/`K` 調順序 · `Q` 灌 quickfix · `x` 匯出 · `q` 關
- 鍵位（keyhint 綁的）：`<leader>ra` 記點 · `<leader>rA` 帶註記 · `<leader>rl` 清單 · `<leader>rn` 改註記 · `<leader>rq` quickfix · `<leader>rx` 匯出 · `<leader>rC` 清空 · `]r`/`[r` 跳點

## callchain — call hierarchy 展開成樹

- `:CallchainIn [深度]`              誰呼叫游標下這個函式
- `:CallchainOut [深度]`             這個函式呼叫了誰
- `:CallchainToggle`                 開關側欄
- `:CallchainQf`                     整棵樹灌 quickfix
- `:CallchainExport [path]`          匯出 markdown
- 樹視窗內：`<CR>` 跳到呼叫點 · `p` 跳但焦點留著 · `<Tab>` 展開/收合 · `r` 非呼叫的引用（函式指標，標 `◇`） · `d` 換方向 · `Q` 整棵→qf · `P` 這條鏈→qf · `y` 複製鏈 · `x` 匯出 · `q` 關
- 鍵位（keyhint 綁的）：`<leader>ci` 誰呼叫我 · `<leader>co` 我呼叫誰 · `<leader>cI` 追 5 層 · `<leader>cc` 開關側欄 · `<leader>cq` 整棵→qf · `<leader>cx` 匯出
- 需要 LSP（clangd 等）有支援 call hierarchy；沒有 `compile_commands.json` 就退回 gtags

## hexpeek — hex 檢視與位元組解讀

- `:HexPeek [file]`                  用 hex 檢視開檔（省略 = 目前 buffer）
- `:HexGoto 0x1f6`                   跳到某個 offset
- `:HexFind 7f 45 4c 46`             搜尋位元組
- `:HexFind e8 ?? ?? ?? ??`          `??` 是萬用位元組（signature 掃描）
- `:HexFind "/bin/sh"`               搜字串
- `:HexFindAll <pattern>`            所有命中灌 quickfix
- `:HexInfo`                         檔案格式資訊（ELF header 等）
- `:HexInspect`                      解讀游標位元組
- `:HexPatch 0x1f6 90 90`            改寫位元組（預設先備份 .bak）
- `:HexReload`                       patch 後重讀
- hex buffer 內：`K` 解讀 · `gi` 檔案資訊 · `go` 跳 offset · `s` 搜尋 · `n` 下一個命中 · `]p`/`[p` 換頁 · `gg`/`G` 檔頭/檔尾 · `q` 關
- 鍵位（keyhint 綁的）：`<leader>hh` 開 hex · `<leader>hg` 跳 offset · `<leader>hf` 搜位元組 · `<leader>hi` 檔案資訊 · `<leader>hk` 解讀游標位元組
- winbar 會即時顯示游標所在的 offset

## binlens — nvim 裡跑 binutils

- `:BinLens [file]`                  掛上一個 binary 並開符號表
- `:BinSymbols [過濾字串]`           符號表
- `:BinDisasm <符號 | 0x位址>`       反組譯
- `:BinSections` / `:BinHeader`      section 表 / ELF header
- `:BinStrings [最小長度]`           strings 灌 quickfix（帶檔案 offset 與虛擬位址）
- `:BinXrefs <符號 | 0x位址>`        誰 call/jmp 到這裡
- `:BinHex <符號 | 0x位址>`          位址換算成檔案 offset 並跳進 hexpeek
- 符號表內：`<CR>` 反組譯 · `x` 跳 hex · `X` xrefs · `f` 過濾 · `y` 複製名字 · `q` 關
- 反組譯內：`<CR>` 跟著 call 走 · `<BS>` 退回 · `x` 這行的位元組 · `X` 誰跳到這 · `s` 回符號表
- 鍵位（keyhint 綁的）：`<leader>bl` 掛上 binary · `<leader>bs` 符號表 · `<leader>bd` 反組譯游標下的符號 · `<leader>bx` 它的 xrefs · `<leader>bh` 跳 hex · `<leader>be` sections · `<leader>bH` header · `<leader>bt` strings
- strip 過的檔案會自動改用 `.dynsym`，並用位址範圍反組譯

## cheatsheet — 速查表

- `:Cheat`                           選單
- `:Cheat gdb`                       直接開某一份
- `:Cheat gdb break`                 開並過濾關鍵字
- `:CheatList`                       列出全部
- `:CheatEdit <name>`                編輯某一份（改成你自己的版本）
- `:CheatReload`                     重新掃描資料夾
- `:CheatSide`                       常駐側欄，內容跟著情境自動換（再一次關掉）
- `:CheatSide gdb`                   側欄釘住某一份
- `:CheatSideClose`                  關掉側欄
- 浮動視窗內：`f` 過濾 · `F` 清除過濾 · `<Tab>`/`<S-Tab>` 換一份 · `e` 編輯 · `q` 關
- 側欄內：`<Tab>`/`<S-Tab>` 換一份（會釘住）· `a` 回自動 · `f` 過濾 · `F` 清除過濾 · `]]`/`[[` 跳章節 · `e` 編輯 · `q` 關
- 側欄情境：原始碼與 quickfix -> `nvim-reading`；反組譯 / hex / 符號表 -> `binutils`；terminal 跑 gdb -> `gdb`。每個情境都再疊一份 `myplugins`
- 內建：`nvim-reading` `gdb` `binutils` `radare2` `tags` `myplugins`
- 加自己的：`require("cheatsheet").setup({ dirs = { "~/notes/cheats" } })`
- 鍵位（keyhint 綁的）：`<leader>k` 開速查表選單 · `<leader>K` 開關常駐側欄

## keyhint — 不用背，提示自己跳出來

- `<leader>` 停一下          底部彈出「接下來能按什麼」，再按一鍵往下鑽
- `<Esc>` / `<BS>`           取消 / 退回上一層；沒登錄的鍵原樣交還給 vim（`gg`、`zz` 照常）
- `g?`                       這個視窗現在能按什麼（含 buffer 專屬鍵位）
- `<leader>?`                指令面板：中文搜尋、Enter 執行
- `:KeyHint [前綴]`          手動彈提示 · `:KeyHelp` 同 g? · `:KeyPalette` 同 `<leader>?`
- `:KeyList`                 列出所有登錄的鍵位
- 面板內：`<CR>` 執行 · `<C-y>` 複製 · `<C-n>`/`<C-p>` 上下 · `<Esc>` 關
- 面板的三種項目：`▸` nvim 動作（直接跑）· `:` nvim 命令（直接跑）· `$` 終端指令（丟進 `:terminal` 命令列讓你改參數）
- 加自己的東西：`require("keyhint").setup({ spec = { { lhs = "<leader>nn", desc = "打開筆記", cmd = "edit ~/notes/index.md" } } })`

## 七個怎麼串起來用

- 剛接手：`:Codemap` 看全貌 → 入口按 `a` 記進 readtrail 當起點
- 讀 source：`callchain` 追鏈 → `readtrail` 記關鍵點 → `:ReadtrailExport` 產筆記
- 讀 binary：`binlens` 找符號 → 反組譯跟著 call 走 → `x` 跳 `hexpeek` 看原始位元組
- 兩邊共用：命中都灌 quickfix，用 `]q` / `[q` 走完
- 忘記鍵位：按 `<leader>` 等它跳出來，或 `g?`
- 忘記外部工具指令：`<leader>?` 搜尋，或 `:Cheat gdb`
