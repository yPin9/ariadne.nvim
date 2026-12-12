# callchain.nvim

> [ariadne.nvim](../README.md) 的一部分。安裝與整體設定見 [README](../README.md)；
> nvim 裡查 `:help callchain`。

把 LSP 的 call hierarchy 遞迴展開成一棵可以走的樹。

## 為什麼

讀碼時真正想問的是「這個函式**最後**是誰觸發的」——那是一條鏈，不是一層。
內建的 `vim.lsp.buf.incoming_calls()` 只給你直接 caller 然後丟進 quickfix，
往上追第二層就要重來一次，追到第四層你已經忘記自己在哪條線上。

callchain 一次展開 N 層，畫成側欄樹，可以：

- `<Tab>` 對單一節點再往下挖（懶展開，不用一次拉爆 LSP）
- `<CR>` 跳到**真正的呼叫點**（不是被呼叫函式的定義行——追鏈時你要看的是那一行）
- `d` 反向切換 incoming ↔ outgoing
- `P` 把「root → 這個節點」這一條鏈灌進 quickfix
- 分得出**真的呼叫**和**只是註冊**（`◇`）：函式指標、callback 不會讓鏈無聲無息斷掉
- 遞迴自動偵測（`↺` 標記，不會無限展開）、節點總數上限保護

## 安裝

```lua
{
  dir = "/path/to/ariadne.nvim",
  config = function()
    require("ariadne").setup({ callchain = { keymaps = true } })
  end,
}
```

需要一個支援 `textDocument/prepareCallHierarchy` 的 LSP。C/C++ 用 clangd（要有
`compile_commands.json`，否則 clangd 看不到跨檔案的 caller）。

## 命令

| 命令 | 做什麼 |
|---|---|
| `:CallchainIn [深度]` | 誰呼叫游標下這個函式（往上追） |
| `:CallchainOut [深度]` | 這個函式呼叫了誰（往下追） |
| `:CallchainToggle` | 開關側欄 |
| `:CallchainQf` | 整棵樹灌進 quickfix |
| `:CallchainExport [path]` | 匯出 markdown（巢狀 bullet） |

## 樹視窗鍵位

| 鍵 | 動作 |
|---|---|
| `<CR>` | 跳到這個節點的呼叫點 |
| `p` | 同上但焦點留在樹上（預覽） |
| `<Tab>` | 展開 / 收合這個節點 |
| `r` | 列出這個節點的非呼叫引用（函式指標、callback 註冊） |
| `d` | 反轉方向（誰呼叫我 ↔ 我呼叫誰） |
| `Q` | 整棵樹 → quickfix |
| `P` | 這一條鏈 → quickfix |
| `y` | 複製整條鏈（`a <- b <- c`） |
| `x` | 匯出 markdown |
| `q` / `<Esc>` | 關 |

## 設定

```lua
require("callchain").setup({
  depth = 3,                  -- 一次展開幾層
  max_nodes = 200,            -- 節點總數上限（超過會標 truncated）
  references = true,          -- 鏈斷掉時自動查非呼叫的引用；false = 只在按 r 時查
  jump_to_call_site = true,   -- false = 跳到函式定義而不是呼叫點
  export_file = ".callchain.md",
  window = { position = "right", width = 64 },
  keymaps = false,            -- true => <leader>ci / <leader>co / <leader>cc
})
```

## 樹長什麼樣

```
 parse_header  ← 誰呼叫
 <CR> 跳 · <Tab> 展開/收合 · d 換方向 · Q 整棵→qf · P 這條鏈→qf · x 匯出 · q 關
▾ parse_header                                src/parse.c:10
  · main                                      src/main.c:23
  ▾ handle_request                            src/net.c:44
    ▾ server_loop                             src/net.c:65
      ↺ server_loop                           src/net.c:66
```

右邊顯示的是**呼叫發生的那一行**，不是函式定義行；`↺` 是遞迴（停在這裡）。

## 函式指標與 callback

```c
static struct file_operations fops = { .read = my_read };
```

沒有人直接呼叫 `my_read`，但它確實會被執行。往上追時會長這樣：

```
▾ my_read                                     file.c:3
  · direct                                    reg.c:6
  ◇ fops: .read = my_read,                    reg.c:3
    ◇ boot: int boot(void) { return run(&fops… reg.c:8
```

`◇` 是「提到它，但不是呼叫」，後面附上那一行原始碼。看到 `.read = my_read`，
下一步就是去找誰呼叫 `->read`。這一步要自己接，靜態分析沒辦法確定是哪一個。

- C/C++：clangd 會把註冊也算成 caller，callchain 看原始碼把它們分出來。這種節點可以繼續往上追。
- Python（pyright）：call hierarchy 完全不含這些地方，改用 references 補上。這種節點只能跳過去，不能再展開。

自動查 references 的只有 root 和「沒有人呼叫」的節點，因為每查一個就可能要 server
多解析一個檔案。中間的節點想查就按 `r`。

## API

```lua
local cc = require("callchain")
cc.incoming(4) / cc.outgoing(2)
cc.to_quickfix(root, false)
cc.path_to_quickfix(node, false)

local tree = require("callchain.tree")
tree.expand(node, depth, { budget = { count = 0, max = 200 } }, done)
tree.flatten(root)   -- 畫面順序的節點陣列
tree.path_to(node)   -- root -> node 的路徑
```

`callchain.lsp.provider` 可以整個換掉（簽名 `(client_id, method, params, cb)`），
測試就是靠這個塞假 call graph，不用真的起 clangd。

## 限制

- 展開品質完全受 LSP 限制。clangd 追不到的東西 callchain 也追不到：巨集展開後的呼叫、
  透過函式指標發生的呼叫（只看得到註冊的地方）、虛擬函式的所有實作、`dlsym` 之類的動態呼叫。追不到時退回 gtags
  （`global -rx sym`）或 `binlens.nvim` 的 xrefs。
- 大型專案展開 4 層以上可能很慢（每個節點一次 LSP request）。`max_nodes` 是保護，
  但真正的解法是先縮小範圍再展開。
