-- Runs with the real generated configuration and an empty, temporary HOME.
-- No activation, external services, credentials, or network are needed.
local ok, err = pcall(function()
  -- Some plugins intentionally use silent! commands that leave v:errmsg set.
  local messages = vim.api.nvim_exec2('messages', { output = true }).output
  assert(not messages:find('Error detected while processing', 1, true), messages)
  for _, name in ipairs({ 'cmp', 'luasnip', 'nvim-tree', 'diagflow', 'nvim-treesitter.configs' }) do
    assert(require(name), 'missing plugin: ' .. name)
  end
  assert(vim.g.colors_name == 'doom-one', 'colorscheme changed')
  assert(vim.fn.exists(':Files') == 2, 'fzf command missing')
  assert(vim.fn.exists(':Git') == 2, 'Fugitive command missing')
  assert(vim.fn.exists('*lightline#update') == 1 or vim.fn.exists('g:loaded_lightline') == 1,
    'Lightline missing')
  assert(vim.g.lightline.colorscheme == 'one', 'Lightline colorscheme changed')
  assert(vim.o.expandtab and vim.o.shiftwidth == 4 and vim.o.softtabstop == 4, 'indentation changed')
  assert(vim.fn.maparg('{<CR>', 'i') == '{<CR>}<C-O>O', 'brace mapping changed')
  assert(vim.fn.maparg('<C-j>', 'n') == '<C-E>', 'scroll-down mapping changed')
  assert(vim.fn.maparg('<C-k>', 'n') == '<C-Y>', 'scroll-up mapping changed')
  assert(vim.fn.maparg('<Space>f', 'n') == ':Files<CR>', 'file-search mapping changed')

  for _, language in ipairs({ 'c', 'cpp', 'fish', 'jsonnet', 'lua', 'starlark', 'rust', 'python', 'yaml' }) do
    vim.treesitter.language.add(language)
    assert(vim.treesitter.get_string_parser('', language):parse(), 'parser failed: ' .. language)
    assert(vim.treesitter.query.get(language, 'highlights'), 'highlight queries missing: ' .. language)
  end
  assert(vim.treesitter.query.get('cpp', 'textobjects'), 'textobject queries missing')

  local configs = require('lspconfig.configs')
  local expected = {
    clangd = 'clangd', pyright = 'pyright-langserver',
    rust_analyzer = 'rust-analyzer', lua_ls = 'lua-language-server',
  }
  for name, executable in pairs(expected) do
    local config = configs[name].manager.config
    assert(config.cmd[1] == executable, name .. ' must use the server from PATH')
    assert(config.autostart == (vim.fn.executable(executable) == 1),
      name .. ' should only autostart when its executable is available')
  end
  assert(vim.fn.filereadable(vim.fn.stdpath('config') .. '/lua/dotfiles/python.lua') == 1,
    'Home Manager did not install the Python worktree helper')
  assert(configs.pyright.manager.config.on_new_config == require('dotfiles.python').pyright.on_new_config,
    'Python worktree defaults must load without lsp-local.lua')

  -- First-party Python sources outside lib/project must resolve without wheels.
  local checkout = vim.fn.tempname()
  local package_root = checkout .. '/model-runner/torch-bst-api'
  vim.fn.mkdir(checkout .. '/oaipackaging/oaipkg', 'p')
  vim.fn.mkdir(package_root .. '/torch_bst_api/jit', 'p')
  vim.fn.writefile({ 'gitdir: /unused/worktree-metadata' }, checkout .. '/.git')
  vim.fn.writefile({ '[project]', 'name = "torch-bst-api"', '[tool.oaipkg]' },
    package_root .. '/pyproject.toml')
  local python_config = { settings = { python = { analysis = {} } } }
  configs.pyright.manager.config.on_new_config(python_config, package_root)
  local found_package = vim.tbl_contains(python_config.settings.python.analysis.extraPaths, package_root)
  vim.fn.delete(checkout, 'rf')
  assert(found_package, 'model-runner sources must resolve without installing a wheel')

  local buffer = vim.api.nvim_create_buf(false, true)
  configs.pyright.manager.config.on_attach({
    supports_method = function(_, method)
      assert(method == 'textDocument/inlayHint', 'incorrect LSP capability call')
      return false
    end,
  }, buffer)
  local found_definition = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(buffer, 'n')) do
    if mapping.lhs == 'gd' then found_definition = true end
  end
  assert(found_definition, 'LSP attachment did not install navigation mappings')
  vim.api.nvim_buf_delete(buffer, { force = true })
end)

if not ok then
  io.stderr:write(tostring(err) .. '\n')
  vim.cmd('cquit 1')
else
  print('Neovim plugins, parsers, mappings and optional language-server configuration passed')
  vim.cmd('qa!')
end
