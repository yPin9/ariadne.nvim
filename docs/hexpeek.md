# hexpeek.nvim

> [ariadne.nvim](../README.md) 的一部分。安裝與整體設定見 [README](../README.md)；
> nvim 裡查 `:help hexpeek`。

在 Neovim 裡讀二進位檔：分頁 hex 檢視、游標位元組的多型別解讀、`??` 萬用搜尋、帶備份的 patch。

## 為什麼不是 `:%!xxd`

- `xxd` 把**整個檔案**灌進 buffer——幾百 MB 的 firmware 直接卡死
- 轉完只是一堆文字：沒有「這是 offset 0x1f6」的概念，跳不了、搜不了位元組
- 沒有型別解讀：那 4 個 byte 是長度？offset？浮點數？自己心算
- 改完要 `:%!xxd -r` 轉回去，手滑就寫壞檔案

hexpeek 只載入你在看的那一頁，游標到哪就知道 offset 是多少，按 `K` 一次列出
u8/i8/bits/u16/u32/u64/f32/f64（含大小端）與字串解讀。

## 安裝

```lua
{
  dir = "/path/to/ariadne.nvim",
  config = function()
    require("ariadne").setup({ hexpeek = {} })
  end,
}
```

零依賴（不需要 xxd、hexdump 或任何外部工具）。

## 命令

| 命令 | 做什麼 |
|---|---|
| `:HexPeek [file]` | 用 hex 檢視開檔（省略 = 目前 buffer 的檔案） |
| `:HexGoto 0x1f6` | 跳到 offset（`0x` 開頭當十六進位，否則十進位） |
| `:HexFind 7f 45 4c 46` | 搜尋位元組 |
| `:HexFind e8 ?? ?? ?? ??` | `??` 是萬用位元組（signature 掃描） |
| `:HexFind "/bin/sh"` | 搜字串 |
| `:HexFindAll <pattern>` | 所有命中灌進 quickfix；`<CR>` 或 `]q` 跳到那個位元組 |
| `:HexInfo` | 檔案格式資訊（ELF header 等） |
| `:HexInspect` | 解讀游標位元組 |
| `:HexPatch 0x1f6 90 90` | 改寫位元組（預設先備份 `.bak`） |
| `:HexReload` | patch 後重讀 |

## hex buffer 內鍵位

| 鍵 | 動作 |
|---|---|
| `K` | 解讀游標位元組（浮動視窗） |
| `gi` | 檔案資訊 |
| `go` | 跳到 offset |
| `s` | 搜尋位元組 |
| `n` | 下一個命中（找到檔尾會繞回檔頭） |
| `]p` / `[p` | 下 / 上一頁 |
| `gg` / `G` | 檔頭 / 檔尾 |
| `q` | 關 |

winbar 會即時顯示檔名、大小、游標所在 offset 與檔案格式。

## 設定

```lua
require("hexpeek").setup({
  page_size = 4096,        -- 一頁載入幾個位元組
  width = 16,              -- 一行幾個位元組
  group = 8,               -- 每幾個位元組空一格
  auto = false,            -- true = 打開二進位檔時自動切 hex 檢視
  backup_on_patch = true,  -- patch 前備份成 <file>.bak
  keymaps = true,          -- hex buffer 內的鍵位（不是全域鍵位）
})
```

## 排版

對齊 `hexdump -C`，可以直接跟終端的輸出對 diff：

```
00000000  7f 45 4c 46 02 01 01 00  00 00 00 00 00 00 00 00  |.ELF............|
00000010  03 00 3e 00 01 00 00 00  50 71 00 00 00 00 00 00  |..>.....Pq......|
```

## 解讀面板（按 `K`）

```
offset   0x18  (24)
u8       80  0x50  'P'
i8       80
bits     0101 0000
u16 LE   28992  0x7150
u16 BE   20593  0x5071
u32 LE   28992  0x00007150
f32 LE   4.06217e-41
u64 LE   0x0000000000007150  28992
字串     "Pq"
```

## 認得的格式

ELF（含 class / 端序 / 型別 / 架構 / entry point，自己解析 header，不呼叫 readelf）、
PE/MZ、Mach-O、Java class、PNG / GIF / JPEG、ZIP / gzip / bzip2 / xz / 7z / RAR、
PDF、WebAssembly、Lua bytecode、SQLite、pcap / pcapng、squashfs、cpio、tar。

## API

```lua
local B = require("hexpeek.bytes")
B.read(path, off, len)                    -- 原始位元組
B.parse_pattern("e8 ?? ?? ?? ??")         -- -> { 0xe8, false, false, false, false }
B.find(path, pat, from)                   -- 分塊搜尋（跨區塊邊界安全）
B.find_all(path, pat, limit)
B.patch(path, off, pat, { backup = true })
B.uint(data, i, n, little) / B.int(...) / B.float(...)

local dump = require("hexpeek.dump")
dump.lines(base, data)                    -- hex dump 的行
dump.offset_at(base, row, col)            -- 游標 -> offset
dump.pos_of_offset(base, off)             -- offset -> 游標

require("hexpeek.magic").detect(path)     -- { kind, desc, elf = {...} }
require("hexpeek.inspect").at(path, off)  -- 解讀清單（純資料）
```

## 和 binlens 一起用

`binlens.nvim` 的 `x` / `:BinHex <addr>` 會用 section 表把**虛擬位址**換算成**檔案 offset**，
再叫 hexpeek 跳過去——反組譯看到 `0x401136`，一鍵看到它對應的那幾個 byte。

## 限制

- 唯讀檢視 + 明確的 `:HexPatch`，不能像編輯文字那樣改 hex 再存檔（刻意的設計，避免寫壞）。
- `u64` 超過 2^53 時只顯示 hex（Lua 的 number 是 double，沒有 64-bit 整數）。
- 既有的備份不會被覆蓋：連續 patch 只備份第一次，檔案中途被換過（重新編譯、重開 nvim）
  就另存成 `.bak.1`、`.bak.2`…，不需要的要自己刪。
- patch 會直接改磁碟上的檔案。備份預設開著，但請不要拿正式環境的檔案練手。
