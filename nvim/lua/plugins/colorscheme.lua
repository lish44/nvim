-- Nord 主题：透明背景，浮动窗口保持实色（nord.nvim 透明模式下浮窗本来就是实色）
return {
  tier = 1,
  specs = { 'https://github.com/gbprod/nord.nvim' },
  setup = function()
    require('nord').setup({
      transparent = true,
      on_highlights = function(hl, c)
        -- 光标下单词的其他出现位置（snacks.words）
        local ref = { bg = c.polar_night.brightest }
        hl.LspReferenceText = ref
        hl.LspReferenceRead = ref
        hl.LspReferenceWrite = ref
      end,
    })
    vim.cmd.colorscheme('nord')
  end,
}
