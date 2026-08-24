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

## 內建六份

| 名稱 | 內容 |
|---|---|
| `nvim-reading` | 讀碼鍵位：motion / text object / jumplist / 搜尋 / buffer / quickfix / LSP / treesitter / tags / 卡住時怎麼 debug config |
| `gdb` | 斷點、單步、看資料、堆疊、反組譯、TUI、Python API、pwndbg/gef 常用 |
| `binutils` | objdump / readelf / nm / strings / xxd / addr2line / strace，以及位址↔offset 怎麼算 |
| `radare2` | r2 的動詞縮寫體系：分析 / seek / 印 / 視覺模式 / 搜尋 / 註記 / patch / debug |
| `tags` | ctags / GNU Global / cscope（nvim 0.12 已移除內建支援）/ ripgrep，以及什麼時候用哪個 |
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
| `:CheatSide` | 常駐側欄，內容跟著情境換（再下一次關掉） |
| `:CheatSide gdb` | 側欄釘住某一份 |
| `:CheatSideClose` | 關掉側欄 |

浮動視窗內：`f` 過濾 · `F` 清除過濾 · `<Tab>` / `<S-Tab>` 換一份 · `e` 編輯 · `q` 關。

## 常駐側欄

浮動視窗解決的是「查得到」，但你按 `q` 它就沒了。讀反組譯讀到一半想確認 `rdi`
是第幾個參數，查完回去，三行之後又忘了。

`:CheatSide`（keyhint 綁在 `<leader>K`）在右邊開一個不會消失的分割視窗，
**內容跟著游標所在的視窗自動換**：

| 你在哪 | 側欄顯示 |
|---|---|
| 一般原始碼 | `nvim-reading` + `myplugins` |
| binlens 符號表 / sections / header | `binutils` + `myplugins` |
| binlens 反組譯（`ft=asm`） | `binutils` + `myplugins` |
| hexpeek hex 檢視 | `binutils` + `myplugins` |
| quickfix | `nvim-reading` + `myplugins` |
| terminal 跑 gdb / radare2 | `gdb` 或 `radare2` + `myplugins` |

每個情境**同時疊兩份**：原生 nvim 或外部工具那份排前面（`gd` `gr` `Ctrl-o`
`objdump -d` 這些），這套外掛自己的排後面，中間一條分隔線。

側欄內：`<Tab>` / `<S-Tab>` 換一份（會釘住，不再自動換）· `a` 回自動 ·
`f` 過濾 · `F` 清除 · `]]` / `[[` 跳章節 · `e` 編輯這一份 · `q` 關。

焦點在側欄裡按 `a` 也有效——這時它看的是**上一個視窗**的情境，不會拿側欄自己
的 markdown buffer 當依據。

設定：

```lua
require("cheatsheet").setup({
  side = {
    width = 60,
    position = "right",          -- right | left
    context = {                  -- filetype -> 疊哪幾份
      asm = { "binutils", "myplugins" },
      hexpeek = { "binutils", "myplugins" },
      -- 你自己的 filetype 也可以加
      rust = { "nvim-reading", "myplugins" },
    },
    terminal = {                 -- 比對 buffer 名稱與 term_title，先中先贏
      { match = "gdb", sheets = { "gdb", "myplugins" } },
    },
    default = { "nvim-reading", "myplugins" },
  },
})
```

側欄有 `winfixwidth`，開其他分割不會把它擠掉。真實寬度可能比 `width` 少一兩欄——
nvim 的 `'winwidth'` 會保證目前視窗有最小寬度，終端太窄時會從側欄借。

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
cs.side()                      -- 開關側欄（cs.side("gdb") 釘住一份）

local side = require("cheatsheet.side")
side.sheets_for(bufnr)         -- 這個 buffer 該看哪幾份
side.refresh(true)             -- 重算情境並重畫
```

## 限制

- 過濾是**子字串比對**，不是模糊比對（要 fzf 風格的話，`cs.list()` / `cs.lines()`
  都是純資料，包一層 telescope picker 很容易）。
- 沒有 markdown 渲染（只是設 `filetype=markdown` 吃你的 colorscheme），
  想要漂亮的話裝 `render-markdown.nvim` 之類的會自動生效。
