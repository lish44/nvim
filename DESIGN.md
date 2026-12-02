# nvim-env 设计文档

基于 Neovim 0.12 从零构建的编辑环境，通过一个安装脚本部署到 macOS / Linux，分三层。

## 1. 分层

| 层 | 内容 | 外部依赖 |
|---|---|---|
| 1 基础编辑 | i/k 对调与全部自定义键位、Nord 主题、mini.tabline/statusline、which-key、snacks（picker/explorer/scroll/words/indent/notifier/input）、flash、treesitter 高亮与 `<CR>` 扩选、持久撤销、外部修改自动刷新、`tt`/`W` | nvim ≥ 0.12、git、rg、fd；curl + tar + tree-sitter CLI + C 编译器（可选，用于编译解析器；缺少时只用 nvim 自带的 c/lua/markdown/vim/vimdoc 解析器） |
| 2 开发和调试 | LSP（Go/Lua/C#/Bash/Proto/Markdown）、blink.cmp、conform 格式化、智能 `gd`、aerial、gitsigns、nvim-dap（delve / netcoredbg）、统一的运行/测试/调试键 | Go、.NET SDK、node、curl、unzip |
| 3 完整 | pi 集成（自研）、lazygit、Markdown 渲染/预览/片段/bullets、Unity 调试、pi 外部编辑器设为 nvim | pi、lazygit |

层级向上包含。只有一份配置，按层加载；**只安装当前层需要的依赖和插件**。

## 2. 目录结构

```
nvim-env/
├── install.sh            # 唯一入口
├── lib/                  # 安装脚本：common / detect / versions / pins.txt / tools / deploy
├── tools/pin.sh          # 改版本表后重新生成 lib/pins.txt（sha256）
├── tests/                # 各层自检
├── nvim/                 # 配置本体
│   ├── init.lua          # 入口：由本机引导文件调用
│   ├── pack-lock.json    # 总锁文件：所有层插件的版本
│   ├── lua/core/         # 第 1 层核心：options / keymaps / swap / autocmds / ...
│   └── lua/plugins/      # 插件模块，每个模块声明 tier、specs、setup
├── pi/                   # 自研 pi 扩展（阶段 3）
└── extras/               # tmux / lazygit / pi 配置片段
```

### 本机目录（不进仓库）

`~/.config/nvim`（开发期为 `~/.config/nvim-new`）是**本机目录，不是软链接**：

```
~/.config/nvim/
├── init.lua              # 引导文件：仓库路径、层级、图标开关，然后加载仓库 nvim/init.lua
└── nvim-pack-lock.json   # vim.pack 本机锁文件（只含当前层的插件）
```

原因：vim.pack 会把锁文件里的插件**全部安装**。如果锁文件放在仓库里，分层安装就失效了。所以：

- 启动时，加载器把总锁文件里**当前层**插件的版本补进本机锁文件（只补缺少的项）。
- 插件更新后（`PackChanged` 事件），把本机锁文件的版本合并回总锁文件，由 git 跟踪。
- `:EnvSync`：按总锁文件的版本同步本机插件（`git pull` 之后用）。

## 3. 按键约定

### i/k 对调（全局）

| 模式 | 键 | 效果 |
|---|---|---|
| n | `i` / `k` | 上 / 插入 |
| n | `I` / `K` | 上 4 行 / 行首插入 |
| n | `J` | 下 4 行 |
| n,x | `H` / `L` | `^` / `$` |
| n | `gk` | 回到上次插入处插入（原生 `gi`） |
| n | `<C-w>i` / `<C-w>I` | 上方窗口 / 移到最上 |
| x | `i` / `k` / `K` / `I` / `J` | 上 / inner 前缀 / 块插入 / 上 4 行 / 下 4 行 |
| o | 不对调 | 原生写法：`yiw`、`di(`、`ci"`；向上删除用原生 `dk` |

文本对象沿用旧配置的混合方式：操作符后是原生 `i`（inner）；可视模式里 `i` 向上、`k` 是 inner（`vkw`、`vk(`）。
可视模式下以映射实现的 inner 文本对象（如 treesitter 的 `in`）会被复制为 `k?`（`kn`），并删除原 `i?`。
合并行不映射，用 `:join`。插件列表（picker/explorer/dap-ui/undotree）里 `i` 上 `j` 下。

