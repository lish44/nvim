-- treesitter：解析器管理（nvim-treesitter main 分支）+ 内置高亮。
-- 编译解析器需要 tree-sitter CLI（>= 0.26.1）和 C 编译器；缺少时跳过，只用 nvim 自带的解析器
-- （c、lua、markdown、markdown_inline、query、vim、vimdoc）。
local parsers = { 'go', 'lua', 'c_sharp', 'bash', 'markdown', 'markdown_inline', 'proto', 'vim', 'vimdoc' }

local function can_build()
  return vim.fn.executable('tree-sitter') == 1 and (vim.fn.executable('cc') == 1 or vim.fn.executable('gcc') == 1)
end

return {
  tier = 1,
  parsers = parsers,
  can_build = can_build,
  specs = { { src = 'https://github.com/nvim-treesitter/nvim-treesitter', version = 'main' } },
  on_change = function(ev)
    if ev.data.kind == 'update' then
      if not ev.data.active then
        vim.cmd.packadd('nvim-treesitter')
      end
      vim.cmd('TSUpdate')
    end
  end,
  setup = function()
    local ts = require('nvim-treesitter')

    -- 只安装缺少的解析器（异步，不阻塞启动）。安装脚本自己调用并等待（core/provision.lua）
    vim.schedule(function()
      if vim.g.nvim_env_provision then
        return
      end
      local installed = {}
      for _, p in ipairs(ts.get_installed()) do
        installed[p] = true
      end
      local missing = vim.tbl_filter(function(p)
        return not installed[p]
      end, parsers)
      if #missing > 0 and can_build() then
        ts.install(missing)
      end
    end)

    vim.api.nvim_create_autocmd('FileType', {
      group = vim.api.nvim_create_augroup('nvim_env_treesitter', { clear = true }),
      callback = function(ev)
        pcall(vim.treesitter.start, ev.buf)
      end,
    })
  end,
}
