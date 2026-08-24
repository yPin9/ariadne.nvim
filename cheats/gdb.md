# GDB 速查

> 只在你自己的機器 / 授權的目標上使用。

## 啟動與附加

- `gdb ./prog`                      載入程式
- `gdb --args ./prog a b`           帶參數載入
- `gdb -p <pid>`                    附加到執行中的行程
- `gdb ./prog core`                 用 core dump 事後分析
- `gdb -q -x script.gdb ./prog`     安靜啟動並跑 script
- `set args a b`                    設定執行參數
- `run` / `r`                       開始執行
- `start`                           在 main 停下來再開始
- `continue` / `c`                  繼續
- `kill`                            殺掉被除錯的行程

## 斷點

- `break main` / `b main`           函式斷點
- `b file.c:120`                    行斷點
- `b *0x401136`                     位址斷點（逆向常用）
- `tbreak`                          一次性斷點
- `rbreak regex`                    對符合正則的所有函式下斷點
- `b foo if x > 3`                  條件斷點
- `condition 2 x == 0`              事後給第 2 號斷點加條件
- `ignore 2 10`                     忽略第 2 號斷點前 10 次
- `info breakpoints`                列出所有斷點
- `delete 2` / `disable 2`          刪除 / 停用
- `watch var`                       寫入時中斷（硬體 watchpoint）
- `rwatch` / `awatch`               讀取 / 讀寫時中斷
- `catch syscall write`             攔截 syscall

## 單步

- `next` / `n`                      下一行（不進函式）
- `step` / `s`                      下一行（進函式）
- `stepi` / `si`                    下一條指令
- `nexti` / `ni`                    下一條指令（跳過 call）
- `finish`                          執行到目前函式返回
- `until 120`                       執行到第 120 行（跳出迴圈好用）
- `advance foo`                     執行到 foo（不下永久斷點）
- `return 0`                        直接讓函式返回（強制改流程）

## 看資料

- `print x` / `p x`                 印變數
- `p/x x`  `p/d`  `p/t`  `p/c`      十六進位 / 十進位 / 二進位 / 字元
- `p *ptr` / `p arr[3]@5`           解參考 / 印陣列連續 5 個元素
- `p $rax` / `p $rsp`               印暫存器
- `x/16xb addr`                     檢視 16 個位元組（hex）
- `x/8xg $rsp`                      看堆疊 8 個 8-byte（giant）
- `x/s ptr`                         當字串看
- `x/20i $pc`                       反組譯 pc 之後 20 條指令
- `info registers` / `i r`          所有暫存器
- `info frame`                      目前 frame 的細節
- `info locals` / `info args`       區域變數 / 參數
- `ptype struct foo`                看型別定義
- `set var x = 5`                   改變數值
- `set {int}0x601040 = 1`           直接寫記憶體

## 堆疊與執行緒

- `backtrace` / `bt`                呼叫堆疊
- `bt full`                         連每層的區域變數
- `frame 2` / `f 2`                 切到第 2 層 frame
- `up` / `down`                     上 / 下一層
- `info threads`                    所有執行緒
- `thread 3`                        切到第 3 個執行緒
- `thread apply all bt`             每個執行緒都印堆疊（卡死時第一招）

## 反組譯 / 記憶體佈局

- `disassemble` / `disas`           反組譯目前函式
- `disas /s foo`                    帶原始碼交錯
- `disas /r foo`                    帶原始位元組
- `set disassembly-flavor intel`    改用 Intel 語法
- `info functions regex`            列出符合的函式
- `info variables`                  全域變數
- `info proc mappings`              行程的記憶體映射（找 heap / 共享庫基底）
- `info sharedlibrary`              載入的共享庫與位址

## TUI 與版面

- `Ctrl-x a`                        開/關 TUI
- `layout src` / `layout asm`       原始碼 / 反組譯版面
- `layout split` / `layout regs`    兩者並排 / 加暫存器面板
- `Ctrl-l`                          畫面亂掉時重畫
- `focus cmd` / `focus src`         切換捲動焦點

## 好用設定（放 ~/.gdbinit）

- `set pagination off`              不要每頁停下來問
- `set confirm off`                 不要一直確認
- `set history save on`             存指令歷史
- `set print pretty on`             struct 排版好看
- `set disassembly-flavor intel`    Intel 語法
- `set follow-fork-mode child`      fork 後跟進子行程
- `set detach-on-fork off`          兩邊都留著

## Python API

- `python print(gdb.execute("bt", to_string=True))`   在 Python 裡執行 gdb 指令
- `python gdb.parse_and_eval("x")`                    取得變數值
- `source myscript.py`                                載入 Python 腳本
- `define hook-stop` … `end`                          每次停下來自動做的事

## pwndbg / gef 常用（外掛）

- `context`                         一次顯示暫存器/堆疊/反組譯
- `vmmap`                           記憶體映射
- `heap` / `bins`                   glibc heap 狀態 / bin 鏈
- `checksec`                        看保護機制（NX/PIE/Canary/RELRO）
- `telescope $rsp 20`               堆疊逐格解讀（pwndbg）
- `pattern create 200`              產生 cyclic pattern
- `search -s "/bin/sh"`             在記憶體裡找字串
