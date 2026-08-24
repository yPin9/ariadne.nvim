# binutils / 檔案分析速查

> objdump、readelf、nm、strings 這一組，是沒有 IDA 也能開工的底線。

## 先問「這是什麼」

- `file prog`                          用 magic 判斷格式
- `ls -l prog` / `stat prog`            大小與時間
- `xxd prog | head`                     前幾行的原始位元組
- `xxd -s 0x1000 -l 64 prog`            從 0x1000 起看 64 bytes
- `xxd -r -p patch.hex prog`            hex 轉回二進位
- `od -A x -t x1z prog | head`          另一種 hexdump（offset 用 hex）
- `hexdump -C prog | head`              最常見的排版（hexpeek.nvim 對齊這個）

## readelf（ELF 結構）

- `readelf -h prog`                     ELF header：class / 型別 / 架構 / entry
- `readelf -SW prog`                    section 表（含位址與檔案 offset）
- `readelf -lW prog`                    program header（載入時的段落）
- `readelf -sW prog`                    符號表（symtab）
- `readelf --dyn-syms -W prog`          動態符號表（strip 過還會留）
- `readelf -dW prog`                    dynamic section：NEEDED / RPATH / RUNPATH
- `readelf -rW prog`                    重定位表（relocation）
- `readelf -nW prog`                    notes（build-id、ABI）
- `readelf -p .comment prog`            某個 section 當字串印（看編譯器版本）
- `readelf -x .rodata prog`             某個 section 的 hex dump

## objdump（反組譯）

- `objdump -d prog`                     反組譯可執行 section
- `objdump -D prog`                     全部 section 都反組譯（含資料）
- `objdump -d -M intel prog`            Intel 語法
- `objdump -dS prog`                    有 debug info 時交錯原始碼
- `objdump -d --disassemble=foo prog`   只反組譯 foo（需 symtab）
- `objdump -d --start-address=0x1000 --stop-address=0x1100 prog`   指定範圍（strip 過用這招）
- `objdump -t prog` / `-T prog`         符號表 / 動態符號表
- `objdump -R prog`                     動態重定位（PLT/GOT 對應）
- `objdump -s -j .rodata prog`          某 section 的完整內容
- `objdump -x prog`                     所有 header 資訊
- `objdump -p prog`                     私有 header（動態資訊）

## nm（符號）

- `nm prog`                             符號表（strip 過會說 no symbols）
- `nm -C prog`                          C++ 名稱 demangle
- `nm -D prog`                          動態符號
- `nm --defined-only -S prog`           只看有定義的，並顯示大小
- `nm -u prog`                          只看未定義（這個檔依賴誰）
- `nm -n prog`                          依位址排序
- 型別字母：`T` text / `D` data / `B` bss / `R` rodata / `U` undefined / `W` weak（小寫 = local）

## strings 與資料

- `strings -n 8 prog`                   最少 8 個字元的字串
- `strings -t x prog`                   同時印出檔案 offset
- `strings -e l prog`                   16-bit 小端字串（Windows binary 常見）
- `strings -a prog`                     掃整個檔案（不只 loadable section）

## 動態行為

- `ldd prog`                            依賴哪些共享庫（別對不信任的檔案跑）
- `LD_DEBUG=libs ./prog`                載入器的搜尋過程
- `strace -f ./prog`                    追 syscall（`-e trace=openat` 過濾）
- `ltrace ./prog`                       追函式庫呼叫
- `ldd --version` / `getconf GNU_LIBC_VERSION`   glibc 版本

## 其他常用

- `c++filt _ZN3foo3barEv`               手動 demangle C++ 名字
- `addr2line -e prog -f 0x401136`       位址 -> 檔案:行號（有 debug info 時）
- `size prog`                           text/data/bss 大小
- `strip prog` / `strip -s`             拿掉符號（觀察 strip 前後差異很有教育意義）
- `objcopy --only-keep-debug prog prog.dbg`     抽出 debug 資訊
- `ar t libfoo.a` / `ar x libfoo.a`     列出 / 解開靜態函式庫
- `readelf -wi prog`                    DWARF debug info（很長，配 grep）

## 位址 <-> 檔案 offset

- section 表裡 `Addr` 是虛擬位址、`Off` 是檔案 offset
- 換算：`file_off = addr - section.Addr + section.Off`
- `NOBITS`（.bss）在檔案裡沒有內容，換算不出 offset
- PIE 檔的位址是相對的，執行時要加載入基底（`info proc mappings` 看）
- `binlens.nvim` 的 `:BinHex <addr>` 幫你算好並跳過去
