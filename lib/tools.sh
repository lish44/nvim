# 外部工具：检查版本、制定计划、安装、删除。
#
# 安装方式：
#   macOS  Homebrew（nvim、rg、fd、tree-sitter、Go、node、tmux、lazygit），pi 用 npm -g
#   Linux  固定版本的官方二进制装到 ~/.local/opt/nvim-env/<工具>-<版本>，链接到 ~/.local/bin；
#          git / curl / gcc / tmux 等系统软件用系统包管理器（需要 sudo，先询问）
#   两边   .NET SDK 用官方 dotnet-install.sh 装到 ~/.dotnet
# 机器上已有、版本够用的工具直接用，不重复安装。

NE_NPM_PI=@earendil-works/pi-coding-agent

# ── 语言（第 2 层起可选）────────────────────────────────────────────────────
# 显示顺序按占用从大到小。nvim 那边的对照见 nvim/lua/core/env.lua 和各插件模块的 lang 字段。
NE_ALL_LANGS="cs go bash proto markdown lua"

lang_label() {
  case "$1" in
    cs) echo "C#" ;;
    go) echo "Go" ;;
    bash) echo "Bash" ;;
    proto) echo "Proto" ;;
    markdown) echo "Markdown" ;;
    lua) echo "Lua" ;;
  esac
}

# 选这种语言要装的东西和大约占用
lang_desc() {
  case "$1" in
    cs) echo ".NET SDK、roslyn、csharpier、netcoredbg  约 1.1G" ;;
    go) echo "Go 工具链、gopls、delve、goimports、gofumpt  约 350M" ;;
    bash) echo "bash-language-server  约 30M，另需 node 80–230M（第 3 层本来就装）" ;;
    proto) echo "buf  约 45M" ;;
    markdown) echo "marksman  约 45M；第 3 层还有渲染和浏览器预览" ;;
    lua) echo "lua-language-server、stylua  约 30M" ;;
  esac
}

lang_on() { case " $NE_LANGS " in *" $1 "*) return 0 ;; esac; return 1; }

# "go,lua" / "all" / "none" -> 按 NE_ALL_LANGS 顺序排列的、空格分隔的列表；有不认识的名字时报错
langs_norm() {
  local arg x l out= want=" "
  arg=$(echo "$1" | tr 'A-Z,' 'a-z ')
  for x in $arg; do
    case "$x" in
      all) want=" $NE_ALL_LANGS " ;;
      none) ;;
      cs | c# | csharp) want="$want cs " ;;
      go | golang) want="$want go " ;;
      bash | sh | shell) want="$want bash " ;;
      proto | protobuf) want="$want proto " ;;
      markdown | md) want="$want markdown " ;;
      lua) want="$want lua " ;;
      *) die "--langs 里有不认识的语言：${x}（可选：go lua markdown proto bash cs，或 all / none）" ;;
    esac
  done
  for l in $NE_ALL_LANGS; do
    case "$want" in *" $l "*) out="$out $l" ;; esac
  done
  echo "${out# }"
}

langs_labels() {
  local l out=
  for l in $1; do out="${out}、$(lang_label "$l")"; done
  out=${out#、}
  echo "${out:-无}"
}

# 各层需要的工具（按安装顺序）。第 2 层起按语言选择（NE_LANGS）增减
tools_for_tier() {
  [ "$1" -ge 1 ] || return 0
  local t="git curl tar cc tmux nvim rg fd treesitter"
  if [ "$1" -ge 2 ]; then
    t="$t unzip"
    if lang_on cs; then t="$t icu"; fi
    if lang_on go; then t="$t go"; fi
    # node：bash-language-server 和 pi（第 3 层）要用
    if lang_on bash || [ "$1" -ge 3 ]; then t="$t node"; fi
    if lang_on cs; then t="$t dotnet"; fi
  fi
  if [ "$1" -ge 3 ]; then t="$t lazygit pi"; fi
  for x in $t; do
    # icu 只在 Linux 上需要单独装
    [ "$x" = icu ] && [ "$NE_OS" != linux ] && continue
    printf '%s ' "$x"
  done
}

tool_label() {
  case "$1" in
    cc) echo "C 编译器" ;;
    treesitter) echo "tree-sitter" ;;
    icu) echo "libicu" ;;
    dotnet) echo ".NET SDK" ;;
    *) echo "$1" ;;
  esac
}

