-- conform：保存时格式化。没有对应格式化工具的文件类型退回 LSP 格式化。
-- 只配置选中语言的格式化工具；没选的语言保存时什么也不做，按 <leader>cf 时提示。
local env = require('core.env')

local by_lang = {
  go = { go = { 'goimports', 'gofumpt' } },
  lua = { lua = { 'stylua' } },
  cs = { cs = { 'csharpier' } },
  proto = { proto = { 'buf' } },
}

local function formatters()
  local out = {}
  for l, fts in pairs(by_lang) do
    if env.lang(l) then
      out = vim.tbl_extend('force', out, fts)
    end
  end
  return out
end

return {
  tier = 2,
  specs = { { src = 'https://github.com/stevearc/conform.nvim', version = vim.version.range('*') } },
  setup = function()
    require('conform').setup({
      formatters_by_ft = formatters(),
      default_format_opts = { lsp_format = 'fallback' },
      format_on_save = function(buf)
        if vim.g.disable_autoformat or vim.b[buf].disable_autoformat then
          return
        end
        local l = env.lang_of(vim.bo[buf].filetype)
        if l and not env.lang(l) then
          return
        end
        return { timeout_ms = 2000 } -- csharpier 冷启动较慢
      end,
    })
    vim.o.formatexpr = "v:lua.require'conform'.formatexpr()"

    vim.keymap.set({ 'n', 'x' }, '<leader>cf', function()
      if not env.need_lang() then
        return
      end
      require('conform').format({ async = true })
    end, { desc = '格式化' })
    vim.api.nvim_create_user_command('FormatToggle', function(a)
      local scope = a.bang and vim.b or vim.g
      scope.disable_autoformat = not scope.disable_autoformat
      vim.notify(
        ('保存时格式化（%s）：%s'):format(
          a.bang and '当前 buffer' or '全局',
          scope.disable_autoformat and '关' or '开'
        )
      )
    end, { bang = true, desc = '开关保存时格式化（! 只影响当前 buffer）' })
  end,
}
