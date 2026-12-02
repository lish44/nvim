-- 调试：nvim-dap + dap-ui。Go 用 delve（nvim-dap-go），C# 用 netcoredbg。
-- 键位全局统一：F5 开始/继续，F6 跳出，F7 步入，F8 单步，F9 断点；
-- <leader>dd 断点，db 条件断点，da 列出全部断点，dr 调试当前项目，dt 调试光标处测试，dc 停止，dl 调试界面。
local env = require('core.env')

local uname = vim.uv.os_uname()
local is_mac_arm = uname.sysname == 'Darwin' and uname.machine == 'arm64'
local arm_dbg = 'https://github.com/Cliffback/netcoredbg-macOS-arm64.nvim'

-- nvim-dap / nio / dap-ui 的 tag 已多年未更新（使用废弃 API），跟踪默认分支，由锁文件固定版本
local M = {
  tier = 2,
  specs = {
    'https://github.com/mfussenegger/nvim-dap',
    'https://github.com/nvim-neotest/nvim-nio',
    'https://github.com/rcarriga/nvim-dap-ui',
    { src = 'https://github.com/leoluz/nvim-dap-go', lang = 'go' },
    is_mac_arm and { src = arm_dbg, lang = 'cs' } or nil,
  },
}

--- netcoredbg 路径：macOS arm64 用插件自带的编译版本，其他平台用 PATH / mason 里的
function M.netcoredbg()
  if is_mac_arm then
    for _, p in ipairs(vim.api.nvim_list_runtime_paths()) do
      local bin = p .. '/netcoredbg/netcoredbg'
      if p:match('netcoredbg%-macOS%-arm64') and vim.uv.fs_stat(bin) then
        return bin
      end
    end
  end
  return vim.fn.exepath('netcoredbg')
end

--- 列出全部断点（snacks picker）：<CR> 跳转，<C-x> 删除断点
function M.pick_breakpoints()
  local bps = require('dap.breakpoints')
  Snacks.picker.pick({
    title = '断点',
    format = 'file',
    finder = function()
      local items = {}
      for buf, list in pairs(bps.get()) do
        local file = vim.api.nvim_buf_get_name(buf)
        for _, bp in ipairs(list) do
          local code = vim.trim(vim.api.nvim_buf_get_lines(buf, bp.line - 1, bp.line, false)[1] or '')
          local extra = bp.condition and ('[条件 ' .. bp.condition .. '] ')
            or bp.logMessage and ('[日志 ' .. bp.logMessage .. '] ')
            or ''
          items[#items + 1] = {
            file = file,
            buf = buf,
            pos = { bp.line, 0 },
            line = extra .. code,
            text = file .. ' ' .. extra .. code,
          }
        end
      end
      table.sort(items, function(a, b)
        return a.file == b.file and a.pos[1] < b.pos[1] or a.file < b.file
      end)
      return items
    end,
    actions = {
      remove_breakpoint = function(picker)
        local changed = {}
        for _, item in ipairs(picker:selected({ fallback = true })) do
          bps.remove(item.buf, item.pos[1])
          changed[item.buf] = true
        end
        -- 调试中时同步给调试器（删光的文件要传空列表，否则调试器里还留着）
        local update = {}
        for buf in pairs(changed) do
          update[buf] = bps.get(buf)[buf] or {}
        end
        for _, s in pairs(require('dap').sessions()) do
          s:set_breakpoints(update)
        end
        picker:find({ refresh = true })
      end,
    },
    win = {
      input = { keys = { ['<C-x>'] = { 'remove_breakpoint', mode = { 'n', 'i' }, desc = '删除断点' } } },
      list = { keys = { ['<C-x>'] = { 'remove_breakpoint', desc = '删除断点' } } },
    },
  })
end

local function setup_ui(dap)
  -- dap-ui 的日志模块仍调用已废弃的 vim.tbl_flatten，每次启动都会弹废弃提示。
  -- 用等价的 vim.iter 实现替换，行为不变。
  vim.tbl_flatten = function(t)
    return vim.iter(t):flatten(math.huge):totable()
  end
  local dapui = require('dapui')
  dapui.setup({
    icons = { expanded = '▾', collapsed = '▸', current_frame = '*' },
    layouts = {
      {
        elements = {
          { id = 'scopes', size = 0.5 },
          { id = 'breakpoints', size = 0.25 },
          { id = 'stacks', size = 0.25 },
        },
        position = 'left',
        size = 40,
      },
      { elements = { { id = 'repl', size = 0.7 }, { id = 'console', size = 0.3 } }, position = 'bottom', size = 12 },
    },
    controls = {
      icons = {
        pause = '⏸',
        play = '▶',
        step_into = '⏎',
        step_over = '⏭',
        step_out = '⏮',
        step_back = 'b',
        run_last = '▶▶',
        terminate = '⏹',
        disconnect = '⏏',
      },
    },
  })
  dap.listeners.after.event_initialized.nvim_env = dapui.open
  dap.listeners.before.event_terminated.nvim_env = dapui.close
  dap.listeners.before.event_exited.nvim_env = dapui.close
