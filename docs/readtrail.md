# readtrail.nvim

> [ariadne.nvim](../README.md) 的一部分。安裝與整體設定見 [README](../README.md)；
> nvim 裡查 `:help readtrail`。

把「這次攻堅的線索鏈」外化成一份可持久化、可排序、可匯出成 markdown 的清單。

## 為什麼

讀陌生 codebase 時，真正累的不是看懂單一函式，是**維持上下文**：我剛剛為什麼跳來這裡、
前一個關鍵點在哪、這條線走到第幾步了。harpoon 解決的是「常用檔快速切換」，
marks 沒有註記也沒有順序概念。readtrail 針對的是另一件事——一次攻堅的敘事線：

- 每一筆帶**註記**（為什麼記它）與 **tag**（entry / key / todo / 隨你）
- **順序有意義**，可以在清單裡上下搬，最後就是你的閱讀順序
- 檔案被編輯時行號會跟著飄（用 extmark），存檔後自動修正
- `git pull`、切分支之後會重新核對位置；認不出來的標 `⚠ 可能已失效`，不會默默指錯
- 一鍵匯出成 markdown：總表 + 每筆的註記 + 帶行號的程式碼片段

## 安裝

```lua
{
  dir = "/path/to/ariadne.nvim",
  config = function()
    require("ariadne").setup({ readtrail = { keymaps = true } })
  end,
}
```

## 命令

| 命令 | 做什麼 |
|---|---|
| `:ReadtrailAdd` | 記下游標所在位置 |
| `:ReadtrailAdd 這裡開始解析 header` | 記下並附註記 |
| `:ReadtrailAdd +entry main 的入口` | `+tag` 開頭指定 tag |
| `:ReadtrailList` | 開清單（浮動視窗） |
| `:ReadtrailNote [文字]` | 改註記（不帶參數會跳輸入框） |
| `:ReadtrailQf` | 整條軌跡灌進 quickfix |
| `:ReadtrailExport [path]` | 匯出 markdown（預設 `<專案根>/.readtrail.md`） |
| `:ReadtrailNext` / `:ReadtrailPrev` | 在軌跡點之間循環跳 |
| `:ReadtrailClear` | 清空這個專案的軌跡（要確認） |

## 鍵位

清單視窗內：

| 鍵 | 動作 |
|---|---|
| `<CR>` | 跳過去（關掉清單） |
| `o` | 在分割視窗開 |
| `dd` | 刪掉這一筆 |
| `r` / `t` | 改註記 / 改 tag |
| `J` / `K` | 往下 / 往上搬 |
| `Q` | 灌進 quickfix |
| `x` | 匯出 markdown |
| `q` / `<Esc>` | 關 |

`keymaps = true` 時的全域鍵位：`<leader>ra` 記點 · `<leader>rA` 記點並輸入註記 ·
`<leader>rl` 清單 · `<leader>rq` quickfix · `<leader>rx` 匯出 · `]t` / `[t` 跳點。

> 用 keyhint.nvim 綁鍵的話跳點是 `]r` / `[r`——nvim 0.11 起 `]t` / `[t` 已經是內建的
> `:tnext` / `:tprev`，keyhint 不搶既有鍵位。

## 設定

```lua
require("readtrail").setup({
  sign = { enable = true, hl = "DiagnosticSignInfo" },  -- gutter 顯示序號
  virt_note = true,          -- 行尾用虛擬文字顯示註記
  context_lines = 3,         -- 匯出時每筆帶幾行上下文
  auto_save = true,          -- 每次異動就寫檔
  export_file = ".readtrail.md",
  default_tag = "mark",
  keymaps = false,
  window = { width = 0.75, height = 0.6, border = "rounded" },
})
```

## 資料存哪

`stdpath("data")/readtrail/<專案名>-<hash>.json`，一個專案一份（專案根 = 往上找到的 `.git`，
沒有就用 cwd）。原子寫入（先寫暫存檔再 rename），中途當掉不會壞檔。
同一個專案開好幾個 nvim 時，存檔前會先併進別人的改動，不會互相蓋掉；開清單時就看得到。
檔案萬一讀不懂，會另存成 `….json.corrupt-<時間>` 並警告，不會被新的蓋掉。
軌跡不會混進你的 repo，除非你自己 `:ReadtrailExport` 產出 markdown。

## 匯出長什麼樣

```markdown
# 讀碼軌跡：nginx

> 5 個點 · 2026-08-23 19:40 · root `/home/me/nginx`

| # | tag | 位置 | 註記 |
|---|-----|------|------|
| 1 | entry | `src/core/nginx.c:189` | main 從這裡開始 |
| 2 | key | `src/core/ngx_cycle.c:78` | cycle 的初始化都在這 |

---

## 1. [entry] `src/core/nginx.c:189`

> main 從這裡開始

```c
   186 |     ngx_debug_init();
>  189 | int main(int argc, char *const *argv)
   192 |     ngx_buf_t        *b;
```
```

## API（想自己包 telescope picker 的話）

```lua
local rt = require("readtrail")
rt.list()                       -- 所有 entry（純資料）
rt.add({ note = "…", tag = "key", file = "/abs/path", lnum = 42 })
rt.jump(3) / rt.remove(3) / rt.move(3, -1) / rt.set_note(3, "…")
rt.to_quickfix(false)           -- false = 不要自動 copen
require("readtrail.export").build()   -- markdown 的 lines 陣列
```

## 限制

- 一個專案一條軌跡（沒有「多條命名軌跡」的概念）。要分開就 export 出來再 clear。
- 檔案在 nvim 外面被改過時，靠「那一行 + 前後各兩行」的文字在同一個檔案裡找回位置。
  那一行本身被改寫、整段刪掉、或檔案改名就認不出來，會標 `⚠`；原始記錄保留著，
  切回原本的分支會自己恢復。確定不要了就在清單裡 `dd`。
