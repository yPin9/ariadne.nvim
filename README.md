# ariadne.nvim

Seven Lua plugins for reading unfamiliar codebases and binaries in Neovim.
Pure Lua, no external Lua dependencies, 746 assertions running headless on real Neovim.

| Plugin | What it does |
|---|---|
| [codemap](./docs/codemap.md) | First look at a project you just inherited: languages, entry points (`main`, `module_init`, `__main__`…), build files, biggest directories, most-changed code, and where to start |
| [readtrail](./docs/readtrail.md) | Mark, annotate and reorder the spots you read; export a markdown reading note with code snippets |
| [callchain](./docs/callchain.md) | Expand LSP call hierarchy into a navigable tree; jump along calls, export, send to quickfix |
| [hexpeek](./docs/hexpeek.md) | Paged hex view, multi-type byte inspection, `??` wildcard signature search, backed-up patching |
| [binlens](./docs/binlens.md) | Drive `readelf` / `objdump` / `nm` / `strings` from inside Neovim: symbols, disassembly, xrefs, address↔offset |
| [cheatsheet](./docs/cheatsheet.md) | Floating cheatsheets with filtering, plus a docked sidebar that follows the window you are in; 6 built in (nvim / gdb / binutils / radare2 / tags / this suite) |
| [keyhint](./docs/keyhint.md) | which-key style prefix hints, `g?` for the current window, `<leader>?` searchable command palette |

The first three are for reading source, the next two for reading binaries, the last two
for remembering how to use any of it.

## Learn it interactively

Open [`tutorial/index.html`](./tutorial/index.html) in a browser: eight short lessons
(in Traditional Chinese) in a simulated Neovim where you press the real keys. No
install, works offline.

## Install

One repo, one spec, all seven plugins.

**One-shot (Linux / WSL)**

```bash
curl -fsSL https://raw.githubusercontent.com/yPin9/ariadne.nvim/main/install.sh | bash
# or
git clone https://github.com/yPin9/ariadne.nvim.git && ./ariadne.nvim/install.sh
```

Installs Neovim 0.12+ from the official tarball if the system one is missing or too
old, pulls binutils and clangd, installs a Python language server (pyright via npm, or
basedpyright via pipx when there is no Node), writes a lazy.nvim config, bootstraps
headless, and checks that callchain can find the servers. Run it again to update.
CI runs it on a bare `ubuntu:24.04` container and then traces real C and Python call
chains with the servers it installed.
It never clobbers an existing Neovim config — with lazy.nvim already set up it only
drops a spec into `lua/plugins/`; with anything else it writes a snippet to the side
and leaves your files alone. `NVIM_TAG=nightly` to track nightly instead of stable.

ariadne turns on clangd and pyright / basedpyright by itself when it finds them, so
there is no LSP config to write. Servers you already enable yourself (including ccls)
are left alone; `require("ariadne").setup({ lsp = false })` turns this off.

Once a server attaches, the usual navigation keys work in that buffer — nothing to
add to your `init.lua`:

