# 部署配置：nvim 引导文件、env.sh 和 shell 配置、tmux、lazygit、pi。
# 改别人的配置文件前先询问，第一次修改前备份，改动用标记包裹。

NE_BOOT_MARK='nvim-env 本机引导文件'

bootstrap_file() { echo "$NE_NVIM_CONFIG/init.lua"; }

bootstrap_is_ours() { [ -f "$(bootstrap_file)" ] && grep -qF "$NE_BOOT_MARK" "$(bootstrap_file)"; }

# 现有引导文件里的设置（重新运行时沿用）
bootstrap_get() {
  bootstrap_is_ours || return 0
  sed -n "s/^ *$1 = \\([^,]*\\),.*/\\1/p" "$(bootstrap_file)" | head -n 1 | tr -d "'"
}

lua_str() { printf "'%s'" "$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e "s/'/\\\\'/g")"; }

# 引导文件里记录的语言：空格分隔的列表；选了"无"时输出 none；没有记录（旧版本或只装过第 1 层）时输出空
bootstrap_langs() {
  local v
  bootstrap_is_ours || return 0
  grep -q "^ *langs = {" "$(bootstrap_file)" || return 0
  v=$(sed -n "s/^ *langs = {\(.*\)},.*/\1/p" "$(bootstrap_file)" | head -n 1 | tr -d "'," | xargs)
  echo "${v:-none}"
}

# lua 表：{ 'go', 'lua' }
langs_lua() {
  local l out=
  for l in $1; do out="$out '$l',"; done
  out=${out%,}
  echo "{${out} }"
}

deploy_bootstrap() {
  local f dir bak
  f=$(bootstrap_file)
  dir=$NE_NVIM_CONFIG
  if [ -e "$dir" ] && ! bootstrap_is_ours; then
    bak="$dir.bak-$NE_TS"
    say "  已有 nvim 配置：$dir"
    ask "把它移到 $bak 并换成 nvim-env？" y || die "不替换现有配置就无法继续"
    run mv "$dir" "$bak"
    state_set backup.nvim "$bak"
  fi
  local langs_line=
  if [ "${NE_LANGS_RECORD:-0}" = 1 ]; then
    langs_line="
  langs = $(langs_lua "$NE_LANGS"), -- 第 2 层起支持的语言（install.sh --langs 修改）"
  fi
  if [ "$NE_DRY" = 1 ]; then
    say "  [dry-run] 写入 ${f}（第 $NE_TIER 层，图标 ${NE_ICONS}${langs_line:+，语言 $(langs_labels "$NE_LANGS")}）"
    return
  fi
  mkdir -p "$dir"
  cat >"$f" <<EOF
-- ${NE_BOOT_MARK}（由 install.sh 生成，不进仓库；重新运行 install.sh 会覆盖）
vim.g.nvim_env = {
  root = $(lua_str "$NE_ROOT"), -- 仓库位置
  tier = $NE_TIER, -- 1 基础编辑 / 2 开发和调试 / 3 完整
  icons = $NE_ICONS, -- 终端没有 Nerd Font 时改为 false${langs_line}
}
dofile(vim.g.nvim_env.root .. '/nvim/init.lua')
EOF
  ok "引导文件：$f"
}

# ── env.sh 与 shell 配置 ──────────────────────────────────────────────────

in_orig_path() {
  case ":$NE_ORIG_PATH:" in *":$1:"*) return 0 ;; esac
  return 1
}

