# cheatsheet.nvim

> [ariadne.nvim](../README.md) 的一部分。安裝與整體設定見 [README](../README.md)；
> nvim 裡查 `:help cheatsheet`。

浮動視窗速查表。內建七份，也可以指向你自己的 markdown 筆記資料夾。

## 為什麼

讀碼／逆向卡住時，卡的常常不是觀念，是「那個指令到底怎麼打」——
`objdump` 反組譯單一函式的參數、gdb 看記憶體的格式字母、r2 的 seek 指令。
去瀏覽器翻很打斷節奏。這個外掛讓速查表就在 `<leader>?`。

速查表本身是**純 markdown**，一行一件事，所以可以用關鍵字過濾：
`:Cheat gdb watch` 直接只留跟 watchpoint 有關的幾行（連同它所屬的標題）。

## 安裝

```lua
{
  dir = "/path/to/ariadne.nvim",
  config = function()
    require("ariadne").setup({
      cheatsheet = {
        keymaps = true,               -- <leader>k 開選單（用 keyhint 的話留 false）
        dirs = { "~/notes/cheats" },  -- 你自己的 markdown（同名會蓋掉內建那份）
      },
    })
  end,
}
```

## 內建七份

| 名稱 | 內容 |
|---|---|
| `nvim-reading` | 讀碼鍵位：motion / text object / jumplist / 搜尋 / buffer / quickfix / LSP / treesitter / tags / 卡住時怎麼 debug config |
| `gdb` | 斷點、單步、看資料、堆疊、反組譯、TUI、Python API、pwndbg/gef 常用 |
| `binutils` | objdump / readelf / nm / strings / xxd / addr2line / strace，以及位址↔offset 怎麼算 |
| `radare2` | r2 的動詞縮寫體系：分析 / seek / 印 / 視覺模式 / 搜尋 / 註記 / patch / debug |
| `tags` | ctags / GNU Global / cscope（nvim 0.12 已移除內建支援）/ ripgrep，以及什麼時候用哪個 |
| `x86-64` | 暫存器、System V 與 Windows 呼叫慣例、常見指令、編譯器慣用式、保護機制、位元組↔指令對照 |
| `myplugins` | 這套五個外掛自己的所有命令與鍵位 |

## 命令

| 命令 | 做什麼 |
|---|---|
| `:Cheat` | 選單 |
| `:Cheat gdb` | 直接開某一份（支援 Tab 補全） |
| `:Cheat gdb break` | 開並過濾關鍵字 |
| `:CheatList` | 列出全部 |
| `:CheatEdit <name>` | 編輯某一份 |
| `:CheatReload` | 重新掃描資料夾 |

視窗內：`f` 過濾 · `F` 清除過濾 · `<Tab>` / `<S-Tab>` 換一份 · `e` 編輯 · `q` 關。

## 加你自己的

```lua
require("cheatsheet").setup({ dirs = { "~/notes/cheats", "./docs/cheats" } })
```

資料夾裡每個 `.md` 就是一份，檔名（去掉 `.md`）是名稱，第一個 `# 標題` 是標題。
**同名會覆蓋內建那份**——想改內建的 gdb 速查表，就在自己的資料夾放一個 `gdb.md`。

寫法建議：一行一件事、用 `##` 分段。過濾功能是逐行比對，一行塞太多東西會失去意義。

## API

```lua
local cs = require("cheatsheet")
cs.list()                      -- { { name, title, path }, ... }
cs.lines("gdb")                -- 檔案內容（lines）
cs.filter(lines, "watch")      -- 過濾（保留最近的標題當上下文）
cs.open("gdb", "watch")
```

## 限制

- 過濾是**子字串比對**，不是模糊比對（要 fzf 風格的話，`cs.list()` / `cs.lines()`
  都是純資料，包一層 telescope picker 很容易）。
- 沒有 markdown 渲染（只是設 `filetype=markdown` 吃你的 colorscheme），
  想要漂亮的話裝 `render-markdown.nvim` 之類的會自動生效。
