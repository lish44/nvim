#!/usr/bin/env bash
# nvim-env 安装脚本（macOS / Linux）
#
#   一行安装：curl -fsSL https://raw.githubusercontent.com/lish44/nvim/main/install.sh | bash -s -- --tier 2
#   要走代理时，下载脚本的 curl 也要加：
#     curl -x http://127.0.0.1:10809 -fsSL <同上> | bash -s -- --proxy http://127.0.0.1:10809 --tier 2
#   在仓库里：./install.sh [--tier N] [--langs LIST] [--dry-run] [--check] [--uninstall] [--proxy URL] [--yes]
#
# 重新运行即升级：按仓库里的版本表升级脚本自己装的工具，同步插件，补装缺少的东西。
set -eu

usage() {
  cat <<'EOF'
用法：install.sh [选项]

  --tier N        安装第 N 层：1 基础编辑 / 2 开发和调试 / 3 完整（只支持 macOS）
                  不指定时沿用上次的层级，第一次安装会询问
  --langs LIST    第 2 层起支持的语言，逗号分隔：go,lua,markdown,proto,bash,cs
                  也可以是 all（全部）或 none。不指定时沿用上次的选择，第一次会询问
  --check         只检查，不做任何修改
  --dry-run       显示要做的事，不实际执行
  --uninstall     卸载（逐项确认）
  --proxy URL     下载走代理，推荐 HTTP 代理：http://127.0.0.1:10809
                  也接受 socks5://（按 socks5h 远程解析域名），但 C# 工具（NuGet）不支持
                  不加时使用环境里的 https_proxy / http_proxy
  --icons         终端有 Nerd Font，显示图标
  --no-icons      终端没有 Nerd Font，用纯文字
  -y, --yes       所有询问都回答"是"（自动化用）
  -h, --help      显示帮助
EOF
}

# ── 参数 ──────────────────────────────────────────────────────────────────
NE_MODE=install
NE_TIER=
NE_LANGS_ARG=
NE_ICONS=
NE_PROXY=
NE_DRY=0
NE_YES=0
NE_ARGV=("$@")
while [ $# -gt 0 ]; do
  case "$1" in
    --tier) NE_TIER=${2:-}; shift ;;
    --tier=*) NE_TIER=${1#*=} ;;
    --langs) NE_LANGS_ARG=${2:-}; [ -n "$NE_LANGS_ARG" ] || NE_LANGS_ARG=none; shift ;;
    --langs=*) NE_LANGS_ARG=${1#*=}; [ -n "$NE_LANGS_ARG" ] || NE_LANGS_ARG=none ;;
    --check) NE_MODE=check ;;
    --dry-run) NE_DRY=1 ;;
    --uninstall) NE_MODE=uninstall ;;
    --proxy) NE_PROXY=${2:-}; shift ;;
    --proxy=*) NE_PROXY=${1#*=} ;;
    --icons) NE_ICONS=true ;;
    --no-icons) NE_ICONS=false ;;
    -y | --yes) NE_YES=1 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "未知参数：$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# 代理：所有下载（curl、git、npm、go、dotnet、mason）都读这些环境变量。
# socks5 改成 socks5h：由代理解析域名，避免本地 DNS 污染。npm 只读 https_proxy / http_proxy。
if [ -n "$NE_PROXY" ]; then
  case "$NE_PROXY" in
    http://* | https://* | socks5h://*) ;;
    socks5://* | socks://*) NE_PROXY="socks5h://${NE_PROXY#*://}" ;;
    *://*)
      echo "不支持的代理协议：${NE_PROXY}（用 http:// 或 socks5://）" >&2
      exit 2
      ;;
    *) NE_PROXY="http://$NE_PROXY" ;;
  esac
  export http_proxy=$NE_PROXY https_proxy=$NE_PROXY HTTP_PROXY=$NE_PROXY HTTPS_PROXY=$NE_PROXY
  export all_proxy=$NE_PROXY ALL_PROXY=$NE_PROXY
fi

