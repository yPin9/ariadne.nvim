#!/usr/bin/env bash
# ariadne.nvim 一鍵安裝（Linux / WSL）
#
#   curl -fsSL https://raw.githubusercontent.com/yPin9/ariadne.nvim/main/install.sh | bash
#   或 clone 下來之後：./install.sh
#
# 做五件事：
#   1. 確認 Neovim >= 0.12，太舊或沒裝就抓官方 tarball 裝到 /opt
#   2. 裝 binutils（binlens 要）跟 clangd（callchain 追 C/C++ 要）
#   3. 裝 Python 的 LSP（callchain 追 Python 要）：有 npm 就裝 pyright，沒有就用 pipx 裝
#      basedpyright（自帶 Node，不用另外裝）
#   4. 寫 lazy.nvim 設定，含「開機自動更新 ariadne.nvim」
#   5. headless 跑一次 Lazy sync 把外掛拉下來，並確認 LSP 找得到
#
# 裝過了再跑一次 = 更新（外掛拉到最新、缺的 LSP 補裝）。
# clangd / pyright 不用另外設定：ariadne 找得到執行檔就會自動啟用（你自己設定過的不碰）。
# 已經有 nvim 設定的話不會蓋掉你的檔案，見下面 configure() 的分支。
#
# 環境變數：
#   NVIM_TAG=nightly     裝 nightly 而不是 stable
#   ARIADNE_PYTHON=0     不要裝 Python 的 LSP
#   ARIADNE_DIR=<路徑>   外掛用本機這份，不從 GitHub 拉（開發與 CI 用；不會自動更新）
set -euo pipefail

REPO="yPin9/ariadne.nvim"
PLUGIN_NAME="ariadne.nvim"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
NVIM_TAG="${NVIM_TAG:-stable}"

info() { printf '\033[36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m警告:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[31m錯誤:\033[0m %s\n' "$*" >&2; exit 1; }

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  command -v sudo >/dev/null 2>&1 && SUDO="sudo" || die "不是 root 又沒有 sudo，裝不了系統套件"
fi

# ---------------------------------------------------------------- 1. Neovim

nvim_ok() {
  command -v nvim >/dev/null 2>&1 || return 1
  local v major minor
  v=$(nvim --version | head -1 | sed 's/^NVIM v//')
  major=${v%%.*}; v=${v#*.}; minor=${v%%.*}
  [ "$major" -gt 0 ] || [ "$minor" -ge 12 ]
}

install_nvim() {
  local arch asset tmp
  case "$(uname -m)" in
    x86_64|amd64)  arch="x86_64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) die "不支援的架構 $(uname -m)，請自行安裝 Neovim 0.12+" ;;
  esac
  asset="nvim-linux-${arch}.tar.gz"
  tmp=$(mktemp -d)
  info "下載 Neovim ${NVIM_TAG} (${arch})"
  curl -fsSL -o "$tmp/$asset" \
    "https://github.com/neovim/neovim/releases/download/${NVIM_TAG}/${asset}" \
    || die "下載失敗，換個 tag 試試：NVIM_TAG=nightly bash install.sh"
  info "解開到 /opt 並連結到 /usr/local/bin/nvim"
  $SUDO rm -rf "/opt/nvim-linux-${arch}"
  $SUDO tar -C /opt -xzf "$tmp/$asset"
  $SUDO ln -sf "/opt/nvim-linux-${arch}/bin/nvim" /usr/local/bin/nvim
  rm -rf "$tmp"
  hash -r
  nvim_ok || die "裝完還是抓不到 0.12+，檢查 PATH 有沒有被舊的 nvim 蓋掉：command -v nvim"
}

# ---------------------------------------------------------------- 2. 相依

APT_UPDATED=""

# 用系統的套件管理器裝；套件名不同的在這裡換（clangd 在 Fedora 叫 clang-tools-extra）
pkg_install() {
  local pkgs=("$@")
  if command -v apt-get >/dev/null 2>&1; then
    info "apt install ${pkgs[*]}"
    [ -n "$APT_UPDATED" ] || { $SUDO apt-get update -qq; APT_UPDATED=1; }
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "${pkgs[@]}"
  elif command -v dnf >/dev/null 2>&1; then
    pkgs=("${pkgs[@]/#clangd/clang-tools-extra}")
    info "dnf install ${pkgs[*]}"
    $SUDO dnf install -y "${pkgs[@]}"
  elif command -v pacman >/dev/null 2>&1; then
    pkgs=("${pkgs[@]/#clangd/clang}"); pkgs=("${pkgs[@]/#pipx/python-pipx}")
    info "pacman -S ${pkgs[*]}"
    $SUDO pacman -S --noconfirm --needed "${pkgs[@]}"
  else
    warn "認不出套件管理器，請自行安裝：${pkgs[*]}"
    return 1
  fi
}