### 常用键

| 键 | 功能 |
|---|---|
| `q` / `Q` / `<leader>q` | 关闭 buffer（只剩一个时退出）/ 强制退出 / 录宏 |
| `<C-s>` | 保存（n/i/v） |
| `jj` | 退出插入；插入模式 `C-f/b/e/d` = 右/左/行尾/删除 |
| `cc` / `cd` | `ciw` / 改括号里的参数 |
| `rr` / `R` | 用寄存器 0 / 系统剪贴板替换当前单词 |
| `+` / `-` / `zf` | 数字加减 / `%` |
| `Tab` / `S-Tab` | 下一个 / 上一个 buffer（终端能区分时 `<C-i>` 保留跳转前进） |
| x `<C-j>` / `<C-i>` | 选中行下移 / 上移 |
| x `p` | 粘贴不覆盖寄存器 |
| x `Y` / `<leader>p` | 复制到 / 粘贴自系统剪贴板（剪贴板默认隔离） |
| `<leader>h/j/i/l` | 切换窗口 |
| `<CR>` / x `<BS>` | 扩大 / 缩小选区（treesitter，无解析器时退回 LSP）；同级节点 `]n` `[n` |
| `tt` / `W` | 切换反义词（支持驼峰）/ 跳到下一个字母数字 |
| `<C-f>` / `S` | flash 跳转 / 按语法结构选择 |
| `<C-e>` / `<C-u>` | 平滑滚动 |
| `<leader>ff/fw/fb/fo/fz/fh/ma` | 文件 / 全文搜索 / buffer / 最近文件 / 当前文件搜索 / 帮助 / 标记 |
| `<leader>fp` | 选项目（切换工作目录） |
| `<leader>e` / `<leader>fe` | 文件树开关 / 定位当前文件 |
| `<leader>x` / `<Esc>` | 关闭 buffer / 清除搜索高亮 |
| `<leader>u` | 撤销树（内置 `:Undotree`） |
| `<leader>g*` | git 组（2 层起）：`gt` 状态；`<leader>cm` 提交记录；`<C-g>` lazygit（3 层） |
| `<leader>rr/rs/rb` | 运行 / 停止 / 构建（2 层；输出在底部终端，窗口里 `q` 停止并关闭；Markdown 里是浏览器预览的开 / 关，3 层） |
| `<leader>tt/tf/tc/tl` | 光标处的测试 / 文件（C# 为当前类）的测试 / 覆盖率 / 重跑上次（2 层） |
| F5/F6/F7/F8/F9 | 调试：开始（无会话时直接调试当前项目，Go 按包编译）或继续 / 跳出 / 步入 / 单步 / 断点（2 层） |
| `<leader>dd/db/da/dr/dt/dc/dl` | 断点 / 条件断点 / 列出全部断点（列表里 `<C-x>` 删除）/ 调试当前项目 / 调试光标处的测试 / 停止 / 调试界面（2 层） |
| `gd` / `gh` / `gi` | 智能定义（已在定义处则列引用）/ 悬停文档 / 实现（2 层） |
| `<F1>` / `<F2>` | 代码操作 / 下一个诊断（2 层；内置 `grn` `gra` `grr` `[d` `]d` 保留） |
| `<leader>fd` / `<leader>fD` | 当前文件 / 全部诊断（2 层） |
| `<leader>cf` | 格式化（2 层；保存时自动格式化，`:FormatToggle[!]` 开关） |
| `<leader>o` / `<leader>fm` | 大纲 / 当前文件符号（2 层） |
| `<leader>aa/af/ad/as` | pi：发送对话框 / 文件 / 诊断 / 切换会话（3 层；可视模式带选中范围） |
| `,b` `,c` `,1`… | Markdown 插入模式片段（3 层，只在 markdown buffer；`,m` 跳到下一个 `<++>`） |

## 4. 其他约定

- 工作目录只在启动和 `<leader>fp` 时切换。
- 外部修改（pi）自动刷新：FocusGained / BufEnter / CursorHold 触发 `checktime`，有未保存修改时由 nvim 提示冲突。
- 补全：blink.cmp，打字自动弹出、不预选、Tab 选择并写入，只有选中后 `<CR>` 才确认；`<C-e>` 取消，`<C-Space>` 手动弹出。