# ── 通过 curl | bash 运行时：先把仓库 clone 下来，再运行仓库里的 install.sh ─────
script_dir() {
  local src=${BASH_SOURCE[0]:-}
  case "$src" in '' | bash | -bash | */bash) return 1 ;; esac
  local d
  d=$(cd "$(dirname "$src")" && pwd)
  [ -f "$d/lib/common.sh" ] || return 1
  echo "$d"
}

if ! NE_ROOT=$(script_dir); then
  repo=${NVIM_ENV_REPO:-https://github.com/lish44/nvim.git}
  branch=${NVIM_ENV_BRANCH:-main}
  dest=${NVIM_ENV_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/nvim-env}
  if ! command -v git >/dev/null 2>&1; then
    echo "需要 git。macOS：xcode-select --install；Linux：用系统包管理器安装 git" >&2
    exit 1
  fi
  if [ -d "$dest/.git" ]; then
    echo "==> 更新仓库 $dest"
    git -C "$dest" pull --ff-only
  else
    [ -e "$dest" ] && { echo "$dest 已存在且不是 git 仓库，请先移走" >&2; exit 1; }
    echo "==> clone ${repo}（${branch}）到 $dest"
    mkdir -p "$(dirname "$dest")"
    git clone --branch "$branch" "$repo" "$dest"
  fi
  NE_CLONED=1 exec bash "$dest/install.sh" ${NE_ARGV[@]+"${NE_ARGV[@]}"}
fi

. "$NE_ROOT/lib/common.sh"
. "$NE_ROOT/lib/versions.sh"
. "$NE_ROOT/lib/detect.sh"
. "$NE_ROOT/lib/tools.sh"
. "$NE_ROOT/lib/deploy.sh"

detect_platform
detect_paths

# 任何一步失败都会停下；重新运行会跳过已完成的部分
set -E
trap 'err "安装中断（退出码 $?）。处理上面的错误后重新运行 install.sh 即可继续"' ERR

# 记下原始环境（判断 shell 配置要不要改），然后让本脚本能找到自己装的工具
NE_ORIG_PATH=$PATH
NE_ORIG_DOTNET_ROOT=${DOTNET_ROOT:-}
export PATH="$NE_BIN:$PATH"
if [ -x "$NE_DOTNET/dotnet" ]; then
  export PATH="$NE_DOTNET:$PATH"
  export DOTNET_ROOT=${DOTNET_ROOT:-$NE_DOTNET}
fi
if [ "$NE_OS" = mac ] && [ -n "${NE_BREW:-}" ] && ! have brew; then
  eval "$("$NE_BREW" shellenv)"
fi

# ── nvim 无界面步骤（core/provision.lua）──────────────────────────────────

# nvim_provision 步骤 [层级]：逐行显示结果，返回 nvim 的退出码
nvim_provision() {
  local steps=$1 tier=${2:-$NE_TIER} rc line
  if [ "$NE_DRY" = 1 ]; then
    say "  [dry-run] nvim --headless：$steps"
    return 0
  fi
  local langs
  langs=$(echo "$NE_LANGS" | tr ' ' ',')
  NVIM_APPNAME=$NE_APPNAME NVIM_ENV_TIER=$tier NVIM_ENV_LANGS=${langs:-none} \
    nvim --headless --cmd 'let g:nvim_env_provision = 1' \
    -c "lua require('core.provision').run('$steps')" </dev/null 2>&1 | tr '\r' '\n' | {
    while IFS= read -r line; do
      case "$line" in
        'OK '*) ok "${line#OK }" ;;
        'WARN '*) warn "${line#WARN }" ;;
        'FAIL '*) printf '  %s✗%s %s\n' "$C_R" "$C_0" "${line#FAIL }" ;;
        'EXTRA '* | 'MASON '*) echo "$line" ;;
        E[0-9]*:* | *Error* | *error:*) printf '  %s%s%s\n' "$C_D" "$line" "$C_0" ;;
      esac
    done
  }
  rc=${PIPESTATUS[0]}
  return "$rc"
}

