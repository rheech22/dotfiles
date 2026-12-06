return {
  config = function()
    local treesitter = require 'nvim-treesitter'
    treesitter.setup {}
    treesitter.install {
      'lua',
      'vim',
      'vimdoc',
      'css',
      'html',
      'yaml',
      'bash',
      'javascript',
      'jsx',
      'typescript',
      'tsx',
      'dart',
      'python',
      'markdown',
      'markdown_inline',
      'regex',
    }
    vim.treesitter.language.register('markdown', 'vimwiki')
    vim.api.nvim_create_autocmd('FileType', {
      group = vim.api.nvim_create_augroup('UserTreesitterHighlight', { clear = true }),
      callback = function(args)
        if vim.bo[args.buf].buftype ~= '' then
          return
        end
        local name = vim.api.nvim_buf_get_name(args.buf)
        if name ~= '' then
          local stat = vim.uv.fs_stat(name)
          if stat and stat.size > 1024 * 1024 then
            return
          end
        end
        pcall(vim.treesitter.start, args.buf)
      end,
    })
  end,
}