### 第 2 层工具

- 语言服务：gopls、lua_ls、roslyn（roslyn.nvim）、bashls、buf_ls、marksman。格式化：goimports + gofumpt、stylua、csharpier、buf。调试：delve、netcoredbg。
- 已在 PATH 里的工具直接用；缺少的由 mason 在后台安装（有界面启动时自动，或 `:EnvTools`）。
- netcoredbg：macOS arm64 用 netcoredbg-macOS-arm64.nvim 自带的编译版，其他平台用 mason。
- `DOTNET_ROOT` 未设置时从 `dotnet` 的真实路径推出（.NET 装在 `~/.dotnet` 时 csharpier / roslyn 需要）。
- Go 调试一律按包编译；去掉了 nvim-dap-go 自带的 `program = "${file}"` 配置（只编译当前文件，同包符号会 undefined）。
- C# 测试调试由 roslyn 启动测试进程，再用 netcoredbg 附加。
- nvim-dap / nio / dap-ui 的 tag 多年未更新，跟踪默认分支，版本由锁文件固定。
- 自检：`tests/fixtures.sh` 生成示例 Go / C# 项目，`NVIM_ENV_TIER=2 NVIM_APPNAME=nvim-new nvim --headless -c 'luafile tests/tier2_spec.lua'`。
- 图标：默认开启（需要 Nerd Font），引导文件中 `icons = false` 切换成纯文字。
- 不做 AI 行内补全；pi 通过 tmux 分屏 + 自研 socket 扩展协作。

### 语言选择（第 2 层起）

- 可选：Go、Lua、Markdown、Proto、Bash、C#，默认全选。引导文件里 `langs = { 'go', 'lua' }`，`NVIM_ENV_LANGS=go,lua` 可临时覆盖（测试用）。没有 `langs` 时按全选处理。
- 一张表驱动：插件模块和 spec 可带 `lang` 字段（`core/pack.lua` 按它过滤），mason 工具表 `plugins/mason.lua` 的 `all_tools` 也按 `lang` 分。LSP、格式化、调试配置只启用选中的语言。
- 安装脚本按语言推导依赖（`lib/tools.sh` 的 `tools_for_tier`）：C# 才装 .NET 和 libicu，Go 才装 Go 工具链，node 只在选了 Bash 或第 3 层（pi）时装。Unity 跟随 C#，Markdown 的渲染 / 预览插件跟随 Markdown。
- treesitter 解析器始终全部安装（共 11M），没选的语言照样有语法高亮。
- 没选的语言平时不提示；在它的文件里按运行 / 测试 / 调试 / 格式化键时提示“没有安装 X 支持，运行 install.sh --langs 添加”。保存时不格式化。`:EnvInfo` 列出已选和未选的语言。
- 自检：`NVIM_ENV_TIER=3 NVIM_ENV_LANGS=go,lua NVIM_APPNAME=nvim-new nvim --headless -c 'luafile tests/langs_spec.lua'`。

### 第 3 层

**pi 集成**（`pi/` 扩展 + `plugins/pi.lua`）：

- pi 扩展只在 TUI 模式启动，在 `~/.cache/pi-nvim`（`PI_NVIM_DIR` 可改；目录 0700，检查属主、拒绝软链接）里开 `<pid>.sock`（0600）并写 `<pid>.json`（cwd、会话名、tmux 面板）。pi 退出时删除。
- 协议：一行一个 JSON 请求，一个回复。`ping`；`fill` 追加到 pi 输入框；`send` 空闲时直接发送，忙时作为 followUp 排队。没有定时器和轮询。
- nvim 侧选择会话：当前工作目录下手动选过的 > 工作目录相同 > 父目录 / 子目录，同一 tmux 窗口加分；并列或没有匹配时弹出选择。手动选择按工作目录分别记住，自动匹配每次重新计算。已退出进程的登记文件顺手清理。
- 文件路径相对 pi 的工作目录（`@main.go:5-7`），不在其下时用绝对路径。
- 对话框：`<CR>` 发送、`<C-e>` 只填入并切到 pi 的 tmux 面板（pi 在别的 tmux 会话时连会话一起切）、`<Esc>` / `q` 取消、`<S-CR>` 换行；对话框里不弹补全。
- `<leader>ad` 预填“修复这些诊断问题：”，附上行:列、级别、消息、来源和该行代码。
- pi 加载扩展：`pi install <仓库>/pi`（安装脚本负责，同时把 pi 的 `externalEditor` 设为 nvim）。