# 当前层和语言选择不用的插件和 mason 工具：设置 X_PLUGINS、X_MASON（空格分隔）
X_PLUGINS=
X_MASON=
nvim_extras() {
  local out
  X_PLUGINS=
  X_MASON=
  [ "$NE_DRY" = 1 ] && return 0
  have nvim && bootstrap_is_ours || return 0
  out=$(nvim_provision extras "$1" || true)
  X_PLUGINS=$(echo "$out" | sed -n 's/^EXTRA //p' | tr '\n' ' ')
  X_MASON=$(echo "$out" | sed -n 's/^MASON //p' | tr '\n' ' ')
}

# ── 安装 / 升级 ───────────────────────────────────────────────────────────

pick_tier() {
  local prev=$1
  if [ -n "$NE_TIER" ]; then
    :
  elif [ -n "$prev" ]; then
    NE_TIER=$prev
    say "  沿用上次的第 $prev 层（用 --tier N 修改）"
  else
    say "  1 基础编辑：键位、主题、查找、treesitter"
    say "  2 开发和调试：LSP、补全、格式化、调试（Go / Lua / C# / Bash / Proto / Markdown）"
    if [ "$NE_OS" = mac ]; then say "  3 完整：pi 集成、lazygit、Markdown 预览、Unity 调试"; fi
    if [ "$NE_OS" = mac ]; then
      NE_TIER=$(choose "安装第几层？" 2 1 2 3)
    else
      NE_TIER=$(choose "安装第几层？" 1 1 2)
    fi
  fi
  case "$NE_TIER" in 1 | 2 | 3) ;; *) die "--tier 只能是 1、2、3" ;; esac
  if [ "$NE_OS" = linux ] && [ "$NE_TIER" = 3 ]; then
    die "第 3 层只支持 macOS，Linux 最多装第 2 层"
  fi
}

# 语言：--langs > 上次的选择 > 询问（第 1 层不问）。设置 NE_LANGS 和 NE_LANGS_RECORD（是否写进引导文件）
pick_langs() {
  local prev=$1 l i ans n ok drop
  NE_LANGS_RECORD=1
  if [ -n "$NE_LANGS_ARG" ]; then
    NE_LANGS=$(langs_norm "$NE_LANGS_ARG") || exit 2
  elif [ -n "$prev" ]; then
    NE_LANGS=$(langs_norm "$prev")
    if [ "$NE_TIER" -ge 2 ]; then say "  沿用上次的语言：$(langs_labels "$NE_LANGS")（用 --langs 修改）"; fi
    return
  elif [ "$NE_TIER" -lt 2 ]; then
    NE_LANGS=$NE_ALL_LANGS
    NE_LANGS_RECORD=0 # 第 1 层用不到；以后升到第 2 层时再问
    return
  else
    say "  选择第 2 层支持的语言（没选的语言照样有语法高亮，但没有补全、跳转、格式化和调试）："
    i=1
    for l in $NE_ALL_LANGS; do
      say "    $i $(printf '%-9s' "$(lang_label "$l")") $(lang_desc "$l")"
      i=$((i + 1))
    done
    if [ "$NE_YES" = 1 ] || [ "$NE_DRY" = 1 ]; then
      NE_LANGS=$NE_ALL_LANGS
      say "  输入要去掉的编号 [自动：全选]"
    else
      has_tty || die "需要选择语言，但没有终端。请用 --langs 指定（见 --help）。"
      while :; do
        printf '  %s输入要去掉的编号（空格分隔），直接回车全选：%s ' "$C_B" "$C_0" >/dev/tty
        IFS= read -r ans </dev/tty || ans=
        ok=1
        drop=" "
        for n in $(echo "$ans" | tr ',，' '  '); do
          case "$n" in
            [1-6]) drop="$drop$n " ;;
            *) ok=0 ;;
          esac
        done
        [ "$ok" = 1 ] && break
        say "  只能输入 1–6 的编号"
      done
      NE_LANGS=
      i=1
      for l in $NE_ALL_LANGS; do
        case "$drop" in *" $i "*) ;; *) NE_LANGS="$NE_LANGS $l" ;; esac
        i=$((i + 1))
      done
      NE_LANGS=${NE_LANGS# }
    fi
  fi
  if [ "$NE_TIER" -ge 2 ]; then say "  语言：$(langs_labels "$NE_LANGS")"; fi
}

