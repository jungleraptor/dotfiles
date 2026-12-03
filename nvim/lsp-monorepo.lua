-- Installed by Home Manager as the dotfiles.python module.
-- Keep project roots/configuration, but resolve sources within the same checkout.
return {
  pyright = {
    on_new_config = function(config, root_dir)
      local checkout = vim.fs.root(root_dir, '.git')
      local python = config.settings.python

      -- A nested package can use the checkout's venv without inheriting a venv
      -- from another worktree (or requiring Neovim to start from that directory).
      local directory = root_dir
      while directory do
        local interpreter = directory .. '/.venv/bin/python'
        if vim.fn.executable(interpreter) == 1 then
          python.pythonPath = interpreter
          break
        end
        if directory == checkout then break end
        directory = vim.fs.dirname(directory)
        if directory == '/' then break end
      end

      if not checkout or not vim.uv.fs_stat(checkout .. '/oaipackaging/oaipkg') then
        return
      end

      -- oaipkg's runtime import hooks are invisible to static analysis. Expose
      -- the package roots present in this (possibly sparse) checkout explicitly.
      -- This is for browsing; it neither installs nor builds any dependencies.
      local command = { 'rg', '--files', '--glob', 'pyproject.toml', '--' }
      for _, path in ipairs({ 'lib', 'project', 'model-runner', 'api', 'oaipackaging' }) do
        if vim.uv.fs_stat(checkout .. '/' .. path) then
          command[#command + 1] = path
        end
      end
      local result = vim.system(command, { cwd = checkout, text = true }):wait(10000)
      if result.code ~= 0 then
        vim.schedule(function()
          vim.notify('Pyright source discovery failed: ' .. (result.stderr or ''), vim.log.levels.WARN)
        end)
        return
      end

      local paths = vim.deepcopy(python.analysis.extraPaths or {})
      local function add(path)
        if not vim.tbl_contains(paths, path) then paths[#paths + 1] = path end
      end
      add(checkout)
      local manifests = vim.split(result.stdout, '\n', { trimempty = true })
      table.sort(manifests)
      for _, manifest in ipairs(manifests) do
        local path = checkout .. '/' .. manifest
        local content = table.concat(vim.fn.readfile(path), '\n')
        if content:find('[project]', 1, true) and content:find('[tool.oaipkg]', 1, true) then
          local package_root = vim.fs.dirname(path)
          if vim.uv.fs_stat(package_root .. '/src') then add(package_root .. '/src') end
          add(package_root)
        end
      end
      python.analysis.extraPaths = paths

      -- Interpreter discovery must not trigger oaipkg dependency installation.
      config.cmd_env = vim.tbl_extend('force', config.cmd_env or {}, {
        OAIPKG_DISABLE_META_MISSING = '1',
        OAIPKG_BOOTSTRAP_SKIP = '1',
      })
    end,
  },
}
