# ctags / GNU Global / ripgrep 速查

> 專案編不起來、沒有 `compile_commands.json` 時，靠索引也能導航。

## ctags

- `ctags -R .`                          遞迴建立 tags 檔
- `ctags -R --languages=C,C++ .`        限定語言
- `ctags -R --fields=+niazS .`          帶行號/繼承/存取/簽名（nvim 顯示更有用）
- `ctags -R --exclude=build --exclude=.git .`   排除目錄
- `ctags -R -f ~/.cache/tags/proj .`    tags 放外面，不弄髒 repo
- `ctags --list-languages`              支援哪些語言
- `ctags -R --kinds-C=+p .`             連函式原型也收

## nvim 用 tags

- `:set tags=./tags;,tags`              往上找 tags 檔
- `Ctrl-]`                              跳到定義
- `Ctrl-t`                              跳回來（tagstack）
- `g Ctrl-]`                            多個候選時列出來選
- `:tag foo` / `:tselect foo`           跳到 / 列出所有同名
- `:tnext` / `:tprev`                   下一個 / 上一個候選
- `:tags`                               看 tagstack
- `:ptag foo`                           在預覽視窗開定義（不離開現在的位置）

## GNU Global（gtags）

- `gtags`                               在專案根目錄建索引（GTAGS/GRTAGS/GPATH）
- `gtags -v`                            看它在做什麼
- `global -x main`                      找定義（`-x` 帶行號與內容）
- `global -rx main`                     找所有 reference / caller
- `global -sx SYMBOL`                   找「其他符號」（非定義非參考）
- `global -gx "regex"`                  當 grep 用（走索引，比 grep 快）
- `global -f file.c`                    列出這個檔裡的所有符號
- `global -P pattern`                   找路徑符合的檔案
- `global -u`                           增量更新索引
- `gtags --gtagslabel=pygments`         用 pygments 後端支援更多語言

## cscope（nvim 0.12 已移除內建支援）

- `cscope -Rbq`                         建 cscope.out
- nvim 0.12 起沒有內建 `:cscope`，改用 gtags 或外掛
- 用 `global` 取代：`global -rx sym` 等同 cscope 的 "find callers"
- 要 cscope 介面可用 `cscope_maps.nvim` 之類的社群外掛

## ripgrep（沒索引也要快）

- `rg pattern`                          全專案搜尋
- `rg -w func`                          全字比對
- `rg -t c pattern`                     只搜 C 檔
- `rg -g '!build/**' pattern`           排除路徑
- `rg -n --column pattern`              帶行號與欄（配 quickfix）
- `rg -A 3 -B 3 pattern`                前後各 3 行
- `rg -l pattern`                       只列檔名
- `rg -o 'foo\w+'`                      只印命中的部分
- `rg -U 'if.*\n.*return'`              跨行比對
- `rg --hidden --no-ignore pattern`     連隱藏檔與被 ignore 的都搜
- `rg -e 'a' -e 'b'`                    多個 pattern

## nvim 接 ripgrep

- `:set grepprg=rg\ --vimgrep\ --smart-case`
- `:set grepformat=%f:%l:%c:%m`
- `:grep pattern` → 結果進 quickfix → `:copen`
- `:cdo s/old/new/g | update`           對每一筆命中做取代
- `:cfdo %s/old/new/g | update`         對每個命中檔案做取代

## 什麼時候用哪個

- 有 `compile_commands.json` → clangd（最準，懂型別與巨集）
- 編不起來、只是要跳定義 → gtags（最實用的後備）
- 只想快速找字串 → ripgrep（不需索引）
- 語言雜、只要粗略符號 → ctags
- 三個可以並存：clangd 為主、gtags 當後備、rg 當保底