pick_icons() {
  local prev=$1
  [ -n "$NE_ICONS" ] && return
  if [ -n "$prev" ]; then
    NE_ICONS=$prev
  elif ask "终端已经在用 Nerd Font 吗？（是：显示图标；否：用纯文字）" y; then
    NE_ICONS=true
  else
    NE_ICONS=false
  fi
}

# 当前生效的代理（https 下载用的那个）
proxy_now() { echo "${https_proxy:-${HTTPS_PROXY:-${all_proxy:-${ALL_PROXY:-}}}}"; }

proxy_check() {
  local p
  p=$(proxy_now)
  [ -n "$p" ] || return 0
  # 只显示 协议://主机:端口，不显示用户名密码
  say "  代理：$(echo "$p" | sed -E 's#://[^@/]*@#://#')"
  case "$p" in
    socks5h://*)
      if [ "$NE_TIER" -ge 2 ] && lang_on cs; then
        warn "dotnet（NuGet）不支持 socks5h 代理：C# 工具（roslyn、csharpier）可能装不上"
        say "    建议改用 HTTP 代理，例如 naiveproxy 再开一个 --listen=http://127.0.0.1:10809"
      fi
      ;;
  esac
}

do_install() {
  local prev_tier prev_icons prev_langs downgrade=0 rm_tools= rm_plugins= rm_mason= rm_mason_pkgs= prune=0 t
  local dropped= l
  step "nvim-env（$NE_OS ${NE_ARCH}）"
  say "  仓库：$NE_ROOT"
  if [ "$NE_DRY" = 1 ]; then say "  ${C_Y}dry-run：只显示要做的事${C_0}"; fi
  prev_tier=$(state_get tier)
  if [ -z "$prev_tier" ]; then prev_tier=$(bootstrap_get tier); fi
  prev_icons=$(bootstrap_get icons)
  prev_langs=$(bootstrap_langs)
  pick_tier "$prev_tier"
  pick_langs "$prev_langs"
  pick_icons "$prev_icons"
  proxy_check

  step "检查工具（第 $NE_TIER 层）"
  if ! plan_tools; then
    [ "$NE_DRY" = 1 ] || die "有无法自动安装的依赖（✗），处理后重新运行"
  fi

  # 降级或去掉了语言：列出不再需要的东西（上次没记录语言时按全选算）
  if [ -n "$prev_tier" ] && [ "$NE_TIER" -ge 2 ]; then
    for l in $(langs_norm "${prev_langs:-all}"); do
      if ! lang_on "$l"; then dropped="$dropped $l"; fi
    done
  fi
  if [ -n "$prev_tier" ] && { [ "$NE_TIER" -lt "$prev_tier" ] || [ -n "$dropped" ]; }; then
    if [ "$NE_TIER" -lt "$prev_tier" ]; then downgrade=1; fi
    rm_tools=$(tools_removable "$NE_TIER")
    nvim_extras "$NE_TIER"
    rm_plugins=$X_PLUGINS
    rm_mason_pkgs=$X_MASON
    if [ "$NE_TIER" -lt 2 ] && [ -d "$NE_NVIM_DATA/mason" ]; then
      rm_mason=$NE_NVIM_DATA/mason
      rm_mason_pkgs=
    fi
    if [ -n "$rm_tools$rm_plugins$rm_mason$rm_mason_pkgs" ]; then
      if [ "$downgrade" = 1 ]; then
        step "从第 $prev_tier 层降到第 $NE_TIER 层，以下内容不再需要"
      else
        step "去掉了 $(langs_labels "$dropped")，以下内容不再需要"
      fi
      for t in $rm_tools; do
        say "  - $(tool_label "$t")：$(tool_where "$t")  $(tool_size "$t")"
      done
      if [ -n "$rm_plugins" ]; then say "  - 插件：$rm_plugins"; fi
      if [ -n "$rm_mason" ]; then say "  - mason 工具：$rm_mason  $(size_of "$rm_mason")"; fi
      if [ -n "$rm_mason_pkgs" ]; then say "  - mason 工具：$rm_mason_pkgs"; fi
      ask "安装时一起删除这些？" n && prune=1
    fi
  fi

  ask "开始安装？" y || exit 0

  if plan_has_work; then
    step "安装工具"
    tools_apply
  fi

  step "部署配置"
  deploy_bootstrap
  deploy_env
  deploy_tmux
  if [ "$NE_TIER" -ge 3 ]; then
    deploy_lazygit
    deploy_pi
  elif [ "$downgrade" = 1 ] && [ "$prev_tier" -ge 3 ]; then
    undeploy_lazygit
    undeploy_pi
  fi
  state_set tier "$NE_TIER"
  state_set repo "$NE_ROOT"
  if [ "${NE_CLONED:-0}" = 1 ]; then state_set repo.cloned 1; fi

  step "安装插件、treesitter 解析器和开发工具（第一次需要几分钟）"
  local steps="sync,parsers,tools"
  if [ "$prune" = 1 ]; then steps="prune,$steps"; fi
  local failed=0
  nvim_provision "$steps" || failed=1

  if [ "$prune" = 1 ]; then
    for t in $rm_tools; do
      tool_remove "$t"
      ok "已删除 $(tool_label "$t")"
    done
    if [ -n "$rm_mason" ]; then
      rm_tree "$rm_mason"
      ok "已删除 mason 工具"
    fi
    deploy_env >/dev/null # 去掉 env.sh 里不再需要的路径
  fi

  if [ "$failed" = 1 ]; then
    step "完成，但有失败项"
    say "  ${C_Y}见上面的 ✗。处理后（比如换 HTTP 代理）重新运行 install.sh，会只补装失败的部分${C_0}"
  else
    step "完成"
    say "  第 $NE_TIER 层已安装。运行 nvim 开始使用；:EnvInfo 查看状态。"
  fi
  if [ "${NE_NEED_NEW_SHELL:-0}" = 1 ]; then
    say "  ${C_Y}重新打开终端（或运行 . ${NE_ENV_SH}）后 PATH 才生效${C_0}"
  fi
  say "  以后更新：cd $NE_ROOT && git pull && ./install.sh"
  # 用 exit 而不是 return：避免触发 ERR 陷阱打印"安装中断"
  [ "$failed" = 0 ] || exit 1
}