**其他**：

- lazygit：`<C-g>` 用 snacks.lazygit 浮动打开，沿用用户自己的 lazygit 配置。
- Markdown：render-markdown（无图标时用纯文字标记）、live-preview.nvim（纯 Lua，不需要 node）、bullets.vim（markdown / text / gitcommit）。片段沿用旧配置。
- Unity：nvim-dap-unity。有 `ProjectSettings/ProjectVersion.txt` 的项目里 F5 / `<leader>dr` 附加到 Unity 编辑器；vstuc 适配器在第一次打开 Unity 项目的 C# 文件时后台下载（`:NvimDapUnityInstall` 手动）。
- 自检：`NVIM_ENV_TIER=3 NVIM_APPNAME=nvim-new nvim --headless -c 'luafile tests/tier3_spec.lua'`。在独立 tmux 会话里启动真实 pi，加载 `tests/pi_capture.ts` 拦截消息，不调用模型。

## 5. 安装脚本

```
./install.sh [--tier N] [--langs LIST] [--check] [--dry-run] [--uninstall] [--proxy URL] [--icons|--no-icons] [-y]
curl -fsSL https://raw.githubusercontent.com/lish44/nvim/main/install.sh | bash -s -- --tier 2
```

- 不带 `--tier` 时沿用上次的层级（第一次会询问）。
- `--langs go,lua,markdown,proto,bash,cs`（或 `all` / `none`）选第 2 层起支持的语言。不带时沿用上次的选择；第一次装第 2 / 3 层时列出各语言和占用，输入要去掉的编号，回车全选。`-y` 第一次全选。`-y` 对所有询问回答默认值，`--dry-run` 只显示要做的事。
- 一行安装时把仓库 clone 到 `~/.local/share/nvim-env` 再运行其中的 install.sh；在已有 clone 里运行就用那个位置。`NVIM_ENV_REPO` / `NVIM_ENV_BRANCH` / `NVIM_ENV_DIR` 可改来源。
- 中途失败会停下并提示；处理后重新运行即可，已完成的部分会跳过。

### 流程

1. 识别系统：OS、架构、包管理器、sudo、glibc；不支持 musl（Alpine）和 Windows。Linux 上 `--tier 3` 直接拒绝。
2. 检查工具，列出计划（已有 / 安装 / 升级 / 跳过），确认后安装。
3. 层级降低或去掉了语言时，列出不再需要的东西（脚本装的工具如 `~/.dotnet`、插件、mason 工具）和占用空间，确认后删除。用户自己装的不动。
4. 部署配置（见下）。
5. 用 `nvim --headless` 运行 `core/provision.lua`：按锁文件同步插件、编译 treesitter 解析器、装 mason 工具（第 2 层起）。输出 `OK` / `WARN` / `FAIL` 行，由脚本转成中文提示。
6. `--check` 只做检查，不改任何东西。

### 工具从哪里来

| | macOS | Linux |
|---|---|---|
| git、C 编译器 | Xcode 命令行工具 | 系统包管理器（apt / dnf / yum / pacman / zypper，需要 sudo，先询问） |
| tmux、curl、unzip、libicu | Homebrew | 系统包管理器 |
| nvim、rg、fd、tree-sitter、go、node | Homebrew（跟随最新稳定版） | 按 `lib/versions.sh` 的固定版本下载到 `~/.local/opt/nvim-env/<工具>-<版本>`，校验 `lib/pins.txt` 的 sha256，软链接到 `~/.local/bin` |
| .NET SDK | `dotnet-install.sh` 装到 `~/.dotnet` | 同左 |
| lazygit、pi（第 3 层） | Homebrew / npm | — |

