-- LSP：Go（gopls）、Lua（lua_ls）、C#（roslyn.nvim）、Bash（bashls）、Proto（buf_ls）、Markdown（marksman）。
-- 服务器的默认配置来自 nvim-lspconfig 的 lsp/*.lua，这里只覆盖需要改的部分。
-- 只启用选中语言的服务器（vim.g.nvim_env.langs）。
-- 内置默认键保留：grn 重命名、gra 代码操作、grr 引用、gri 实现、grt 类型定义、gO 文档符号、[d ]d 诊断。
local env = require('core.env')

local M = {
  tier = 2,
  specs = {
    { src = 'https://github.com/neovim/nvim-lspconfig', version = vim.version.range('*') },
    { src = 'https://github.com/seblyng/roslyn.nvim', lang = 'cs' },
  },
}

-- ── 智能 gd ────────────────────────────────────────────────────────────────
-- 光标已经在定义处时列出引用，否则跳到定义。

local function in_range(range, row, col)
  local s, e = range.start, range['end']
  if row < s.line or row > e.line then
    return false
  end
  if row == s.line and col < s.character then
    return false
  end
  if row == e.line and col > e.character then
    return false
  end
  return true
end

function M.smart_gd()
  local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)
  local row, col = cursor[1] - 1, cursor[2]
  local uri = vim.uri_from_bufnr(buf)
  vim.lsp.buf_request_all(buf, 'textDocument/definition', function(client)
    return vim.lsp.util.make_position_params(win, client.offset_encoding)
  end, function(results)
    local at_definition = false
    for _, res in pairs(results) do
      local locs = res.result or {}
      if locs.uri or locs.targetUri then
        locs = { locs }
      end
      for _, loc in ipairs(locs) do
        local range = loc.targetSelectionRange or loc.range or loc.targetRange
        if (loc.uri or loc.targetUri) == uri and range and in_range(range, row, col) then
          at_definition = true
        end
      end
    end
    if at_definition then
      Snacks.picker.lsp_references({ include_declaration = false })
    else
      Snacks.picker.lsp_definitions()
    end
  end)
end

-- ── 诊断显示 ───────────────────────────────────────────────────────────────

local function setup_diagnostics()
  local S = vim.diagnostic.severity
  vim.diagnostic.config({
    severity_sort = true,
    virtual_text = { spacing = 2, source = 'if_many' },
    float = { border = 'rounded', source = 'if_many' },
    signs = {
      text = env.icons and { [S.ERROR] = '󰅚', [S.WARN] = '󰀪', [S.INFO] = '󰋽', [S.HINT] = '󰌶' }
        or { [S.ERROR] = 'E', [S.WARN] = 'W', [S.INFO] = 'I', [S.HINT] = 'H' },
    },
  })
end

-- ── 服务器配置 ─────────────────────────────────────────────────────────────

local function setup_servers()
  vim.lsp.config('gopls', {
    settings = {
      gopls = {
        gofumpt = true,
        staticcheck = true,
        usePlaceholders = false,
        analyses = { unusedparams = true, unusedwrite = true },
      },
    },
  })

  -- lua_ls：没有 .luarc.json 的目录按 Neovim 配置处理（LuaJIT + vim 运行时类型）
  vim.lsp.config('lua_ls', {
    on_init = function(client)
      local root = client.workspace_folders and client.workspace_folders[1] and client.workspace_folders[1].name
      if root and (vim.uv.fs_stat(root .. '/.luarc.json') or vim.uv.fs_stat(root .. '/.luarc.jsonc')) then
        return
      end
      client.config.settings.Lua = vim.tbl_deep_extend('force', client.config.settings.Lua or {}, {
        runtime = { version = 'LuaJIT', path = { 'lua/?.lua', 'lua/?/init.lua' } },
        workspace = {
          checkThirdParty = false,
          library = {
            vim.env.VIMRUNTIME,
            '${3rd}/luv/library',
            vim.fn.stdpath('data') .. '/site/pack/core/opt', -- 插件类型（Snacks 等）
          },
        },
      })
    end,
    settings = { Lua = { completion = { callSnippet = 'Replace' }, hint = { enable = true } } },
  })

  -- C#：roslyn.nvim 会自动 enable，这里只调设置
  if env.lang('cs') then
    require('roslyn').setup({ broad_search = true })
    vim.lsp.config('roslyn', {
      settings = {
        ['csharp|completion'] = { dotnet_show_completion_items_from_unimported_namespaces = true },
        ['csharp|background_analysis'] = {
          dotnet_analyzer_diagnostics_scope = 'openFiles',
          dotnet_compiler_diagnostics_scope = 'openFiles',
        },
      },
    })
  end

  local servers = { go = 'gopls', lua = 'lua_ls', bash = 'bashls', proto = 'buf_ls', markdown = 'marksman' }
  for _, l in ipairs(env.all_langs) do
    if servers[l] and env.lang(l) then
      vim.lsp.enable(servers[l])
    end
  end
end

-- ── 键位 ──────────────────────────────────────────────────────────────────

local function on_attach(ev)
  local buf = ev.buf
  local function map(lhs, rhs, desc)
    vim.keymap.set('n', lhs, rhs, { buffer = buf, silent = true, desc = desc })
  end
  map('gd', M.smart_gd, '定义（已在定义处则列出引用）')
  map('gi', function()
    Snacks.picker.lsp_implementations()
  end, '实现')
  map('gh', function()
    vim.lsp.buf.hover({ border = 'rounded' })
  end, '悬停文档')
  map('<F1>', vim.lsp.buf.code_action, '代码操作')
  map('<F2>', function()
    vim.diagnostic.jump({ count = 1, float = true })
  end, '下一个诊断')
  map('<leader>fd', function()
    Snacks.picker.diagnostics_buffer()
  end, '当前文件诊断')
  map('<leader>fD', function()
    Snacks.picker.diagnostics()
  end, '全部诊断')
end

function M.setup()
  setup_diagnostics()
  setup_servers()
  vim.api.nvim_create_autocmd('LspAttach', {
    group = vim.api.nvim_create_augroup('nvim_env_lsp', { clear = true }),
    callback = on_attach,
  })
end

return M