# ── 检查 ──────────────────────────────────────────────────────────────────

do_check() {
  local bad=0 rc tier
  step "nvim-env 检查（$NE_OS ${NE_ARCH}）"
  tier=${NE_TIER:-$(state_get tier)}
  if [ -z "$tier" ]; then tier=$(bootstrap_get tier); fi
  if [ -z "$tier" ]; then
    say "  还没有安装 nvim-env"
    exit 1
  fi
  NE_TIER=$tier
  NE_LANGS=$(langs_norm "${NE_LANGS_ARG:-$(bootstrap_langs)}") || exit 2
  if [ -z "$NE_LANGS_ARG" ] && [ -z "$(bootstrap_langs)" ]; then NE_LANGS=$NE_ALL_LANGS; fi
  say "  仓库：$NE_ROOT"
  say "  层级：$tier"
  if [ "$tier" -ge 2 ]; then say "  语言：$(langs_labels "$NE_LANGS")"; fi

  step "工具"
  plan_tools || bad=1
  plan_has_work && bad=1

  step "配置"
  if bootstrap_is_ours; then
    ok "引导文件：$(bootstrap_file)（第 $(bootstrap_get tier) 层，图标 $(bootstrap_get icons)）"
  else
    printf '  %s✗%s 引导文件：%s 不是 nvim-env 的\n' "$C_R" "$C_0" "$(bootstrap_file)"
    bad=1
  fi
  rc=$(detect_rc)
  if [ -n "$rc" ] && block_has "$rc"; then
    ok "shell 配置：$rc 加载 env.sh"
  elif env_sh_content >/dev/null && [ "$NE_ENV_NEEDED" = 1 ]; then
    warn "shell 配置：当前环境缺少 env.sh 里的设置"
  fi
  if block_has "$(detect_tmux_conf)"; then ok "tmux 配置：$(detect_tmux_conf)"; fi
  if [ "$tier" -ge 3 ]; then
    if block_has "$(lazygit_conf)"; then ok "lazygit 配置：$(lazygit_conf)"; fi
    if have pi && pi_has_package; then ok "pi 扩展：已加载"; else warn "pi 扩展：没有加载"; fi
  fi

  if have nvim && bootstrap_is_ours; then
    step "nvim"
    nvim_provision status "$tier" || bad=1
  fi
  echo
  if [ "$bad" = 0 ]; then
    say "  ${C_G}一切正常${C_0}"
  else
    say "  ${C_Y}有需要处理的项目，重新运行 install.sh 可以补装${C_0}"
  fi
  return $bad
}

