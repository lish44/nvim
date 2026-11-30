# 识别系统、架构、包管理器和各个目录。

detect_platform() {
  case "$(uname -s)" in
    Darwin) NE_OS=mac ;;
    Linux) NE_OS=linux ;;
    *) die "只支持 macOS 和 Linux，当前系统：$(uname -s)" ;;
  esac
  case "$(uname -m)" in
    x86_64 | amd64) NE_ARCH=x86_64 ;;
    arm64 | aarch64) NE_ARCH=arm64 ;;
    *) die "不支持的架构：$(uname -m)" ;;
  esac

  NE_PKG=
  NE_SUDO=
  NE_CAN_SUDO=0
  if [ "$NE_OS" = mac ]; then
    if [ -x /opt/homebrew/bin/brew ]; then
      NE_BREW=/opt/homebrew/bin/brew
    elif [ -x /usr/local/bin/brew ]; then
      NE_BREW=/usr/local/bin/brew
    else
      NE_BREW=$(command -v brew 2>/dev/null || true)
    fi
    if [ -n "$NE_BREW" ]; then NE_PKG=brew; fi
  else
    for p in apt-get dnf yum pacman zypper; do
      if have "$p"; then
        NE_PKG=$p
        break
      fi
    done
    if [ "$(id -u)" = 0 ]; then
      NE_CAN_SUDO=1
    elif have sudo; then
      NE_SUDO=sudo
      NE_CAN_SUDO=1
    fi
    # 发布的 nvim 依赖 glibc；musl 系统（Alpine）不支持
    if ldd --version 2>&1 | grep -qi musl; then
      die "不支持 musl 系统（如 Alpine）：官方发布的 nvim 依赖 glibc"
    fi
    NE_GLIBC=$(ldd --version 2>&1 | head -n 1 | ver_of)
  fi
}

detect_paths() {
  NE_CONFIG_HOME=${XDG_CONFIG_HOME:-$HOME/.config}
  NE_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
  NE_STATE_HOME=${XDG_STATE_HOME:-$HOME/.local/state}
  NE_CACHE_HOME=${XDG_CACHE_HOME:-$HOME/.cache}
  NE_APPNAME=${NVIM_APPNAME:-nvim}
  NE_NVIM_CONFIG=$NE_CONFIG_HOME/$NE_APPNAME # 本机引导文件所在目录
  NE_NVIM_DATA=$NE_DATA_HOME/$NE_APPNAME     # 插件和 mason
  NE_DIR=$NE_CONFIG_HOME/nvim-env            # 状态文件和 env.sh
  NE_STATE=$NE_DIR/state
  NE_ENV_SH=$NE_DIR/env.sh
  NE_BIN=$HOME/.local/bin                # Linux 上的可执行文件链接
  NE_OPT=$HOME/.local/opt/nvim-env       # Linux 上脚本安装的工具
  NE_DOTNET=$HOME/.dotnet
  NE_TS=$(date +%Y%m%d-%H%M%S)
}

# 当前登录 shell 的配置文件（只支持 bash / zsh）
detect_rc() {
  case "$(basename "${SHELL:-}")" in
    zsh) echo "${ZDOTDIR:-$HOME}/.zshrc" ;;
    bash)
      if [ "$NE_OS" = mac ]; then echo "$HOME/.bash_profile"; else echo "$HOME/.bashrc"; fi
      ;;
    *) echo "" ;;
  esac
}

# tmux 配置文件：已有 ~/.config/tmux/tmux.conf 而没有 ~/.tmux.conf 时用前者
detect_tmux_conf() {
  if [ ! -f "$HOME/.tmux.conf" ] && [ -f "$NE_CONFIG_HOME/tmux/tmux.conf" ]; then
    echo "$NE_CONFIG_HOME/tmux/tmux.conf"
  else
    echo "$HOME/.tmux.conf"
  fi
}
