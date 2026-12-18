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

需要一個支援 `textDocument/prepareCallHierarchy` 的 LSP。用 `install.sh` 裝的話這些都裝好了；
透過 `require("ariadne").setup()` 載入時，ariadne 找得到 clangd / pyright 就會自動啟用，
不用自己寫 `vim.lsp.config`（你自己啟用過的不碰，`lsp = false` 關掉）。

- C/C++：clangd（要有 `compile_commands.json`，否則 clangd 看不到跨檔案的 caller）
- Python：pyright 或 basedpyright（`npm install -g pyright` / `pip install basedpyright`）。
  pylsp、jedi-language-server、ruff 不支援 call hierarchy。它們可以跟 pyright 同時開，
  callchain 會挑支援的那個。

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
  expand_external = false,    -- true = 標準庫、site-packages、系統標頭也自動往下展開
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

淡色的節點在專案外（標準庫、`site-packages`、系統標頭）：列出來讓你知道有呼叫，
但不自動往下展開，不然往下追一個用了 `threading.Thread` 的函式，整棵樹會是
`threading.py` 的內部。真的想看就在那個節點按 `<Tab>`。同一個呼叫點的多載
（pyright 對 `print` 會回好幾筆）只列一次。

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
  class 出現在型別標註裡（`def f(s: Store)`）不算。

自動查 references 的只有 root 和「沒有人呼叫」的節點，因為每查一個就可能要 server
多解析一個檔案。中間的節點想查就按 `r`。

## Python

用 pyright 實際跑過，以下是 callchain 幫你補上的地方：

- **游標不用對準名字。** pyright 只認名字，游標停在 `def`、decorator 或函式內部會什麼都拿不到；
  callchain 會改追游標所在的那個函式。
- **追 `__init__` 會改追 class。** `Store(path)` 這個呼叫 pyright 算在 `Store` 身上，
  直接追 `__init__` 永遠是空的。往下追（`d`）時還是從 `__init__` 開始。
- **decorator 註冊。** Flask 的 `@app.route("/x")`、自己寫的 `@register("load")` 會把函式交給框架，
  之後才被叫起來，整個專案沒有一行直接呼叫它。這種函式底下會列出 `◇ @app.route("/x")`，
  讓你知道下一步該去看那個 decorator。`@property`、`@staticmethod`、`@functools.wraps` 這類不算。

```
▾ handle_load                                 app/main.py:16
  ◇ @register("load")                         app/main.py:15
```

追不到的（pyright 本身就不知道）：

- **參數沒標型別時的方法呼叫。** `def f(store): store.load()` 不會出現在 `Store.load` 的 caller 裡，
  因為 pyright 不知道 `store` 是什麼。改成 `def f(store: Store)` 就追得到。
- **動態分派。** `HANDLERS[name](arg)`、`getattr(obj, name)()`。看得到的是函式被放進去的地方
  （`◇ @register("load")`、`◇ {"load": handle_load}`），從那裡接下去要自己找。
- **透過基底類別的呼叫。** `b: Base; b.run()` 只算在 `Base.run`，不算在子類別的 `run`。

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
