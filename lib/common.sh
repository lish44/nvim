# 公共函数：输出、询问、执行（支持 --dry-run）、版本比较、状态文件、标记块。
# 兼容 macOS 自带的 bash 3.2：不用关联数组、不用 ${x,,}、不用 mapfile。

NE_DRY=${NE_DRY:-0} # 1 = 只显示要做什么
NE_YES=${NE_YES:-0} # 1 = 所有询问都回答"是"

if [ -t 1 ]; then
  C_B=$(printf '\033[1m'); C_R=$(printf '\033[31m'); C_G=$(printf '\033[32m')
  C_Y=$(printf '\033[33m'); C_D=$(printf '\033[2m'); C_0=$(printf '\033[0m')
else
  C_B=; C_R=; C_G=; C_Y=; C_D=; C_0=
fi

say() { printf '%s\n' "$*"; }
step() { printf '\n%s==> %s%s\n' "$C_B" "$*" "$C_0"; }
ok() { printf '  %s✓%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '  %s!%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
err() { printf '%s错误：%s%s\n' "$C_R" "$*" "$C_0" >&2; }
die() {
  err "$*"
  exit 1
}

# 执行命令；--dry-run 时只打印
run() {
  if [ "$NE_DRY" = 1 ]; then
    printf '  %s[dry-run]%s %s\n' "$C_D" "$C_0" "$*"
    return 0
  fi
  "$@"
}

# 有没有可用的终端用来提问（curl | bash 时标准输入是管道，改从 /dev/tty 读）
has_tty() { [ -r /dev/tty ] && (: </dev/tty) 2>/dev/null; }

# ask "问题" [默认 y|n]：回答是返回 0
ask() {
  local q=$1 def=${2:-y} hint ans
  if [ "$NE_YES" = 1 ]; then
    say "  $q [自动：是]"
    return 0
  fi
  if [ "$NE_DRY" = 1 ]; then
    say "  $q [dry-run：按是处理]"
    return 0
  fi
  has_tty || die "需要回答问题，但没有终端。可以加 --yes 全部回答是。"
  if [ "$def" = y ]; then hint='[Y/n]'; else hint='[y/N]'; fi
  while :; do
    printf '  %s%s%s %s ' "$C_B" "$q" "$C_0" "$hint" >/dev/tty
    IFS= read -r ans </dev/tty || ans=
    case "$ans" in
      '') [ "$def" = y ] && return 0 || return 1 ;;
      y | Y | yes | 是) return 0 ;;
      n | N | no | 否) return 1 ;;
    esac
  done
}

# choose "问题" 默认值 选项...：输出选中的选项
choose() {
  local q=$1 def=$2 ans o
  shift 2
  if [ "$NE_YES" = 1 ] || [ "$NE_DRY" = 1 ]; then
    echo "$def"
    return
  fi
  has_tty || die "需要回答问题，但没有终端。请用命令行参数指定（见 --help）。"
  while :; do
    printf '  %s%s%s [%s，默认 %s] ' "$C_B" "$q" "$C_0" "$(echo "$*" | tr ' ' '/')" "$def" >/dev/tty
    IFS= read -r ans </dev/tty || ans=
    if [ -z "$ans" ]; then ans=$def; fi
    for o in "$@"; do
      if [ "$o" = "$ans" ]; then
        echo "$ans"
        return
      fi
    done
  done
}

# ── 版本 ──────────────────────────────────────────────────────────────────

# 从一段文字里取第一个版本号（1.2 / 1.2.3）
ver_of() { grep -Eo '[0-9]+(\.[0-9]+)+' | head -n 1; }

# ver_ge a b：a >= b 返回 0。只比较数字部分，最多 4 段
ver_ge() {
  local a=$1 b=$2 i x y
  [ -z "$a" ] && return 1
  for i in 1 2 3 4; do
    x=$(echo "$a" | cut -d. -f$i | tr -cd '0-9')
    y=$(echo "$b" | cut -d. -f$i | tr -cd '0-9')
    x=${x:-0}
    y=${y:-0}
    [ "$x" -gt "$y" ] && return 0
    [ "$x" -lt "$y" ] && return 1
  done
  return 0
}

have() { command -v "$1" >/dev/null 2>&1; }