install_deps() {
  local missing=()
  command -v git >/dev/null     || missing+=(git)
  command -v curl >/dev/null    || missing+=(curl)
  [ -e /etc/ssl/certs/ca-certificates.crt ] || [ ! -d /etc/ssl ] || missing+=(ca-certificates)
  command -v objdump >/dev/null || missing+=(binutils)
  command -v clangd >/dev/null  || missing+=(clangd)
  [ ${#missing[@]} -eq 0 ] && { info "相依套件都在"; return; }
  pkg_install "${missing[@]}" || warn "有套件沒裝成：${missing[*]}（後面用到的步驟可能會失敗）"
}

have_python_lsp() {
  local exe
  for exe in pyright-langserver basedpyright-langserver; do
    command -v "$exe" >/dev/null 2>&1 && return 0
    [ -x "$HOME/.local/bin/$exe" ] && return 0
    [ -x "$HOME/.npm-global/bin/$exe" ] && return 0
  done
  return 1
}

# pylsp、jedi-language-server 不支援 call hierarchy，所以就算裝了也還是要 pyright 系的
install_python_lsp() {
  [ "${ARIADNE_PYTHON:-1}" = 0 ] && { info "ARIADNE_PYTHON=0，不裝 Python 的 LSP"; return; }
  if have_python_lsp; then info "Python 的 LSP（pyright）已經在"; return; fi

  if command -v npm >/dev/null 2>&1; then
    info "npm install -g pyright"
    local prefix
    prefix=$(npm prefix -g 2>/dev/null || echo /usr/local)
    if [ -w "$prefix/lib" ] || [ -w "$prefix" ]; then
      npm install -g pyright && return
    else
      $SUDO npm install -g pyright && return
    fi
    warn "npm 裝 pyright 失敗，改用 pipx 裝 basedpyright"
  fi

  # 沒有 Node.js：basedpyright 的 pip 套件自帶 Node，pipx 裝在 ~/.local/bin
  command -v pipx >/dev/null 2>&1 || pkg_install pipx || true
  if command -v pipx >/dev/null 2>&1; then
    info "pipx install basedpyright"
    if pipx install basedpyright; then
      pipx ensurepath >/dev/null 2>&1 || true
      return
    fi
  fi
  warn "Python 的 LSP 沒裝成，callchain 追不了 Python。自己裝一個：npm install -g pyright 或 pipx install basedpyright"
}

# ---------------------------------------------------------------- 3. 設定

# ARIADNE_DIR 有給：外掛改用本機那份（lazy.nvim 的 dir = ...）
use_local_dir() {
  [ -n "${ARIADNE_DIR:-}" ] || return 0
  local f="$1" dir
  dir=$(cd "$ARIADNE_DIR" && pwd)
  sed -i "s|\"yPin9/ariadne.nvim\",|dir = \"$dir\", name = \"ariadne.nvim\",|" "$f"
  info "外掛用本機的 $dir"
}

write_standalone_config() {
  mkdir -p "$CONFIG_DIR"
  cat > "$CONFIG_DIR/init.lua" <<'LUA'
vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

-- bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  local out = vim.fn.system({
    "git", "clone", "--filter=blob:none", "--branch=stable",
    "https://github.com/folke/lazy.nvim.git", lazypath,
  })
  if vim.v.shell_error ~= 0 then
    error("lazy.nvim clone failed:\n" .. out)
  end
end
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
  {
    "yPin9/ariadne.nvim",
    config = function()
      require("ariadne").setup({
        keyhint   = { timeoutlen = 300 },
        readtrail = { context_lines = 4 },
      })
    end,
  },
}, {
  -- 每小時背景檢查一次有無更新，有就通知
  checker = { enabled = true, notify = true, frequency = 3600 },
  change_detection = { notify = false },
})

-- 開機時背景自動更新 ariadne.nvim（只動這一個外掛）
-- 注意：拉下來的新程式碼要下次開 nvim 才生效
vim.api.nvim_create_autocmd("VimEnter", {
  callback = function()
    require("lazy").update({ plugins = { "ariadne.nvim" }, show = false })
  end,
})
LUA
  use_local_dir "$CONFIG_DIR/init.lua"
  info "已寫入 $CONFIG_DIR/init.lua"
}

write_spec_file() {
  local dest="$CONFIG_DIR/lua/plugins/ariadne.lua"
  mkdir -p "$(dirname "$dest")"
  cat > "$dest" <<'LUA'
-- ariadne.nvim — 由 install.sh 產生
return {
  "yPin9/ariadne.nvim",
  config = function()
    require("ariadne").setup({
      keyhint   = { timeoutlen = 300 },
      readtrail = { context_lines = 4 },
    })

    -- 開機時背景自動更新（只動這一個外掛）
    -- 注意：拉下來的新程式碼要下次開 nvim 才生效
    vim.api.nvim_create_autocmd("VimEnter", {
      once = true,
      callback = function()
        require("lazy").update({ plugins = { "ariadne.nvim" }, show = false })
      end,
    })
  end,
}
LUA
  use_local_dir "$dest"
  info "已寫入 $dest（沒有動你原本的 init.lua）"
  echo
  echo "  想加上「每小時檢查更新並通知」，在你的 lazy.setup 第二個參數補一行："
  echo "      checker = { enabled = true, notify = true, frequency = 3600 },"
  echo
}

