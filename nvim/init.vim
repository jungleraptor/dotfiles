" Plugins and parsers are supplied by Home Manager (nix/modules/neovim.nix).

syntax on
set shiftwidth=4 softtabstop=4 expandtab
set relativenumber cursorline
set ignorecase smartcase incsearch
set noerrorbells visualbell
set mouse=a
set background=dark
set laststatus=2 noshowmode
let g:lightline = { 'colorscheme': 'one' }

inoremap {<CR> {<CR>}<C-o>O
nnoremap <silent> <C-j> <C-e>
nnoremap <silent> <C-k> <C-y>

let g:mapleader = "\<Space>"

nnoremap <silent> <leader>f :Files<CR>
nnoremap <silent> <leader>e :NvimTreeToggle<CR>
nnoremap <silent> <leader>s :ClangdSwitchSourceHeader<CR>
nnoremap <silent> <leader>p :echo expand('%:p')<CR>

set grepprg=rg\ --vimgrep\ --smart-case\ --hidden
set grepformat=%f:%l:%c:%m

lua << EOF
require("nvim-tree").setup({
  view = {
    width = 40,
  },
})
EOF

lua << EOF
local cmp = require'cmp'
require('luasnip.loaders.from_vscode').lazy_load()

cmp.setup({
  preselect = 'item',
  completion = {
    completeopt = 'menu,menuone,noinsert'
  },
  snippet = {
    expand = function(args)
      require('luasnip').lsp_expand(args.body)
    end,
  },
  mapping = cmp.mapping.preset.insert({
    ['<Tab>'] = cmp.mapping(function(fallback)
      local luasnip = require('luasnip')
      local col = vim.fn.col('.') - 1

      if cmp.visible() then
        cmp.select_next_item({behavior = 'select'})
      elseif luasnip.expand_or_locally_jumpable() then
        luasnip.expand_or_jump()
      elseif col == 0 or vim.fn.getline('.'):sub(col, col):match('%s') then
        fallback()
      else
        cmp.complete()
      end
    end, { 'i', 's' }),
    ['<S-Tab>'] = cmp.mapping(function(fallback)
      local luasnip = require('luasnip')

      if cmp.visible() then
        cmp.select_prev_item({behavior = 'select'})
      elseif luasnip.locally_jumpable(-1) then
        luasnip.jump(-1)
      else
        fallback()
      end
    end, { 'i', 's' }),
    ['<C-f>'] = cmp.mapping(function(fallback)
      local luasnip = require('luasnip')
      if luasnip.locally_jumpable(1) then
        luasnip.jump(1)
      else
        fallback()
      end
    end, { 'i', 's' }),
    ['<C-b>'] = cmp.mapping(function(fallback)
      local luasnip = require('luasnip')
      if luasnip.locally_jumpable(-1) then
        luasnip.jump(-1)
      else
        fallback()
      end
    end, { 'i', 's' }),
    ['<C-Space>'] = cmp.mapping.complete(),
    ['<C-e>'] = cmp.mapping.abort(),
    ['<CR>'] = cmp.mapping.confirm({ select = true }),
  }),
  sources = cmp.config.sources({
    { name = 'nvim_lsp' },
    { name = 'luasnip' },
  }, {
    { name = 'buffer' },
  })
})

cmp.setup.cmdline({ '/', '?' }, {
  mapping = cmp.mapping.preset.cmdline(),
  sources = {
    { name = 'buffer' }
  }
})

local capabilities = require('cmp_nvim_lsp').default_capabilities()
local nvim_lsp = require('lspconfig')

local on_attach = function(client, bufnr)
  local function buf_set_keymap(...) vim.api.nvim_buf_set_keymap(bufnr, ...) end
  local function buf_set_option(...) vim.api.nvim_buf_set_option(bufnr, ...) end

  -- Enable completion triggered by <c-x><c-o>
  buf_set_option('omnifunc', 'v:lua.vim.lsp.omnifunc')

  local opts = { noremap=true, silent=true }
  buf_set_keymap('n', 'gD', '<cmd>lua vim.lsp.buf.declaration()<CR>', opts)
  buf_set_keymap('n', 'gd', '<cmd>lua vim.lsp.buf.definition()<CR>', opts)
  buf_set_keymap('n', 'K', '<cmd>lua vim.lsp.buf.hover()<CR>', opts)
  buf_set_keymap('n', 'gi', '<cmd>lua vim.lsp.buf.implementation()<CR>', opts)
  -- In LSP buffers, signature help takes precedence over scrolling up.
  buf_set_keymap('n', '<C-k>', '<cmd>lua vim.lsp.buf.signature_help()<CR>', opts)
  buf_set_keymap('n', '<space>D', '<cmd>lua vim.lsp.buf.type_definition()<CR>', opts)
  buf_set_keymap('n', '<C-R>', '<cmd>lua vim.lsp.buf.rename()<CR>', opts)
  buf_set_keymap('n', '<space>ca', '<cmd>lua vim.lsp.buf.code_action()<CR>', opts)
  buf_set_keymap('n', 'gr', '<cmd>lua vim.lsp.buf.references()<CR>', opts)

  if client:supports_method('textDocument/inlayHint') then
    vim.lsp.inlay_hint.enable(true, { bufnr = bufnr })
  end
end

vim.keymap.set({'n', 'v'}, '<leader>w', function()
  vim.lsp.buf.format({ async = true })
end, { desc = 'Format buffer with LSP' })

-- Resolve each language server on the system or project PATH.
local servers = {
  pyright = { cmd = { 'pyright-langserver', '--stdio' } },
  rust_analyzer = {
    cmd = { 'rust-analyzer' },
    on_new_config = function(server_config, root_dir)
      local project = root_dir .. '/rust-project.json'
      if vim.uv.fs_stat(project) then
        server_config.settings = server_config.settings or {}
        server_config.settings['rust-analyzer'] = server_config.settings['rust-analyzer'] or {}
        server_config.settings['rust-analyzer'].linkedProjects = { project }
      end
    end,
  },
  clangd = {
    cmd = {
      'clangd',
      '--offset-encoding=utf-16',
      '--clang-tidy=false',
      '--header-insertion=never',
      '--query-driver=**',
    },
  },
  lua_ls = { cmd = { 'lua-language-server' } },
}

-- Home Manager installs the worktree-aware Python defaults on every machine.
servers = vim.tbl_deep_extend('force', servers, require('dotfiles.python'))

-- Optional machine/project overrides, evaluated at runtime, outside the store.
-- Return a table keyed by server name, e.g. { clangd = { cmd = { ... } } }.
local local_config = vim.fn.stdpath('config') .. '/lsp-local.lua'
if vim.fn.filereadable(local_config) == 1 then
  servers = vim.tbl_deep_extend('force', servers, dofile(local_config))
end

for name, server in pairs(servers) do
  -- Missing optional servers should not produce startup errors when opening files.
  -- Check after local overrides so absolute paths work as well as PATH commands.
  local available = type(server.cmd) ~= 'table' or vim.fn.executable(server.cmd[1]) == 1
  nvim_lsp[name].setup(vim.tbl_deep_extend('force', {
    autostart = available,
    capabilities = capabilities,
    on_attach = on_attach,
    flags = { debounce_text_changes = 150 },
  }, server))
end

require('diagflow').setup({
  enable = true,
  max_width = 60,
  max_height = 10,
  severity_colors = {
    error = "DiagnosticFloatingError",
    warning = "DiagnosticFloatingWarn",
    info = "DiagnosticFloatingInfo",
    hint = "DiagnosticFloatingHint",
  },
  format = function(diagnostic)
    return diagnostic.message
  end,
  gap_size = 1,
  scope = 'cursor',
  padding_top = 0,
  padding_right = 0,
  text_align = 'right',
  placement = 'top',
  inline_padding_left = 0,
  update_event = { 'DiagnosticChanged', 'BufReadPost' },
  toggle_event = {},
  show_sign = false,
  render_event = { 'DiagnosticChanged', 'CursorMoved' },
  border_chars = {
    top_left = "┌",
    top_right = "┐",
    bottom_left = "└",
    bottom_right = "┘",
    horizontal = "─",
    vertical = "│"
  },
  show_borders = false,
})

vim.api.nvim_create_autocmd("DiagnosticChanged", {
  callback = function()
    vim.diagnostic.setloclist({ open = false })
  end,
})

-- CUDA include files use the same highlighting as .cu and .cuh files.
vim.filetype.add({
  extension = {
    ci = 'cuda',
  },
})

require'nvim-treesitter.configs'.setup {
  highlight = {
    enable = true,
  },

  -- Nix supplies matching prebuilt parsers; never install into the store.
  ensure_installed = {},
  auto_install = false,
  sync_install = false,

  textobjects = {
    select = {
      enable = true,
      lookahead = true,

      keymaps = {
        ['aa'] = '@parameter.outer',
        ['ia'] = '@parameter.inner',
        ['af'] = '@function.outer',
        ['if'] = '@function.inner',
      },
    },
    move = {
      enable = true,
      set_jumps = true,

      goto_next_start = {
        [']a'] = '@parameter.inner',
      },
      goto_next_end = {
        [']A'] = '@parameter.inner',
      },
      goto_previous_start = {
        ['[a'] = '@parameter.inner',
      },
      goto_previous_end = {
        ['[A'] = '@parameter.inner',
      },
    },
  },
}

EOF

set termguicolors

let g:doom_one_cursor_coloring = v:true
colorscheme doom-one