# ── 下载 ──────────────────────────────────────────────────────────────────

fetch() {
  local url=$1 dest=$2
  local progress=-s
  if [ -t 2 ]; then progress=-#; fi
  curl -fL $progress --retry 3 --connect-timeout 20 -o "$dest" "$url"
}

sha256_of() {
  if have sha256sum; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

# ── 状态文件（key=value，一行一个）────────────────────────────────────────

state_get() {
  [ -f "$NE_STATE" ] || return 0
  awk -v k="$1" 'index($0, k "=") == 1 { v = substr($0, length(k) + 2) } END { if (v != "") print v }' "$NE_STATE"
}

state_set() {
  [ "$NE_DRY" = 1 ] && return 0
  mkdir -p "$(dirname "$NE_STATE")"
  state_del "$1"
  echo "$1=$2" >>"$NE_STATE"
}

state_del() {
  [ "$NE_DRY" = 1 ] && return 0
  [ -f "$NE_STATE" ] || return 0
  awk -v k="$1" 'index($0, k "=") != 1' "$NE_STATE" >"$NE_STATE.tmp"
  mv "$NE_STATE.tmp" "$NE_STATE"
}

# 列出某个前缀下的 key（去掉前缀）
state_keys() {
  [ -f "$NE_STATE" ] || return 0
  awk -v p="$1" 'index($0, p) == 1 { k = $0; sub(/=.*/, "", k); print substr(k, length(p) + 1) }' "$NE_STATE"
}

# ── 标记块：在别人的配置文件里只改标记之间的内容 ────────────────────────────

NE_MARK_BEGIN='# >>> nvim-env >>>'
NE_MARK_END='# <<< nvim-env <<<'

block_has() { [ -f "$1" ] && grep -qF "$NE_MARK_BEGIN" "$1"; }

# 第一次改某个文件前备份一份
backup_once() {
  local f=$1 key
  key="backup:$f"
  [ -n "$(state_get "$key")" ] && return 0
  if [ ! -f "$f" ]; then
    state_set "$key" - # 文件是 nvim-env 新建的，不用备份
    return 0
  fi
  local bak="$f.nvim-env-bak-$NE_TS"
  run cp -p "$f" "$bak"
  state_set "$key" "$bak"
  if [ "$NE_DRY" != 1 ]; then say "  已备份 $f -> $bak"; fi
}

# 去掉文件里的标记块（输出到标准输出）
block_strip() {
  awk -v b="$NE_MARK_BEGIN" -v e="$NE_MARK_END" '
    $0 == b { skip = 1; next }
    $0 == e { skip = 0; next }
    !skip { print }
  ' "$1"
}

# block_put 文件 内容：替换（或追加）标记块
block_put() {
  local f=$1 content=$2
  if [ "$NE_DRY" = 1 ]; then
    say "  [dry-run] 在 $f 写入 nvim-env 标记块"
    return 0
  fi
  mkdir -p "$(dirname "$f")"
  backup_once "$f"
  {
    if [ -f "$f" ]; then
      block_strip "$f" | awk 'NF { blank = 0 } !NF { blank++ } blank < 2'
    fi
    printf '\n%s\n%s\n%s\n' "$NE_MARK_BEGIN" "$content" "$NE_MARK_END"
  } >"$f.nvim-env-tmp"
  mv "$f.nvim-env-tmp" "$f"
  state_set "block:$f" 1
}

# block_del 文件：删除标记块；文件只剩空白时删除文件
block_del() {
  local f=$1
  block_has "$f" || {
    state_del "block:$f"
    return 0
  }
  if [ "$NE_DRY" = 1 ]; then
    say "  [dry-run] 删除 $f 里的 nvim-env 标记块"
    return 0
  fi
  block_strip "$f" >"$f.nvim-env-tmp"
  if grep -q '[^[:space:]]' "$f.nvim-env-tmp"; then
    mv "$f.nvim-env-tmp" "$f"
  else
    rm -f "$f.nvim-env-tmp" "$f"
  fi
  state_del "block:$f"
}

# 目录或文件占用的空间
size_of() { du -sch "$@" 2>/dev/null | tail -n 1 | awk '{print $1}'; }