| Key | Does |
|-----|------|
| `gd` / `gD` | go to definition / declaration (`Ctrl-o` brings you back) |
| `grr` / `gri` | references / implementation (Neovim's own defaults, kept as they are) |
| `gy` | go to type definition |
| `K` | hover: signature and docs |
| `<leader>vd` / `<leader>sd` | open the definition in a split to the right / below |

Keys are only bound when the server supports that feature, and keys you or another
plugin already mapped are left alone. Works with any LSP server, not just clangd and
pyright. Change or turn off single keys with `navigation = { keymaps = { … } }`, or all
of them with `navigation = false` (`:help ariadne-navigation`).

**lazy.nvim**

```lua
{
  "yPin9/ariadne.nvim",
  config = function()
    require("ariadne").setup({
      keyhint = { timeoutlen = 300 },
      readtrail = { context_lines = 4 },
      -- disable = { "binlens" },
    })
  end,
}
```

**packer / vim-plug / manual**

```lua
vim.opt.rtp:prepend("/path/to/ariadne.nvim")
require("ariadne").setup({})
```

Each plugin also works standalone:

```lua
require("hexpeek").setup({})
require("readtrail").setup({ keymaps = true })
```

Full annotated example: [example-config.lua](./example-config.lua) — also sets up the
companion plugins keyhint knows about (telescope, fugitive, gitsigns, diffview, nvim-bqf, …):
install any of them and their keys show up under `<leader>f` / `<leader>g`.

> Keymaps are bound by keyhint (`apply_keymaps = true`, on by default), so the other
> plugins keep `keymaps = false` — what the hints show and what the keys do come from
> the same table. Not using keyhint? Set `keymaps = true` per plugin instead.

## Requirements

- **Neovim 0.12+** (`vim.uv`, `vim.system`, `vim.fs.joinpath`, winbar `%{% %}`, float `footer`)
- **callchain**: an LSP server with call hierarchy support (clangd for C/C++, needs `compile_commands.json`;
  pyright or basedpyright for Python — pylsp and jedi-language-server don't support it)
- **binlens**: binutils (`readelf` `objdump` `nm` `strings`; Ubuntu: `apt install binutils`)
- The other five have no external dependencies (codemap uses git when it is there)

## Usage

**Reading source**

```
:Codemap                  first look: entry points, build files, most-changed code
  → a on an entry point   start a readtrail from it
gd / grr to move around, Ctrl-o to come back, <leader>vd to read a definition side by side
  → :CallchainIn 3        who eventually calls this function (3 levels deep)
  → <CR> to follow the chain, :ReadtrailAdd +key to record what you learned
  → :ReadtrailExport      a markdown note with the code snippets included
```

**Reading a binary**

```
:BinLens ./prog           attach a binary, open the symbol table
  → f to filter, <CR> to disassemble, <CR> again to follow a call, <BS> to go back
  → X for xrefs, x to jump into hexpeek at that address
  → :HexFind e8 ?? ?? ?? ??  scan for a signature
  → :HexPatch 0x1f6 90 90    patch it (writes a .bak first)
```

**Forgot a key?** Hold `<leader>` and wait · `g?` for the current window ·
`<leader>?` to search and run commands · `<leader>K` docks a cheatsheet sidebar
that follows the window you are in (disassembly and hex get `binutils`, source
and quickfix get the native nvim reading keys, a gdb terminal gets `gdb` — each
stacked with this suite's own sheet).

Both pipelines feed quickfix, so `]q` / `[q` walk the results.
Docs are also in Neovim: `:help ariadne`, `:help readtrail`, `:help hexpeek`, …

## Demo

```bash
./demo.sh              # all seven
./demo.sh keyhint      # just one
```

Loads the plugins headless, renders for real, and prints what each window actually
contains. Test material is a scratch project plus real ELF files from the system;
it cleans up after itself.

## Tests

```bash
./tests/run.sh              # everything
./tests/run.sh hexpeek      # one module
```

CI runs them on Linux with Neovim 0.12.0 and the current stable, plus the
platform-independent modules on macOS, plus `install.sh` end to end (see above).

Real Neovim, not mocks, with `XDG_DATA_HOME` pointed at a temp directory.

```
ariadne 13 · binlens 84 · callchain 94 · cheatsheet 81 · codemap 121 · hexpeek 89 · keyhint 100 · navigation 83 · readtrail 81
ALL GREEN (746 assertions)
```

## Notes

- Core modules are UI-free and injectable (`callchain.lsp.provider`, `binlens.tools.names`,
  `keyhint.popup.getchar`), which is how the interactive loops get tested.
- `hexpeek` is a read-only viewer plus explicit `:HexPatch` — editing hex like text is
  deliberately not supported.
- `binlens` address↔offset conversion is ELF-only; the `objdump` / `nm` paths are not.
- Developed and verified on WSL. Native Windows Neovim is untested.

## License

MIT, see [LICENSE](./LICENSE).
