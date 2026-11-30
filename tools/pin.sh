#!/usr/bin/env bash
# 维护者用：按 lib/versions.sh 的版本下载 Linux 安装包，重新生成 lib/pins.txt（sha256）。
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/lib/versions.sh"

tmp=$(mktemp -d)
trap 'rm -f "$tmp"/dl; rmdir "$tmp"' EXIT
out="$ROOT/lib/pins.txt.new"
{
  echo "# 由 tools/pin.sh 生成，不要手改。格式：工具 版本 架构 sha256"
  for item in $NE_PINNED_TOOLS $NE_PIN_EXTRA; do
    tool=${item%%:*}
    if [ "$item" = "$tool" ]; then eval "v=\$NE_VER_$tool"; else v=${item#*:}; fi
    for arch in x86_64 arm64; do
      url=$(pin_url "$tool" "$v" "$arch")
      echo "下载 $url" >&2
      curl -fsSL --retry 3 -o "$tmp/dl" "$url"
      sum=$(shasum -a 256 "$tmp/dl" 2>/dev/null || sha256sum "$tmp/dl")
      echo "$tool $v $arch ${sum%% *}"
    done
  done
} >"$out"
mv "$out" "$ROOT/lib/pins.txt"
echo "已写入 lib/pins.txt" >&2
