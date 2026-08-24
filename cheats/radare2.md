# radare2 速查

> r2 的指令是「動詞縮寫」拼出來的：`a` 分析、`p` 印、`s` seek、`i` 資訊、`w` 寫。
> 任何指令後面加 `?` 都會列出子指令（例如 `p?`）。

## 開檔與整體

- `r2 prog`                     開檔（唯讀）
- `r2 -w prog`                  可寫模式（要 patch 時）
- `r2 -A prog`                  開檔就跑完整分析
- `r2 -d prog`                  以 debug 模式開
- `r2 -n prog`                  不載入任何分析（看原始結構）
- `q` / `q!`                    離開 / 不存檔離開

## 分析

- `aaa`                         標準分析（大部分情況用這個）
- `aaaa`                        更激進的分析（慢）
- `af`                          分析目前位址這個函式
- `afl`                         列出所有函式
- `afl~name`                    列出並用 name 過濾（`~` 是 r2 的 grep）
- `afn newname`                 重新命名目前函式
- `afi`                         目前函式的資訊
- `axt @ sym.foo`               誰參考了 foo（xrefs to）
- `axf`                         這裡參考了誰（xrefs from）

## 移動與檢視

- `s 0x401136` / `s sym.main`   seek 到位址 / 符號
- `s-` / `s+`                   回上一個 / 下一個 seek
- `pdf`                         反組譯目前函式
- `pd 20` / `pd -20`            反組譯後 20 / 前 20 條指令
- `pdc`                         偽 C（很粗糙的反編譯）
- `px 64`                       hex dump 64 bytes
- `pxw` / `pxq`                 以 4 / 8 bytes 為單位看
- `ps` / `psz @ addr`           當字串印
- `pf i x z`                    照格式印（int / hex / 字串）

## 視覺模式

- `V`                           進入視覺模式（`p` / `P` 換版面，`q` 退出）
- `VV`                          函式圖模式（control flow graph）
- `Vp`                          視覺 + 反組譯面板
- 視覺模式內 `hjkl` 移動、`Enter` 跟著跳轉、`u` 回上一個
- `:` 在視覺模式裡執行一般 r2 指令
- `V!`                          面板模式（多視窗）

## 資訊

- `i`                           檔案基本資訊
- `iI`                          binary 詳細（arch / bits / PIE / NX / canary）
- `ie`                          entry point
- `iS`                          section 表
- `is`                          符號
- `ii`                          imports
- `iz`                          資料 section 裡的字串
- `izz`                         整個檔案裡的字串
- `il`                          連結的函式庫
- `ic`                          C++ class（有 RTTI 時）

## 搜尋

- `/ hello`                     搜字串
- `/x 4889e5`                   搜 hex 位元組
- `/x 48..e5`                   搜 hex（`.` 是萬用 nibble）
- `/R pop,pop,ret`              ROP gadget 搜尋
- `/c call rax`                 搜指令
- `/a jmp rsp`                  搜組合語言
- `e search.in=?`               設定搜尋範圍

## 註記（讀碼外化）

- `CC 這裡在解析 header`        在目前位址加註解
- `CCu 只有一行的註解`          設定（覆蓋）註解
- `f myflag @ 0x401136`         下一個 flag（等於自訂符號）
- `fs strings; f`               切 flagspace 並列出
- `afvn old new`                重新命名區域變數
- `Ps proj` / `Po proj`         存 / 開專案（把分析結果留著）

## Patch（要 `-w`）

- `wx 9090 @ 0x401136`          寫入位元組
- `wa nop @ 0x401136`           組譯一條指令寫進去
- `wao nop`                     把目前指令改成 nop（保持長度）
- `wz hello @ 0x601040`         寫入字串
- `wc`                          列出待寫入的變更（cache 模式）
- `wci`                         套用變更

## Debug 模式（`r2 -d`）

- `db 0x401136`                 下斷點
- `dc`                          繼續
- `ds` / `dso`                  單步 / 步過
- `dr`                          看暫存器
- `dr rax=1`                    改暫存器
- `dm`                          記憶體映射
- `dbt`                         backtrace
- `dcu sym.main`                執行到某位址

## 和其他工具搭

- `r2 -qc 'aaa; afl' prog`      非互動模式跑完就吐結果（好接 script）
- `r2 -qc 'izz~password' prog`  一行找字串
- `rabin2 -I prog`              只看 binary 資訊（不進 r2）
- `rabin2 -z prog`              只列字串
- `rasm2 -d 4889e5`             反組譯一段 hex
- `rasm2 'mov eax, 1'`          組譯一條指令成位元組
- `radiff2 a.bin b.bin`         二進位 diff（patch 分析）