# 工具的可执行文件（Linux 上链接到 ~/.local/bin 的）
tool_exes() {
  case "$1" in
    treesitter) echo tree-sitter ;;
    go) echo "go gofmt" ;;
    node) echo "node npm npx" ;;
    *) echo "$1" ;;
  esac
}

brew_formula() {
  case "$1" in
    nvim) echo neovim ;;
    rg) echo ripgrep ;;
    treesitter) echo tree-sitter-cli ;;
    *) echo "$1" ;;
  esac
}

# 可选工具：缺少时只警告
tool_optional() {
  case "$1" in cc | tmux | icu | unzip) return 0 ;; esac
  return 1
}

is_pinned() {
  case " $NE_PINNED_TOOLS " in *" $1 "*) return 0 ;; esac
  return 1
}

dotnet_exe() {
  if have dotnet; then
    command -v dotnet
  elif [ -x "$NE_DOTNET/dotnet" ]; then
    echo "$NE_DOTNET/dotnet"
  fi
  return 0
}

# 当前可用的版本；没有时输出空。存在即可的工具输出 1
tool_version() {
  case "$1" in
    nvim) have nvim && nvim --version 2>/dev/null | head -n 1 | ver_of ;;
    rg) have rg && rg --version 2>/dev/null | head -n 1 | ver_of ;;
    fd)
      if have fd; then
        fd --version 2>/dev/null | ver_of
      elif have fdfind; then
        fdfind --version 2>/dev/null | ver_of
      fi
      ;;
    treesitter) have tree-sitter && tree-sitter --version 2>/dev/null | ver_of ;;
    go) have go && go version 2>/dev/null | ver_of ;;
    node) have node && node --version 2>/dev/null | ver_of ;;
    dotnet)
      local d
      d=$(dotnet_exe)
      if [ -n "$d" ]; then
        "$d" --list-sdks 2>/dev/null | awk '{print $1}' | grep '^10\.' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1
      fi
      ;;
    git) have git && git --version 2>/dev/null | ver_of ;;
    curl) have curl && curl --version 2>/dev/null | head -n 1 | ver_of ;;
    tar | unzip) have "$1" && echo 1 ;;
    cc) { have cc || have gcc; } && echo 1 ;;
    icu)
      { ldconfig -p 2>/dev/null | grep -q libicuuc ||
        ls /usr/lib*/libicuuc.so* /usr/lib/*/libicuuc.so* >/dev/null 2>&1; } && echo 1
      ;;
    tmux) have tmux && tmux -V 2>/dev/null | ver_of ;;
    lazygit) have lazygit && lazygit --version 2>/dev/null | sed -n 's/.*, version=\([0-9][0-9.]*\).*/\1/p' ;;
    pi) have pi && pi --version 2>/dev/null | ver_of ;;
  esac
  return 0
}

# Linux 上 glibc 太旧时 tree-sitter 用兼容版本（见 lib/versions.sh）
ts_compat() { [ "$1" = treesitter ] && [ "$NE_OS" = linux ] && ! ver_ge "${NE_GLIBC:-0}" "$NE_GLIBC_treesitter"; }

tool_min() {
  local v
  if ts_compat "$1"; then
    echo "$NE_MIN_treesitter_compat"
    return
  fi
  eval "v=\${NE_MIN_$1:-1}"
  echo "$v"
}

tool_pinned() {
  local v
  if ts_compat "$1"; then
    echo "$NE_VER_treesitter_compat"
    return
  fi
  eval "v=\${NE_VER_$1:-}"
  echo "$v"
}