# 生成 env.sh 的内容；同时设置 NE_ENV_NEEDED=1 表示当前 shell 环境缺少其中的设置
env_sh_content() {
  NE_ENV_NEEDED=0
  echo '# nvim-env 生成（install.sh 会覆盖，自己的设置写在 shell 配置里）'
  if [ "$NE_OS" = linux ] || [ -n "$(ls "$NE_BIN" 2>/dev/null || true)" ]; then
    echo 'case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac'
    if [ -d "$NE_BIN" ] && ! in_orig_path "$NE_BIN"; then NE_ENV_NEEDED=1; fi
  fi
  if [ "$NE_OS" = mac ] && [ -n "$NE_BREW" ] && ! in_orig_path "$(dirname "$NE_BREW")"; then
    echo "eval \"\$($NE_BREW shellenv)\""
    NE_ENV_NEEDED=1
  fi
  if [ "$NE_TIER" -ge 2 ] && lang_on cs; then
    case "$(dotnet_exe || true)" in
      "$NE_DOTNET"/*)
        echo 'export DOTNET_ROOT="$HOME/.dotnet"'
        echo 'case ":$PATH:" in *":$DOTNET_ROOT:"*) ;; *) export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$PATH" ;; esac'
        if [ -z "${NE_ORIG_DOTNET_ROOT:-}" ] || ! in_orig_path "$NE_DOTNET"; then NE_ENV_NEEDED=1; fi
        ;;
    esac
  fi
  if [ "$NE_TIER" -ge 2 ] && lang_on go && command -v go >/dev/null 2>&1; then
    # 用 go 实际的 bin 目录（GOBIN，否则 GOPATH 第一项/bin；默认 ~/go/bin）
    local gobin gobin_sh
    gobin=$(go env GOBIN 2>/dev/null || true)
    [ -n "$gobin" ] || gobin="$(go env GOPATH 2>/dev/null | cut -d: -f1)/bin"
    [ "$gobin" != /bin ] || gobin="$HOME/go/bin"
    case "$gobin" in "$HOME"/*) gobin_sh="\$HOME${gobin#"$HOME"}" ;; *) gobin_sh=$gobin ;; esac
    echo "case \":\$PATH:\" in *\":$gobin_sh:\"*) ;; *) export PATH=\"\$PATH:$gobin_sh\" ;; esac"
    if ! in_orig_path "$gobin"; then NE_ENV_NEEDED=1; fi
  fi
  echo 'export EDITOR="${EDITOR:-nvim}"'
}

deploy_env() {
  local content rc
  content=$(env_sh_content)
  env_sh_content >/dev/null # 只为设置 NE_ENV_NEEDED（命令替换在子 shell 里）
  if [ "$NE_DRY" = 1 ]; then
    say "  [dry-run] 写入 ${NE_ENV_SH}："
    echo "$content" | sed 's/^/      /'
  else
    mkdir -p "$NE_DIR"
    echo "$content" >"$NE_ENV_SH"
  fi
  rc=$(detect_rc)
  if [ -n "$rc" ] && block_has "$rc"; then
    ok "shell 配置：$rc 已加载 env.sh"
    return
  fi
  if [ "$NE_ENV_NEEDED" != 1 ]; then
    ok "shell 配置：不需要修改"
    return
  fi
  if [ -z "$rc" ]; then
    warn "当前 shell（${SHELL:-未知}）不是 bash / zsh，请自己在 shell 配置里加载 $NE_ENV_SH"
    return
  fi
  say "  当前环境缺少 env.sh 里的设置（PATH 等）"
  if ask "在 $rc 里加一行加载 ${NE_ENV_SH}？" y; then
    block_put "$rc" "[ -f \"$NE_ENV_SH\" ] && . \"$NE_ENV_SH\""
    ok "shell 配置：$rc"
    NE_NEED_NEW_SHELL=1
  else
    warn "没有修改 shell 配置，请自己加载 $NE_ENV_SH"
  fi
}

# ── tmux ──────────────────────────────────────────────────────────────────

tmux_content() {
  local conf=$1 copy
  if [ "$NE_OS" = mac ]; then
    copy='bind-key -T copy-mode-vi y send-keys -X copy-pipe-and-cancel "pbcopy"'
  else
    # 通过终端的 OSC 52 写系统剪贴板，SSH 里也能用
    copy='set -s set-clipboard on
bind-key -T copy-mode-vi y send-keys -X copy-selection-and-cancel'
  fi
  awk -v copy="$copy" -v conf="$conf" '
    $0 == "@COPY@" { print copy; next }
    { gsub("@CONF@", conf); print }
  ' "$NE_ROOT/extras/tmux.conf"
}

deploy_tmux() {
  local conf
  have tmux || [ "$NE_DRY" = 1 ] || {
    warn "没有 tmux，跳过 tmux 配置"
    return
  }
  conf=$(detect_tmux_conf)
  if block_has "$conf"; then
    block_put "$conf" "$(tmux_content "$conf")"
    ok "tmux 配置：${conf}（已更新）"
    return
  fi
  if ask "写入 tmux 配置到 ${conf}（前缀 C-l、prefix+h/j/i/l 分屏、复制模式 i/k 对调等）？" y; then
    block_put "$conf" "$(tmux_content "$conf")"
    ok "tmux 配置：$conf"
    if [ -n "${TMUX:-}" ]; then say "  在 tmux 里运行 tmux source-file $conf 生效"; fi
  fi
}

# ── lazygit（第 3 层）─────────────────────────────────────────────────────

lazygit_conf() {
  local d
  d=$(lazygit --print-config-dir 2>/dev/null || true)
  if [ -z "$d" ]; then
    if [ "$NE_OS" = mac ] && [ -z "${XDG_CONFIG_HOME:-}" ]; then
      d="$HOME/Library/Application Support/lazygit"
    else
      d="$NE_CONFIG_HOME/lazygit"
    fi
  fi
  echo "$d/config.yml"
}

deploy_lazygit() {
  local f
  f=$(lazygit_conf)
  if block_has "$f"; then
    block_put "$f" "$(cat "$NE_ROOT/extras/lazygit.yml")"
    ok "lazygit 配置：${f}（已更新）"
    return
  fi
  if [ -f "$f" ] && grep -q '^keybinding:' "$f"; then
    warn "lazygit 配置 $f 里已经有 keybinding 段，没有修改。需要 i/k 对调的话手动合并："
    sed 's/^/      /' "$NE_ROOT/extras/lazygit.yml" >&2
    return
  fi
  if ask "写入 lazygit 按键（i 上移，原来 i 的功能改到 k）到 ${f}？" y; then
    block_put "$f" "$(cat "$NE_ROOT/extras/lazygit.yml")"
    ok "lazygit 配置：$f"
  fi
}

# ── pi（第 3 层）─────────────────────────────────────────────────────────

pi_settings() { echo "${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/settings.json"; }

pi_has_package() { pi list 2>/dev/null | grep -qF "$NE_ROOT/pi"; }

# node 读写 settings.json：$1 = get | set | del
pi_editor() {
  node - "$(pi_settings)" "$1" <<'JS'
const fs = require('fs')
const [file, op] = process.argv.slice(2)
let data = {}
try { data = JSON.parse(fs.readFileSync(file, 'utf8')) } catch (e) { if (e.code !== 'ENOENT') throw e }
if (op === 'get') { process.stdout.write(data.externalEditor || ''); process.exit(0) }
if (op === 'set') data.externalEditor = 'nvim'
if (op === 'del') delete data.externalEditor
fs.mkdirSync(require('path').dirname(file), { recursive: true })
fs.writeFileSync(file, JSON.stringify(data, null, 2) + '\n')
JS
}

deploy_pi() {
  if [ "$NE_DRY" = 1 ] && ! have pi; then
    say "  [dry-run] pi install $NE_ROOT/pi；externalEditor 设为 nvim"
    return
  fi
  if pi_has_package; then
    ok "pi 扩展：已加载 $NE_ROOT/pi"
  elif ask "让 pi 每次启动都加载 nvim-env 扩展（pi install $NE_ROOT/pi）？" y; then
    run pi install "$NE_ROOT/pi" >/dev/null
    state_set pi.package "$NE_ROOT/pi"
    ok "pi 扩展：$NE_ROOT/pi"
  fi
  local cur
  cur=$(pi_editor get)
  if [ -n "$cur" ]; then
    ok "pi 外部编辑器：${cur}（保持不变）"
  elif ask "把 pi 的外部编辑器（Ctrl+G）设为 nvim？" y; then
    backup_once "$(pi_settings)"
    run pi_editor set
    state_set pi.editor 1
    ok "pi 外部编辑器：nvim"
  fi
}

# ── 撤销（降级 / 卸载）───────────────────────────────────────────────────

undeploy_pi() {
  if [ -n "$(state_get pi.package)" ] && have pi; then
    run pi remove "$(state_get pi.package)" >/dev/null || true
    ok "已从 pi 移除扩展"
  fi
  state_del pi.package
  if [ "$(state_get pi.editor)" = 1 ] && have node && [ "$(pi_editor get)" = nvim ]; then
    run pi_editor del
    ok "已恢复 pi 的外部编辑器设置"
  fi
  state_del pi.editor
}

undeploy_lazygit() {
  local f
  # 路径里可能有空格（macOS 的 Application Support），逐行处理
  state_keys block: | grep -i lazygit | while IFS= read -r f; do
    block_del "$f"
    ok "已删除 $f 里的 nvim-env 设置"
  done
}

# 删除状态文件里记录的全部标记块
undeploy_blocks() {
  state_keys block: | while IFS= read -r f; do
    block_del "$f"
    ok "已删除 $f 里的 nvim-env 设置"
  done
}
