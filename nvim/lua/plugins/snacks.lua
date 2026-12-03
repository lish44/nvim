-- snacks.nvim：查找、文件树、平滑滚动、单词高亮、缩进线、通知、输入框
local env = require('core.env')

-- 列表里 i 上、j 下；k 进入输入框（对应原生 i）
local list_keys = {
  ['i'] = 'list_up',
  ['k'] = 'focus_input',
  ['I'] = 'list_up4',
  ['J'] = 'list_down4',
}

return {
  tier = 1,
  specs = { { src = 'https://github.com/folke/snacks.nvim', version = vim.version.range('*') } },
  setup = function()
    require('snacks').setup({
      bigfile = { enabled = true },
      explorer = { enabled = true, replace_netrw = true },
      indent = { enabled = true, animate = { enabled = false } },
      input = { enabled = true },
      -- 只显示 INFO 及以上（snacks 默认连 DEBUG 也弹，比如 nvim-dap-unity 每次启动的“vstuc 未安装”）
      notifier = { enabled = true, level = vim.log.levels.INFO },
      scroll = { enabled = true },
      words = { enabled = true },
      picker = {
        enabled = true,
        ui_select = true,
        icons = { files = { enabled = env.icons } },
        actions = {
          list_up4 = function(p)
            p.list:move(-4)
          end,
          list_down4 = function(p)
            p.list:move(4)
          end,
        },
        win = {
          input = {
            keys = {
              ['i'] = 'list_up', -- 输入框普通模式：i 上
              ['k'] = false, -- 交给全局 k（进入插入）
              ['I'] = 'list_up4',
              ['J'] = 'list_down4',
            },
          },
          list = { keys = list_keys },
          preview = { keys = { ['i'] = false, ['k'] = 'focus_input' } },
        },
        sources = {
          explorer = {
            win = {
              list = {
                keys = {
                  ['i'] = 'list_up',
                  ['k'] = 'focus_input',
                  ['I'] = 'list_up4', -- 原 I（显示被忽略文件）改用 <M-i>
                  ['J'] = 'list_down4',
                  ['<M-i>'] = 'toggle_ignored',
                },
              },
            },
          },
          projects = {
            patterns = { 'go.work', 'go.mod', '.git' },
          },
        },
      },
    })

    local map = vim.keymap.set
    local P = Snacks.picker
    map('n', '<leader>ff', function()
      P.files()
    end, { desc = '查找文件' })
    map('n', '<leader>fw', function()
      P.grep()
    end, { desc = '全文搜索' })
    map('n', '<leader>fb', function()
      P.buffers()
    end, { desc = '查找 buffer' })
    map('n', '<leader>fo', function()
      P.recent()
    end, { desc = '最近文件' })
    map('n', '<leader>fz', function()
      P.lines()
    end, { desc = '当前文件搜索' })
    map('n', '<leader>fh', function()
      P.help()
    end, { desc = '帮助' })
    map('n', '<leader>fp', function()
      P.projects()
    end, { desc = '选项目（切换工作目录）' })
    map('n', '<leader>fr', function()
      P.resume()
    end, { desc = '恢复上次查找' })
    map('n', '<leader>ma', function()
      P.marks()
    end, { desc = '标记' })
    map('n', '<leader>e', function()
      Snacks.explorer()
    end, { desc = '文件树' })
    map('n', '<leader>fe', function()
      Snacks.explorer.reveal()
    end, { desc = '文件树定位当前文件' })
    map('n', '<leader>fn', function()
      Snacks.notifier.show_history()
    end, { desc = '通知历史' })

    -- 平滑滚动：<C-e> 下半页，<C-u> 上半页
    map({ 'n', 'x' }, '<C-e>', '<C-d>', { desc = '下半页' })
  end,
}
