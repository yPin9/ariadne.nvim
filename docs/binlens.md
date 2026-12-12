# binlens.nvim

> [ariadne.nvim](../README.md) 的一部分。安裝與整體設定見 [README](../README.md)；
> nvim 裡查 `:help binlens`。

不離開 Neovim 讀 binary：符號表、反組譯、xrefs、strings，以及位址 ↔ 檔案 offset 換算。

## 為什麼

逆向的日常是 `objdump` / `readelf` / `nm` / `strings` 一直來回，外加人腦換算位址與 offset。
每次都要開終端、複製符號名、貼回來、再捲半天找那一行。

binlens 把這串搬進 nvim：

- 符號表可過濾、`<CR>` 直接反組譯
- 反組譯裡 `<CR>` **跟著 call 走**，`<BS>` 退回來（像 IDA 的 Enter / Esc）
- `X` 問「誰 call/jmp 到這裡」（掃全檔反組譯做 xrefs）
- `x` 把虛擬位址換成檔案 offset，跳進 [hexpeek](./hexpeek.md) 看原始位元組
- **strip 過的檔案自動處理**：symtab 沒了就退回 `.dynsym`，
  `objdump --disassemble=<name>` 吐空殼時自動改用位址範圍反組譯

## 安裝

```lua
{
  dir = "/path/to/ariadne.nvim",
  config = function()
    require("ariadne").setup({ binlens = {} })
  end,
}
```

需要 binutils：`readelf` `objdump` `nm` `strings`（Ubuntu: `apt install binutils`）。

## 命令

| 命令 | 做什麼 |
|---|---|
| `:BinLens [file]` | 掛上一個 binary 並開符號表（省略 = 目前 buffer 的檔案） |
| `:BinSymbols [過濾字串]` | 符號表 |
| `:BinDisasm <符號 \| 0x位址>` | 反組譯 |
| `:BinSections` | section 表（含位址與檔案 offset） |
| `:BinHeader` | ELF header |
| `:BinStrings [最小長度]` | strings 灌 quickfix（帶檔案 offset 與虛擬位址）；`<CR>` 或 `]q` 跳到它的 hex |
| `:BinXrefs <符號 \| 0x位址>` | 誰 call/jmp 到這裡；quickfix 裡 `<CR>` 或 `]q` 直接跳到那條指令的反組譯 |
| `:BinHex <符號 \| 0x位址>` | 位址換算成檔案 offset 並跳進 hexpeek |

## 鍵位

符號表：`<CR>` 反組譯 · `x` 跳 hex · `X` xrefs · `f` 過濾 · `y` 複製名字 · `q` 關

反組譯：`<CR>` 跟著 call/jmp 走 · `<BS>` 退回 · `x` 這一行的位元組 · `X` 誰跳到這一行 ·
`s` 回符號表 · `q` 關

section 表：`x` 跳到那個 section 的位元組

## 設定

```lua
require("binlens").setup({
  objdump_args = { "-C", "-M", "intel", "-w" },   -- 拿掉 -M intel 就是 AT&T 語法
  strings_min = 6,
  window = { split = "botright vsplit", width = 80 },
  keymaps = true,
  -- 交叉編譯的目標換工具鏈：
  tools = {
    objdump = "aarch64-linux-gnu-objdump",
    readelf = "aarch64-linux-gnu-readelf",
    nm = "aarch64-linux-gnu-nm",
  },
})
```

## 位址 ↔ offset 怎麼算的

從 `readelf -SW` 解析 section 表，然後：

```
file_offset = addr - section.Addr + section.Off
```

`NOBITS`（`.bss`）在檔案裡沒有內容，換算會回 `nil` 並提示你。這也是 `:BinHex` 背後的邏輯。

## 符號那些坑（都處理了）

- **strip 過的檔案**：`nm` 說 `no symbols` → 自動改用 `nm -D`（動態符號表），
  標頭會標「動態符號：這個檔 strip 過」
- **版本後綴**：`malloc@@GLIBC_2.2.5` → 名字正規化成 `malloc`，版本另外顯示
- **別名**：`malloc` 和 `__libc_malloc` 是同一個位址，`by_addr` 反查會回其中一個
- **objdump 認不得動態符號名**：`--disassemble=malloc` 在 strip 過的 libc 上吐空殼，
  這時自動改用 `--start-address` / `--stop-address` 配符號大小

## API

```lua
local bl = require("binlens")
bl.attach("/bin/ls")            -- { path, sections, symbols, source }
bl.file_offset(0x401136)        -- 虛擬位址 -> 檔案 offset
bl.xrefs(0x401136)              -- { { addr, text, from }, ... }
bl.disasm_view("main")

require("binlens.elf").sections(path)        -- section 表（純資料）
require("binlens.elf").header(path)          -- readelf -h 的 key/value
require("binlens.symbols").list(path)        -- symbols, "static"|"dynamic"
require("binlens.disasm").parse_line(line)   -- { addr, bytes, text, target }
```

## 限制

- section 換算只支援 ELF（`objdump` / `nm` 那幾條路本身跨格式，但 `:BinHex` 只對 ELF 準）
- `xrefs` 是掃全檔反組譯，大 binary（幾十 MB）會等幾秒
- 只做靜態分析。要動態行為請配 gdb（`:Cheat gdb`）
- 只在你自己擁有或明確授權的目標上使用
