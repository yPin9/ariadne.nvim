# Neovim 讀碼鍵位

> 讀大型 codebase 用得到的鍵位。每行一件事，方便用 `f` 過濾。

## 基本移動

- `w` / `b` / `e`          下一個詞首 / 上一個詞首 / 詞尾
- `W` / `B` / `E`          以空白分隔的「大詞」（含標點，跳 `foo->bar` 一整塊）
- `0` / `^` / `$`          行首 / 第一個非空白 / 行尾
- `f{char}` / `t{char}`    跳到本行下一個字元 / 它前面一格；`;` 重複、`,` 反向
- `%`                      跳到配對的括號（讀巢狀 if / 大函式必備）
- `{` / `}`                上/下一個空行（段落＝通常是一個小邏輯塊）
- `H` / `M` / `L`          畫面上 / 中 / 下
- `gg` / `G` / `{n}G`      檔頭 / 檔尾 / 第 n 行
- `zz` / `zt` / `zb`       把游標行捲到畫面中 / 上 / 下

## Text object（選一個結構）

- `ci(` `ci{` `ci[`        改括號內容（讀碼時多用 `v` 版本選起來看範圍）
- `vi{` / `va{`            選 block 內 / 含大括號
- `vip` / `vap`            選段落
- `vif` / `vaf`            選函式內 / 整個函式（需 treesitter-textobjects）
- `via` / `vaa`            選參數 / 含逗號（treesitter）
- `vi"` `vi'` `` vi` ``    選字串內容
- `v` + `i` + `t`          選 HTML/XML tag 內容

## 跳轉與回溯（讀碼命脈）

- `Ctrl-o` / `Ctrl-i`      jumplist 往回 / 往前（跨檔案，最重要的兩個鍵）
- `` `` ``                 跳回上一個位置（跳之前那裡）
- `` `. ``                 跳到最後一次編輯處
- `Ctrl-^`                 在目前與上一個 buffer 之間切換
- `gd` / `gD`              區域宣告 / 全域宣告（無 LSP 時的內建版本；有 LSP 時見下面）
- `Ctrl-w h/j/k/l`         切到左 / 下 / 上 / 右邊的視窗
- `*` / `#`                跳到游標下這個字的下/上一次出現
- `:jumps`                 看整條 jumplist
- `''`                     回到跳轉前那一行行首

## 搜尋

- `/pat` `?pat`            向下 / 向上搜尋；`n` / `N` 下一個 / 上一個
- `:noh`                   清掉搜尋高亮
- `\<word\>`               全字比對（避免 `len` 命中 `length`）
- `\v`                     very magic：正則不用一直跳脫（`\v(foo|bar)`）
- `:%s/pat//gn`            只數有幾個命中，不改動任何東西
- `:g/pat/#`               列出所有含 pat 的行與行號（快速鳥瞰）
- `:vimgrep /pat/ **/*.c`  內建全專案搜尋（慢，通常用 ripgrep 取代）
- `:grep pat`              走 `grepprg`（設成 `rg --vimgrep` 後結果進 quickfix）

## Buffer / window / tab

- `:ls` / `:b {n}`         列出 buffer / 跳到第 n 個
- `:bn` / `:bp` / `:bd`    下一個 / 上一個 / 關掉
- `Ctrl-w s` / `Ctrl-w v`  水平 / 垂直分割
- `Ctrl-w h j k l`         在視窗之間移動
- `Ctrl-w H J K L`         把目前視窗搬到最左/下/上/右
- `Ctrl-w o`               只留目前這個視窗
- `Ctrl-w =` / `_` / `|`   等寬 / 最大高 / 最大寬
- `:tabnew` / `gt` / `gT`  新分頁 / 下一個 / 上一個

## Marks / folds / 捲動

- `m{a-z}` / `` `{a-z} ``  設檔案內 mark / 跳過去
- `m{A-Z}` / `` `{A-Z} ``  設全域 mark（跨檔案，攻堅大 repo 好用）
- `:marks`                 列出所有 mark
- `zf` / `zo` / `zc`       建立 / 開 / 關 fold
- `zR` / `zM`              全部展開 / 全部收合
- `Ctrl-d` / `Ctrl-u`      下 / 上半頁
- `Ctrl-e` / `Ctrl-y`      捲一行（游標不動，讀長函式很順）

## Quickfix / location list

- `:copen` / `:cclose`     開 / 關 quickfix
- `:cnext` / `:cprev`      下一筆 / 上一筆（建議綁 `]q` / `[q`）
- `:cfirst` / `:clast`     第一筆 / 最後一筆
- `:cdo s/a/b/g`           對 quickfix 每一筆執行命令
- `:lopen` / `:lnext`      location list 版本（每個視窗一份）
- `:colder` / `:cnewer`    在歷史的 quickfix 清單之間切換（找回上一次搜尋結果）

## LSP（clangd 等）

- `gd` / `gD`              定義 / 宣告（ariadne 在 LSP 掛上時綁好；Ctrl-o 回來）
- `grr`                    所有 reference（nvim 內建）
- `gri`                    實作（nvim 內建）
- `gy` / `grt`             型別定義（ariadne / nvim 內建）
- `K`                      hover 文件與型別
- `<leader>vd` / `sd`      右邊 / 下面開分割看定義，原本的視窗不動
- `<leader>ds`             document symbol（這個檔有什麼）
- `<leader>ws`             workspace symbol（全專案找符號）
- `<leader>ci` / `co`      incoming / outgoing calls（誰呼叫我 / 我呼叫誰）
- `]d` / `[d`              下 / 上一個診斷
- `:LspInfo`               哪些 client attach 了、根目錄在哪
- `:checkhealth lsp`       LSP 沒反應時第一個跑的指令

## Treesitter

- `:InspectTree`           看目前檔案的語法樹
- `:Inspect`               看游標下的 highlight group / capture
- `]f` / `[f`              下 / 上一個函式（textobjects move）
- `<CR>` / `<BS>`          incremental selection 擴大 / 縮小
- `:TSUpdate`              更新 parser
- `:TSInstallInfo`         看哪些語言的 parser 裝了

## Tags 後備（沒有 compile_commands.json 時）

- `Ctrl-]`                 跳到 tag 定義
- `Ctrl-t`                 從 tagstack 跳回
- `g Ctrl-]`               有多個候選時列出來選
- `:tag {name}` / `:tn`    跳到符號 / 下一個同名候選
- `:tags`                  看 tagstack
- `:ts {name}`             列出所有同名 tag

## 診斷卡住時

- `:messages`              看剛剛閃過去的訊息
- `:checkhealth`           全面體檢（treesitter / lsp / provider）
- `:verbose map <key>`     這個鍵是被誰綁走的
- `:verbose set opt?`      這個選項是被哪個檔設定的
- `:scriptnames`           載入了哪些 script（找設定衝突）
- `nvim --clean`           不載任何 config 開一份乾淨的，二分法找問題
- `:lua= vim.inspect(x)`   印出 Lua 值