configure() {
  if [ ! -f "$CONFIG_DIR/init.lua" ] && [ ! -f "$CONFIG_DIR/init.vim" ]; then
    info "沒有既有設定，寫一份完整的"
    write_standalone_config
    return
  fi

  if grep -rqs "ariadne" "$CONFIG_DIR"; then
    info "設定裡已經有 ariadne 了，不動設定，只更新外掛"
    return
  fi

  if [ -d "$CONFIG_DIR/lua/plugins" ] || grep -rqs "lazy.nvim" "$CONFIG_DIR"; then
    info "偵測到既有的 lazy.nvim 設定，只加一個 plugin spec"
    write_spec_file
    return
  fi

  warn "$CONFIG_DIR 已經有設定，但看不出是 lazy.nvim。"
  warn "不動你的檔案 — 片段寫到 $CONFIG_DIR/ariadne-snippet.lua，請自行接進去。"
  mkdir -p "$CONFIG_DIR"
  cat > "$CONFIG_DIR/ariadne-snippet.lua" <<'LUA'
-- 手動安裝：clone 之後把 rtp 指過去
--   git clone https://github.com/yPin9/ariadne.nvim.git ~/ariadne.nvim
vim.opt.rtp:prepend(vim.fn.expand("~/ariadne.nvim"))
require("ariadne").setup({
  keyhint   = { timeoutlen = 300 },
  readtrail = { context_lines = 4 },
})

-- 自動更新
vim.api.nvim_create_autocmd("VimEnter", {
  callback = function()
    vim.system({ "git", "-C", vim.fn.expand("~/ariadne.nvim"), "pull", "--ff-only" })
  end,
})
LUA
  exit 0
}

# ---------------------------------------------------------------- 4. 跑起來

bootstrap() {
  info "headless 跑 Lazy sync，把外掛拉下來"
  nvim --headless "+Lazy! sync" +qa 2>&1 | sed 's/^/    /' || true
}

verify() {
  local out lsp
  out=$(nvim --headless -c 'lua pcall(function() print(package.loaded["ariadne"] and "LOADED" or "NOT-LOADED") end)' -c q 2>&1 | tr -d '\r')
  case "$out" in
    *LOADED*) info "ariadne 載入成功" ;;
    *) warn "自動驗證沒過，開 nvim 打 :Lazy 看一下狀態"; return ;;
  esac

  # 開機跑完（VimEnter）之後 ariadne 啟用了哪些 LSP
  lsp=$(nvim --headless \
    -c 'lua vim.schedule(function() local ok, l = pcall(require, "ariadne.lsp"); io.stdout:write("LSP=" .. (ok and table.concat(l.enabled, ",") or "") .. "\n"); vim.cmd("qa!") end)' \
    2>&1 | tr -d '\r' | sed -n 's/.*LSP=//p' | tail -1) || true
  case ",$lsp," in *,clangd,*) info "callchain 追 C/C++：clangd 已啟用" ;; *)
    if command -v clangd >/dev/null 2>&1; then info "callchain 追 C/C++：用你自己設定的 clangd"
    else warn "找不到 clangd，callchain 追不了 C/C++"; fi ;;
  esac
  case ",$lsp," in *pyright,*) info "callchain 追 Python：${lsp##*,} 已啟用" ;; *)
    if have_python_lsp; then info "callchain 追 Python：用你自己設定的 pyright"
    else warn "找不到 pyright，callchain 追不了 Python"; fi ;;
  esac
}

# ---------------------------------------------------------------- main

echo
info "ariadne.nvim 安裝開始"

# 先裝相依：下載 Neovim 要 curl，最小安裝的系統（容器、新開的 VM）不一定有
install_deps

if nvim_ok; then
  info "Neovim $(nvim --version | head -1 | sed 's/^NVIM //') 版本夠新"
else
  install_nvim
fi

install_python_lsp
configure
bootstrap
verify

cat <<'DONE'

  裝好了。開 nvim 之後試試：

    :Lazy                看外掛狀態
    :Codemap             在專案根目錄開，先看全貌
    :CallchainIn         游標放在 C 或 Python 的函式裡，看誰呼叫它
    :BinLens /bin/ls     抓一個真的 ELF 來玩
    <leader>?            (空白 + ?) 搜指令
    :help ariadne        文件

  之後 push 到 GitHub，VM 這邊下次開 nvim 會在背景自動 pull，
  但新程式碼要「再重開一次 nvim」才生效。
  想立刻套用就在 nvim 裡： :Lazy update ariadne.nvim 然後重開。
  或者再跑一次 ./install.sh，效果一樣，順便補裝缺的 LSP。

  pyright 若是用 pipx 裝的（在 ~/.local/bin），開新的終端機 PATH 才會有它；
  nvim 不受影響，ariadne 會自己去那裡找。

DONE