# 是不是本脚本装的（只升级 / 删除自己装的）
tool_owned() {
  local t=$1 how link
  how=$(state_get "installed.$t")
  if [ "$NE_OS" = linux ] && is_pinned "$t"; then
    link=$NE_BIN/$(tool_exes "$t" | cut -d' ' -f1)
    [ -L "$link" ] || return 1
    case "$(readlink "$link")" in "$NE_OPT"/*) return 0 ;; esac
    return 1
  fi
  [ -n "$how" ]
}

# Linux 系统包名
sys_pkg() {
  case "$NE_PKG:$1" in
    apt-get:cc) echo build-essential ;;
    apt-get:icu) echo libicu-dev ;;
    pacman:icu) echo icu ;;
    *:cc) echo gcc ;;
    *:icu) echo libicu ;;
    *) echo "$1" ;;
  esac
}

# ── 计划 ──────────────────────────────────────────────────────────────────
# 每个工具的结果存在 P_<工具>（动作）和 N_<工具>（说明）里。
# 动作：ok / install / upgrade / sys（系统包管理器）/ brew-missing / skip（缺少但可选）/ fail（缺少且装不了）

plan_tool() {
  local t=$1 v min pinned action note
  v=$(tool_version "$t")
  min=$(tool_min "$t")
  pinned=$(tool_pinned "$t")
  action=ok
  note=
  if [ "$NE_OS" = linux ] && is_pinned "$t"; then
    if tool_owned "$t"; then
      if [ "$v" = "$pinned" ]; then
        note="${v}（nvim-env 安装）"
      else
        action=upgrade
        note="${v:-?} -> $pinned"
      fi
    elif ver_ge "$v" "$min"; then
      note="已有 $v"
    else
      action=install
      note="${v:+现有 $v 太旧，}安装 $pinned 到 ~/.local"
    fi
  elif [ "$t" = dotnet ]; then
    if ver_ge "$v" "$min"; then
      note="已有 $v"
    else
      action=install
      note="安装 $pinned 到 ~/.dotnet"
    fi
  elif [ "$t" = pi ]; then
    if ver_ge "$v" "$min"; then
      note="已有 $v"
    else
      action=install
      note="${v:+现有 $v 太旧，}npm install -g $NE_NPM_PI"
    fi
  elif [ "$NE_OS" = mac ]; then
    case "$t" in
      git | curl | tar | unzip | cc)
        # 没有 Xcode 命令行工具时 /usr/bin/git、cc 只是弹安装窗口的外壳
        if { [ "$t" = git ] || [ "$t" = cc ]; } && ! xcode-select -p >/dev/null 2>&1; then
          if [ -z "$NE_PKG" ]; then
            action=brew-missing
            note="缺少 Xcode 命令行工具，安装 Homebrew 时一起装"
          else
            action=fail
            note="缺少 Xcode 命令行工具：请运行 xcode-select --install"
          fi
        elif ver_ge "$v" "$min"; then
          note="已有"
          if [ "$v" != 1 ]; then note="已有 $v"; fi
        else
          action=fail
          note="缺少"
        fi
        ;;
      *)
        if ver_ge "$v" "$min"; then
          note="已有 $v"
        elif [ -z "$NE_PKG" ]; then
          action=brew-missing
          note="需要 Homebrew"
        else
          action=install
          note="${v:+现有 $v 太旧，}brew install $(brew_formula "$t")"
        fi
        ;;
    esac
  else
    # Linux 系统软件
    if ver_ge "$v" "$min"; then
      note="已有"
      if [ "$v" != 1 ]; then note="已有 $v"; fi
    elif [ -n "$NE_PKG" ] && [ "$NE_CAN_SUDO" = 1 ]; then
      action=sys
      note="${v:+现有 $v 太旧，}用 $NE_PKG 安装 $(sys_pkg "$t")（需要 sudo）"
    elif tool_optional "$t"; then
      action=skip
      note="缺少，没有 sudo 或包管理器，跳过"
    else
      action=fail
      note="缺少，且没有 sudo 或包管理器，请先手动安装"
    fi
  fi
  eval "P_$t=\$action"
  eval "N_$t=\$note"
}

plan_get() { eval "echo \"\${P_$1:-}\""; }
note_get() { eval "echo \"\${N_$1:-}\""; }

# 制定并打印计划；返回 1 表示有无法满足的依赖
plan_tools() {
  local t a bad=0
  for t in $(tools_for_tier "$NE_TIER"); do
    plan_tool "$t"
    a=$(plan_get "$t")
    case "$a" in
      ok) ok "$(tool_label "$t")：$(note_get "$t")" ;;
      skip) warn "$(tool_label "$t")：$(note_get "$t")" ;;
      fail)
        printf '  %s✗%s %s：%s\n' "$C_R" "$C_0" "$(tool_label "$t")" "$(note_get "$t")"
        bad=1
        ;;
      *) printf '  %s+%s %s：%s\n' "$C_Y" "$C_0" "$(tool_label "$t")" "$(note_get "$t")" ;;
    esac
  done
  return $bad
}

# 计划里有没有要做的事
plan_has_work() {
  local t a
  for t in $(tools_for_tier "$NE_TIER"); do
    a=$(plan_get "$t")
    case "$a" in install | upgrade | sys | brew-missing) return 0 ;; esac
  done
  return 1
}

# ── 安装 ──────────────────────────────────────────────────────────────────

# 删除目录：只允许 $HOME 下面、且不含 .. 的路径
rm_tree() {
  local p=$1
  case "$p" in
    "$HOME"/?*) ;;
    *) die "拒绝删除 ${p}（不在 $HOME 下）" ;;
  esac
  case "$p" in *..*) die "拒绝删除 $p" ;; esac
  [ -e "$p" ] || [ -L "$p" ] || return 0
  run rm -rf -- "$p"
}

install_homebrew() {
  say "  安装 Homebrew（会要求输入登录密码）"
  if [ "$NE_DRY" = 1 ]; then
    say "  [dry-run] 运行 Homebrew 官方安装脚本"
    return
  fi
  local script
  script=$(mktemp)
  fetch https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh "$script"
  if [ "$NE_YES" = 1 ]; then
    NONINTERACTIVE=1 /bin/bash "$script" </dev/tty
  else
    /bin/bash "$script" </dev/tty
  fi
  rm -f "$script"
  detect_platform
  [ -n "$NE_BREW" ] || die "Homebrew 安装失败"
  eval "$("$NE_BREW" shellenv)"
  state_set brew.installed 1
}

# 用 sudo 运行系统包管理器。sudo 默认清掉环境变量，所以把代理设置显式带过去
sys_run() {
  local envs=() v
  for v in http_proxy https_proxy all_proxy no_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY; do
    if [ -n "${!v:-}" ]; then envs+=("$v=${!v}"); fi
  done
  if [ "$NE_DRY" = 1 ]; then
    run $NE_SUDO "$@" # dry-run 不打印代理（可能带密码）
  else
    run $NE_SUDO env ${envs[@]+"${envs[@]}"} "$@"
  fi
}

install_sys() {
  local pkgs=$*
  [ -z "$pkgs" ] && return 0
  say "  用 $NE_PKG 安装：$pkgs"
  case "$NE_PKG" in
    apt-get)
      sys_run apt-get -o Acquire::Retries=3 update -q
      sys_run env DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Retries=3 install -y -q $pkgs
      ;;
    dnf | yum) sys_run "$NE_PKG" install -y $pkgs ;;
    pacman) sys_run pacman -S --needed --noconfirm $pkgs ;;
    zypper) sys_run zypper --non-interactive install $pkgs ;;
  esac
}

# Linux：下载固定版本，校验 sha256，解压到 ~/.local/opt/nvim-env/<工具>-<版本>，链接到 ~/.local/bin
install_pinned() {
  local t=$1 v url sum want tmp dest e old
  v=$(tool_pinned "$t")
  url=$(pin_url "$t" "$v" "$NE_ARCH")
  want=$(awk -v t="$t" -v v="$v" -v a="$NE_ARCH" '$1 == t && $2 == v && $3 == a { print $4 }' "$NE_ROOT/lib/pins.txt")
  [ -n "$want" ] || die "lib/pins.txt 里没有 $t $v $NE_ARCH 的校验值（维护者需要运行 tools/pin.sh）"
  dest=$NE_OPT/$t-$v
  say "  安装 $(tool_label "$t") $v"
  if [ "$NE_DRY" = 1 ]; then
    say "  [dry-run] 下载 $url -> $dest"
    return
  fi
  tmp=$(mktemp -d)
  fetch "$url" "$tmp/pkg" || die "下载失败：$url"
  sum=$(sha256_of "$tmp/pkg")
  [ "$sum" = "$want" ] || die "$url 校验失败：sha256 是 ${sum}，应为 $want"
  rm_tree "$dest"
  mkdir -p "$dest" "$NE_BIN"
  case "$t" in
    treesitter)
      gunzip -c "$tmp/pkg" >"$dest/tree-sitter"
      chmod +x "$dest/tree-sitter"
      ;;
    *) tar -xzf "$tmp/pkg" -C "$dest" --strip-components=1 ;;
  esac
  rm -f "$tmp/pkg"
  rmdir "$tmp"
  for e in $(tool_exes "$t"); do
    if [ -x "$dest/bin/$e" ]; then
      ln -sfn "$dest/bin/$e" "$NE_BIN/$e"
    else
      ln -sfn "$dest/$e" "$NE_BIN/$e"
    fi
  done
  # 删掉同一工具的旧版本
  for old in "$NE_OPT/$t"-*; do
    if [ -d "$old" ] && [ "$old" != "$dest" ]; then rm_tree "$old"; fi
  done
  state_set "installed.$t" "$v"
  hash -r
}

install_dotnet() {
  local v script
  v=$(tool_pinned dotnet)
  say "  安装 .NET SDK $v 到 ~/.dotnet"
  if [ "$NE_DRY" = 1 ]; then
    say "  [dry-run] dotnet-install.sh --version $v --install-dir $NE_DOTNET"
    return
  fi
  script=$(mktemp)
  fetch https://dot.net/v1/dotnet-install.sh "$script" || die "下载 dotnet-install.sh 失败"
  bash "$script" --version "$v" --install-dir "$NE_DOTNET" --no-path || die ".NET SDK 安装失败"
  rm -f "$script"
  state_set installed.dotnet "$v"
  export DOTNET_ROOT=$NE_DOTNET
  export PATH="$NE_DOTNET:$PATH"
  hash -r
}

install_brew() {
  local t=$1 f
  f=$(brew_formula "$t")
  if "$NE_BREW" list --formula "$f" >/dev/null 2>&1; then
    run "$NE_BREW" upgrade "$f"
  else
    run "$NE_BREW" install "$f"
    state_set "installed.$t" brew
  fi
  hash -r
}

install_pi() {
  have npm || [ "$NE_DRY" = 1 ] || die "安装 pi 需要 npm（node）"
  run npm install -g "$NE_NPM_PI"
  state_set installed.pi npm
  hash -r
}

# 按计划安装
tools_apply() {
  local t a sys=
  for t in $(tools_for_tier "$NE_TIER"); do
    a=$(plan_get "$t")
    [ "$a" = brew-missing ] && {
      install_homebrew
      break
    }
  done
  for t in $(tools_for_tier "$NE_TIER"); do
    if [ "$(plan_get "$t")" = sys ]; then sys="$sys $(sys_pkg "$t")"; fi
  done
  install_sys $sys
  for t in $(tools_for_tier "$NE_TIER"); do
    a=$(plan_get "$t")
    case "$a" in
      install | upgrade | brew-missing) ;;
      *) continue ;;
    esac
    # macOS 的 git / cc 由 Homebrew 安装时顺带的 Xcode 命令行工具提供
    if [ "$NE_OS" = mac ] && { [ "$t" = git ] || [ "$t" = cc ]; }; then
      continue
    fi
    if [ "$t" = dotnet ]; then
      install_dotnet
    elif [ "$t" = pi ]; then
      install_pi
    elif [ "$NE_OS" = linux ]; then
      install_pinned "$t"
    else
      install_brew "$t"
    fi
  done
}

# ── 删除（降级 / 卸载）───────────────────────────────────────────────────

# 本脚本装的、只有高于 tier 的层才需要的工具
tools_removable() {
  local keep t
  keep=" $(tools_for_tier "$1") "
  for t in $(state_keys installed.); do
    case "$keep" in *" $t "*) continue ;; esac
    if tool_owned "$t"; then printf '%s ' "$t"; fi
  done
  return 0
}

tool_where() {
  case "$1" in
    dotnet) echo "$NE_DOTNET" ;;
    pi) echo "npm 全局包 $NE_NPM_PI" ;;
    *)
      if [ "$NE_OS" = linux ]; then
        echo "$NE_OPT/$1-$(state_get "installed.$1")"
      else
        echo "brew $(brew_formula "$1")"
      fi
      ;;
  esac
}

tool_size() {
  local p
  p=$(tool_where "$1")
  if [ -e "$p" ]; then size_of "$p"; fi
  return 0
}

tool_remove() {
  local t=$1 e
  case "$t" in
    dotnet) rm_tree "$NE_DOTNET" ;;
    pi) run npm uninstall -g "$NE_NPM_PI" ;;
    *)
      if [ "$NE_OS" = linux ]; then
        for e in $(tool_exes "$t"); do
          if [ -L "$NE_BIN/$e" ]; then run rm -f "$NE_BIN/$e"; fi
        done
        rm_tree "$NE_OPT/$t-$(state_get "installed.$t")"
      else
        run "$NE_BREW" uninstall "$(brew_formula "$t")"
      fi
      ;;
  esac
  state_del "installed.$t"
}
