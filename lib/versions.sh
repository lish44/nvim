# 工具版本表。Linux 上脚本自己安装时用固定版本；机器上已有的工具只要不低于最低版本就直接用。
# macOS 上由 Homebrew 安装当前稳定版，只检查最低版本。
#
# 升级：改这里的版本号 -> 运行 tools/pin.sh 重新计算 lib/pins.txt 里的 sha256 -> 在 lima 里测试 -> 提交。

# 名字        固定版本   最低版本
NE_VER_nvim=0.12.6;      NE_MIN_nvim=0.12.0
NE_VER_rg=16.0.0;        NE_MIN_rg=13.0.0
NE_VER_fd=10.5.2;        NE_MIN_fd=8.4.0
NE_VER_treesitter=0.27.2; NE_MIN_treesitter=0.26.1
NE_VER_go=1.27.4;        NE_MIN_go=1.26.0
NE_VER_node=26.13.1;     NE_MIN_node=20.0.0
NE_VER_dotnet=10.0.404;  NE_MIN_dotnet=10.0.100 # 需要 10.x 的 SDK（roslyn / netcoredbg 按 .NET 10 测试）
NE_MIN_git=2.27.0
# tree-sitter 0.26 起的官方 Linux 版需要 glibc 2.39（Ubuntu 24.04 / Debian 13 起）。
# glibc 更旧时改用能运行的最后一版 0.25.10：nvim-treesitter 文档要求 0.26.1，
# 但我们用的解析器都只调用 `tree-sitter build`（编译 src/*.c），两个版本行为相同。
NE_GLIBC_treesitter=2.39
NE_VER_treesitter_compat=0.25.10; NE_MIN_treesitter_compat=0.25.0
NE_MIN_tmux=3.0
NE_MIN_lazygit=0.44.0
NE_MIN_pi=1.6.0

# 下载地址。$1 = 版本，$2 = 架构（x86_64 / arm64）
pin_url() {
  local tool=$1 v=$2 a=$3
  case "$tool" in
    nvim) echo "https://github.com/neovim/neovim/releases/download/v$v/nvim-linux-$a.tar.gz" ;;
    rg)
      case "$a" in x86_64) a=x86_64 ;; arm64) a=aarch64 ;; esac
      echo "https://github.com/BurntSushi/ripgrep/releases/download/$v/ripgrep-$v-$a-unknown-linux-musl.tar.gz"
      ;;
    fd)
      case "$a" in x86_64) a=x86_64 ;; arm64) a=aarch64 ;; esac
      echo "https://github.com/sharkdp/fd/releases/download/v$v/fd-v$v-$a-unknown-linux-musl.tar.gz"
      ;;
    treesitter)
      case "$a" in x86_64) a=x64 ;; esac
      echo "https://github.com/tree-sitter/tree-sitter/releases/download/v$v/tree-sitter-linux-$a.gz"
      ;;
    go)
      case "$a" in x86_64) a=amd64 ;; esac
      echo "https://dl.google.com/go/go$v.linux-$a.tar.gz"
      ;;
    node)
      case "$a" in x86_64) a=x64 ;; esac
      echo "https://nodejs.org/dist/v$v/node-v$v-linux-$a.tar.gz"
      ;;
  esac
}

# 需要 pin 的工具（Linux 上下载安装的）
NE_PINNED_TOOLS="nvim rg fd treesitter go node"
# tools/pin.sh 额外计算的版本（工具:版本）
NE_PIN_EXTRA="treesitter:$NE_VER_treesitter_compat"