- 已有工具版本够用就直接用；只升级或删除脚本自己装的（记录在 `~/.config/nvim-env/state`）。
- 没有 sudo 时跳过系统包，并提示手动安装。
- 旧 glibc 的兼容处理：
  - tree-sitter 0.26 起的官方 Linux 版需要 glibc 2.39。更旧的系统（如 Ubuntu 22.04）改用 0.25.10；我们的解析器只需要 `tree-sitter build`，两个版本相同。
  - netcoredbg 3.2 需要 glibc 2.38，更旧的系统由 mason 固定装 3.1.3（`plugins/mason.lua`）。在 `:Mason` 里手动升级后，下次启动会自动换回来。
- 升级固定版本：改 `lib/versions.sh`，运行 `tools/pin.sh`，在 lima 里测试后提交。其他机器 `git pull && ./install.sh`。

### 部署的配置

全部先询问、先备份（`<文件>.nvim-env-bak-<时间>`，每个文件只备份一次），改动用 `# >>> nvim-env >>>` / `# <<< nvim-env <<<` 包裹。

- `~/.config/nvim/init.lua`：引导文件。已有的非 nvim-env 配置整个目录改名为 `.bak-<时间>`。
- `~/.config/nvim-env/env.sh`：PATH（`~/.local/bin`；选了 C# 时 `~/.dotnet` 和 `DOTNET_ROOT`，选了 Go 时 `~/go/bin`）、`EDITOR`。只有当前环境缺这些设置时，才在 `$SHELL` 对应的 `~/.zshrc` 或 `~/.bashrc` 里加一行 `source`。
- `~/.tmux.conf`：每层都写（`extras/tmux.conf`）。复制模式的 `y` 在 macOS 上用 pbcopy，在 Linux 上用 OSC 52。
- lazygit 按键（第 3 层，`extras/lazygit.yml`）：配置里已有 `keybinding:` 时不改，提示手动合并。
- pi（第 3 层）：`pi install <仓库>/pi`；把 `externalEditor` 设为 nvim（只在原来没设置时，卸载时恢复）。

### 代理

- `--proxy URL` 设置 `http_proxy` / `https_proxy` / `all_proxy`（含大写）。curl、git、npm、go、dotnet 和 nvim 里的 mason 都读这些变量。不加时用环境里已有的设置。
- 推荐 HTTP 代理。`socks5://` 会自动改成 `socks5h://`（由代理解析域名，避免 DNS 污染），但 dotnet（NuGet）不支持 socks5h，C# 工具装不上，脚本会提前警告。naiveproxy 可以再开一个 `--listen=http://127.0.0.1:10809`。
- sudo 会清掉环境变量，调用系统包管理器时把代理变量显式传过去。
- 一行安装时，下载 install.sh 的 curl 也要加代理：`curl -x http://127.0.0.1:10809 -fsSL <url> | bash -s -- --proxy http://127.0.0.1:10809 --tier 2`。
- 实测（lima 里用 iptables 禁止直连，只放行代理端口）：HTTP 代理全部成功；socks5 只有 C# 工具失败。
- 安装后在 nvim 里补装工具（`:EnvTools`、`:Mason`）用的是 shell 里的代理设置，脚本不会写入代理。

### 卸载

`--uninstall` 删除标记块、引导文件、pi 设置和状态文件；再逐项询问是否删除脚本安装的工具、插件和 mason 工具、clone 的仓库。系统包管理器装的软件、备份文件和撤销历史不删。

### 测试

- macOS：隔离 HOME（`HOME=/tmp/nvt/home ./install.sh --tier 3 --yes`），测试安装、重复运行、3→1 降级、1→3 升级、卸载，以及在安装出来的环境里跑第 1、2 层自检。
- 语言选择：隔离 HOME 里 `--langs go,lua` 安装、沿用、加上 / 去掉 Proto（删除 mason 里的 buf）、去掉 Go（删除 nvim-dap-go）、降到第 1 层后再升级时沿用语言。
- Linux：lima（Ubuntu 22.04 / 26.04，arm64）里一行安装第 2 层，然后跑第 1、2 层自检，包括 Go 和 C# 调试；22.04 上还在禁止直连的网络里只用 `--proxy` 装了一遍。
- 安装失败（比如 mason 工具没装上）时脚本以 1 退出。