# ── 卸载 ──────────────────────────────────────────────────────────────────

do_uninstall() {
  local tools t bak data_dirs= d
  step "卸载 nvim-env"
  tools=$(tools_removable 0)
  bak=$(state_get backup.nvim)
  # 插件、nvim-treesitter 编译的解析器和查询文件、mason 工具
  for d in "$NE_NVIM_DATA/site/pack/core" "$NE_NVIM_DATA/site/parser" "$NE_NVIM_DATA/site/parser-info" \
    "$NE_NVIM_DATA/site/queries" "$NE_NVIM_DATA/mason"; do
    if [ -d "$d" ]; then data_dirs="$data_dirs $d"; fi
  done

  say "  会删除："
  if bootstrap_is_ours; then say "  - nvim 引导文件：$NE_NVIM_CONFIG"; fi
  state_keys block: | while IFS= read -r f; do say "  - $f 里的 nvim-env 标记块"; done
  if [ -n "$(state_get pi.package)$(state_get pi.editor)" ]; then say "  - pi 的 nvim-env 扩展和外部编辑器设置"; fi
  if [ -d "$NE_DIR" ]; then say "  - ${NE_DIR}（env.sh、状态文件）"; fi
  say "  不会删除：系统包管理器装的软件（git、gcc、tmux 等）、配置文件的备份、nvim 的撤销历史（${NE_STATE_HOME}/${NE_APPNAME}）"
  ask "继续？" n || exit 0

  # 先撤销需要 pi / node 的设置，再删工具
  undeploy_pi
  undeploy_blocks

  if [ -n "$tools" ]; then
    say "  脚本安装的工具："
    for t in $tools; do say "  - $(tool_label "$t")：$(tool_where "$t")  $(tool_size "$t")"; done
    if ask "删除这些工具？" n; then
      # pi 依赖 node，倒序删除
      for t in pi lazygit dotnet node go treesitter fd rg nvim tmux; do
        case " $tools " in *" $t "*) tool_remove "$t" && ok "已删除 $(tool_label "$t")" ;; esac
      done
    fi
  fi

  if bootstrap_is_ours; then
    rm_tree "$NE_NVIM_CONFIG"
    ok "已删除 $NE_NVIM_CONFIG"
    if [ -n "$bak" ] && [ -d "$bak" ] && ask "恢复原来的 nvim 配置（${bak}）？" y; then
      run mv "$bak" "$NE_NVIM_CONFIG"
      ok "已恢复 $NE_NVIM_CONFIG"
    fi
  fi

  if [ -n "$data_dirs" ]; then
    say "  插件和开发工具：${data_dirs}（$(size_of $data_dirs)）"
    if ask "删除？" n; then
      for d in $data_dirs; do rm_tree "$d"; done
      ok "已删除插件和开发工具"
    fi
  fi

  local cloned
  cloned=$(state_get repo.cloned)
  rm_tree "$NE_DIR"
  ok "已删除 $NE_DIR"
  # 工具都删光后留下的空目录
  if [ "$NE_DRY" != 1 ]; then rmdir "$NE_OPT" 2>/dev/null || true; fi

  if [ "$cloned" = 1 ] && ask "删除仓库 ${NE_ROOT}？" n; then
    rm_tree "$NE_ROOT"
    ok "已删除 $NE_ROOT"
  fi
  step "卸载完成"
}

case "$NE_MODE" in
  check) do_check ;;
  uninstall) do_uninstall ;;
  *) do_install ;;
esac