end

local function setup_signs()
  local signs = env.icons
      and {
        DapBreakpoint = { '●', 'DiagnosticError' },
        DapBreakpointCondition = { '◆', 'DiagnosticWarn' },
        DapLogPoint = { '◆', 'DiagnosticInfo' },
        DapBreakpointRejected = { '○', 'DiagnosticHint' },
        DapStopped = { '→', 'DiagnosticOk' },
      }
    or {
      DapBreakpoint = { 'B', 'DiagnosticError' },
      DapBreakpointCondition = { 'C', 'DiagnosticWarn' },
      DapLogPoint = { 'L', 'DiagnosticInfo' },
      DapBreakpointRejected = { 'R', 'DiagnosticHint' },
      DapStopped = { '>', 'DiagnosticOk' },
    }
  for name, s in pairs(signs) do
    vim.fn.sign_define(name, { text = s[1], texthl = s[2], linehl = name == 'DapStopped' and 'Visual' or '' })
  end
end

local function setup_go(dap)
  require('dap-go').setup({ delve = { detached = true } })
  -- dap-go 自带的 program = "${file}" 配置只编译当前文件，同包其他文件里的符号会报 undefined，去掉。
  -- 剩下按包调试的配置（Debug Package / Attach / Debug test (go.mod)）。
  dap.configurations.go = vim.tbl_filter(function(c)
    return c.program ~= '${file}'
  end, dap.configurations.go or {})
end

local function setup_cs(dap)
  dap.adapters.coreclr = function(cb)
    local bin = M.netcoredbg()
    if bin == '' then
      vim.notify('找不到 netcoredbg，先运行 :EnvTools', vim.log.levels.ERROR)
      return
    end
    cb({ type = 'executable', command = bin, args = { '--interpreter=vscode' } })
  end
  dap.adapters.netcoredbg = dap.adapters.coreclr
  dap.configurations.cs = {
    {
      type = 'coreclr',
      name = 'Launch (build + 当前项目)',
      request = 'launch',
      program = function()
        return require('plugins.runner').cs_build_for_debug() or dap.ABORT
      end,
      cwd = function()
        local proj = require('plugins.runner').cs_project()
        return proj and vim.fs.dirname(proj) or vim.fn.getcwd()
      end,
      console = 'integratedTerminal',
    },
    {
      type = 'coreclr',
      name = 'Attach to process',
      request = 'attach',
      processId = function()
        return require('dap.utils').pick_process()
      end,
    },
  }
end

function M.setup()
  local dap = require('dap')
  setup_ui(dap)
  setup_signs()
  if env.lang('go') then
    setup_go(dap)
  end
  if env.lang('cs') then
    setup_cs(dap)
  end

  local runner = require('plugins.runner')
  local function map(lhs, rhs, desc)
    vim.keymap.set('n', lhs, rhs, { silent = true, desc = desc })
  end
  -- F5：没有调试会话时直接调试当前项目（同 <leader>dr，不弹配置选择），有会话时继续
  map('<F5>', function()
    if dap.session() == nil and (vim.bo.filetype == 'go' or vim.bo.filetype == 'cs') then
      runner.debug_project()
    else
      dap.continue()
    end
  end, '调试：开始 / 继续')
  map('<F6>', dap.step_out, '调试：跳出')
  map('<F7>', dap.step_into, '调试：步入')
  map('<F8>', dap.step_over, '调试：单步')
  map('<F9>', dap.toggle_breakpoint, '调试：断点')
  map('<leader>dd', dap.toggle_breakpoint, '断点')
  map('<leader>db', function()
    vim.ui.input({ prompt = '断点条件：' }, function(cond)
      if cond and cond ~= '' then
        dap.set_breakpoint(cond)
      end
    end)
  end, '条件断点')
  map('<leader>da', M.pick_breakpoints, '列出全部断点')
  map('<leader>dr', runner.debug_project, '调试当前项目')
  map('<leader>dt', runner.debug_test, '调试光标处的测试')
  map('<leader>dc', function()
    dap.terminate({ all = true, hierarchy = true })
  end, '停止调试')
  map('<leader>dl', function()
    require('dapui').toggle()
  end, '调试界面')
end

return M
