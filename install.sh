#!/usr/bin/env bash
# ariadne.nvim 一鍵安裝（Linux / WSL）
#
#   curl -fsSL https://raw.githubusercontent.com/yPin9/ariadne.nvim/main/install.sh | bash
#
# 做四件事：
#   1. 確認 Neovim >= 0.12，太舊或沒裝就抓官方 tarball 裝到 /opt
#   2. 裝 binutils（binlens 要）跟 clangd（callchain 要）
#   3. 寫 lazy.nvim 設定，含「開機自動更新 ariadne.nvim」
#   4. headless 跑一次 Lazy sync 把外掛拉下來
#
# 已經有 nvim 設定的話不會蓋掉你的檔案，見下面 configure() 的分支。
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

install_deps() {
  local missing=()
  command -v git >/dev/null     || missing+=(git)
  command -v curl >/dev/null    || missing+=(curl)
  command -v objdump >/dev/null || missing+=(binutils)
  command -v clangd >/dev/null  || missing+=(clangd)
  [ ${#missing[@]} -eq 0 ] && { info "相依套件都在"; return; }

  if command -v apt-get >/dev/null 2>&1; then
    info "apt install ${missing[*]}"
    $SUDO apt-get update -qq
    $SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}"
  elif command -v dnf >/dev/null 2>&1; then
    info "dnf install ${missing[*]}"
    $SUDO dnf install -y "${missing[@]}"
  elif command -v pacman >/dev/null 2>&1; then
    info "pacman -S ${missing[*]}"
    $SUDO pacman -S --noconfirm "${missing[@]}"
  else
    warn "認不出套件管理器，請自行安裝：${missing[*]}"
  fi
}

# ---------------------------------------------------------------- 3. 設定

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
    info "設定裡已經有 ariadne 了，跳過不動"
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
  local out
  out=$(nvim --headless -c 'lua pcall(function() print(package.loaded["ariadne"] and "LOADED" or "NOT-LOADED") end)' -c q 2>&1 | tr -d '\r')
  case "$out" in
    *LOADED*) info "ariadne 載入成功" ;;
    *) warn "自動驗證沒過，開 nvim 打 :Lazy 看一下狀態" ;;
  esac
}

# ---------------------------------------------------------------- main

echo
info "ariadne.nvim 安裝開始"

if nvim_ok; then
  info "Neovim $(nvim --version | head -1 | sed 's/^NVIM //') 版本夠新"
else
  install_nvim
fi

install_deps
configure
bootstrap
verify

cat <<'DONE'

  裝好了。開 nvim 之後試試：

    :Lazy                看外掛狀態
    :BinLens /bin/ls     抓一個真的 ELF 來玩
    <leader>?            (空白 + ?) 搜指令
    :help ariadne        文件

  之後 push 到 GitHub，VM 這邊下次開 nvim 會在背景自動 pull，
  但新程式碼要「再重開一次 nvim」才生效。
  想立刻套用就在 nvim 裡： :Lazy update ariadne.nvim 然後重開。

DONE
