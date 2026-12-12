#!/usr/bin/env bash
# 跑所有 headless 測試。
#   ./tests/run.sh              全跑
#   ./tests/run.sh hexpeek      只跑一個
#   NVIM=~/.local/bin/nvim ./tests/run.sh
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
NVIM="${NVIM:-nvim}"

# 測試用的獨立 XDG 家目錄：軌跡 JSON 等資料不會弄髒你的真環境
SANDBOX="$(mktemp -d)"
export XDG_DATA_HOME="$SANDBOX/data"
export XDG_STATE_HOME="$SANDBOX/state"
export XDG_CACHE_HOME="$SANDBOX/cache"
export XDG_CONFIG_HOME="$SANDBOX/config"
trap 'rm -rf "$SANDBOX"' EXIT

filter="${1:-}"
rc=0
for spec in "$HERE"/*_spec.lua; do
  name="$(basename "$spec" _spec.lua)"
  [[ -n "$filter" && "$name" != "$filter" ]] && continue
  "$NVIM" --clean --headless \
    --cmd "set rtp+=$ROOT" \
    --cmd "lua package.path = '$HERE/?.lua;' .. package.path" \
    -l "$spec" || rc=1
  echo
done

if [[ $rc -eq 0 ]]; then
  echo "ALL GREEN"
else
  echo "SOME TESTS FAILED"
fi
exit $rc
