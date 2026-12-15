#!/usr/bin/env bash
# 七個外掛的實機 demo（headless 跑，把渲染出來的畫面內容印在終端）
#   ./demo.sh              全部
#   ./demo.sh keyhint      只看某一段：keyhint / readtrail / callchain / hexpeek / binlens / cheatsheet / codemap
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NVIM="${NVIM:-nvim}"

SANDBOX="$(mktemp -d)"
export XDG_DATA_HOME="$SANDBOX/data"
export XDG_STATE_HOME="$SANDBOX/state"
export XDG_CACHE_HOME="$SANDBOX/cache"
export XDG_CONFIG_HOME="$SANDBOX/config"
trap 'rm -rf "$SANDBOX"' EXIT

export DEMO_ONLY="${1:-}"

"$NVIM" --clean --headless --cmd "set rtp+=$HERE" -l "$HERE/demo.lua"
