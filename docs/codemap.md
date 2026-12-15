# codemap.nvim

> [ariadne.nvim](../README.md) 的一部分。安裝與整體設定見 [README](../README.md)；
> nvim 裡查 `:help codemap`。

剛接手一個專案時的第一眼：從哪裡開始讀？

## 為什麼

打開陌生專案，第一個問題不是「這個函式在做什麼」，而是「**從哪裡開始讀**」。
通常的做法是 `tree`、`cloc`、`git log`、`grep -rn "int main"` 輪流敲一遍，
再把結果記在腦袋裡。codemap 把這些一次攤在一個側欄：

- **語言**：用了哪些、各多少行
- **入口點**：程式從哪裡進來（`main`、`module_init`、`__main__`、Go 的 `init`…），越像真正入口的排越前面
- **建置與說明**：Makefile / CMakeLists.txt / Cargo.toml / `compile_commands.json` / README 在哪
- **目錄**：依行數排，可以逐層展開
- **最常改的程式碼**：git 歷史裡最常被動到的檔（通常是核心，也通常最難懂）
- **下一步**：根據上面這些給的建議，例如 C 專案沒有 `compile_commands.json` 時提醒你 callchain 會追不到

每一項都可以 `<CR>` 跳過去、`a` 記進 [readtrail](./readtrail.md) 當成這次讀碼的起點、
`Q` 灌進 quickfix，或 `x` 匯出成 markdown（交接文件、讀碼筆記的開頭）。

```
 codemap  http-server
 4 檔 · 22 行 · git 42 個 commit（2023-01-02 ～ 2026-12-01）
 <CR> 開 · <Tab> 展開 · a 記進 readtrail · Q →qf · x 匯出
 R 重掃 · ]] / [[ 上下段落 · g? 全部鍵位 · q 關

 下一步
   • 先讀 README.md：作者想讓你知道的事
   • 從入口 main（src/main.c:1）開始，<leader>co 看它呼叫了誰

 語言
   C                  2 檔        17 行  █████████░░░  77%
   Markdown           1 檔         3 行  ██░░░░░░░░░░  14%

 入口點（程式從哪裡進來）
   main                        src/main.c:1

 建置與說明
   make                Makefile
   說明                README.md

 目錄（依行數）
   ▾ ./                                  4 檔        22 行  C
     ▸ src/                              2 檔        17 行  C
       README.md                                   3 行
```

## 安裝

```lua
require("ariadne").setup({ codemap = {} })
```

零依賴。有 git 的話會用 `git ls-files`（尊重 `.gitignore`）並算熱點；
沒有 git 就自己走目錄（跳過隱藏目錄與 `node_modules`、`build`、`target` 等）。

## 命令

| 命令 | 做什麼 |
|---|---|
| `:Codemap [dir]` | 打開鳥瞰（預設是目前專案；同一個 nvim 裡有掃過就用快取） |
| `:Codemap! [dir]` | 重新掃描再打開 |
| `:CodemapQf` | 入口點、熱點、建置檔灌進 quickfix |
| `:CodemapExport [path]` | 匯出 markdown（預設 `<專案>/.codemap.md`） |

## 鳥瞰視窗內

| 鍵 | 做什麼 |
|---|---|
| `<CR>` | 打開這個檔（入口點會停在那一行）/ 展開這個目錄 |
| `p` | 預覽，焦點留在鳥瞰視窗 |
| `<Tab>` | 展開 / 收合目錄 |
| `a` | 記進 readtrail（tag = `entry`） |
| `Q` | 入口點、熱點、建置檔灌進 quickfix |
| `x` | 匯出 markdown |
| `R` | 重新掃描 |
| `]]` / `[[` | 下一段 / 上一段 |
| `q` / `<Esc>` | 關 |

## 鍵位（keyhint 綁的）

| 鍵 | 做什麼 |
|---|---|
| `<leader>mm` | 專案鳥瞰 |
| `<leader>mr` | 重新掃描再打開 |
| `<leader>mq` | 入口點與熱點灌進 quickfix |
| `<leader>mx` | 匯出 markdown |

## 設定

```lua
require("codemap").setup({
  max_files = 20000,           -- 超過就只掃前面這些（kernel 等級的專案請對子目錄跑 :Codemap drivers/net）
  max_file_size = 1024 * 1024, -- 比這大的檔不讀內容，只算檔數
  hot_commits = 500,           -- 熱點看最近幾個 commit
  hot_limit = 10,              -- 熱點列幾個
  depth = 1,                   -- 目錄樹一開始展開幾層
  files_per_dir = 8,           -- 展開的目錄底下最多列幾個檔（依行數）
  export_file = ".codemap.md",
  window = { position = "left", width = 64 },
  keymaps = false,             -- true = 套用預設 <leader>m* 鍵位（用 keyhint 的話保持 false）
})
```

### 入口點規則

認得的入口：

| 語言 | 規則 |
|---|---|
| C / C++ | `int main(` / `void main(` / K&R 的 `main(`、`module_init(`、`__attribute__((constructor))` |
| Python | `if __name__ == "__main__":`、`__main__.py` |
| Go | `func main()`、`func init()` |
| Rust | `fn main(`（含 `async fn main`） |
| Java / Kotlin | `static void main(`、`fun main(` |

結尾是分號的（`int main(void);`）是宣告不是定義，不算。
排序：不在 test 裡的優先 → 專案主要語言的優先 → 目錄淺的優先。

想加自己的規則，往 `require("codemap.scan").ENTRY_RULES` 塞：

```lua
table.insert(require("codemap.scan").ENTRY_RULES, {
  langs = { "C" }, quick = "app_main", pat = "^%s*void%s+app_main%s*%(", label = "app_main（ESP-IDF）",
})
```

`quick` 是純字串，先用它篩一遍檔案內容，命中了才逐行比 `pat`（Lua pattern），大專案才不會慢。

## API

```lua
local cm = require("codemap")
local map = cm.get(root, force)        -- 掃描結果（有快取）
-- map.total / map.langs / map.entries / map.build / map.docs / map.tree / map.hot / map.git / map.hints
cm.to_quickfix(map, open)
cm.to_readtrail(map, "src/main.c", 12, "註記")
require("codemap.export").build(map)   -- markdown 的 lines
```

## 限制

- 行數是實際行數（含空行與註解），要精確的程式碼行數請用 `cloc` / `tokei`。
- 入口點是 pattern 比對，不是語法分析：巨集包起來的 `main`、框架註冊的入口（Flask route、Spring）認不出來。
- 掃描是同步的。一般專案不到一秒；上萬個檔的專案第一次會等幾秒，之後用快取（`R` 重掃）。
