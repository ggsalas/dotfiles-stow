return {
  -- jupytext: convierte .ipynb (JSON) a markdown al abrir, y de vuelta al guardar
  -- requiere el CLI `jupytext` (no disponible en Mason)
  {
    "GCBallesteros/jupytext.nvim",
    build = "mise exec python -- pip install jupytext",
    config = function()
      local jupytext_group = vim.api.nvim_create_augroup("JupytextCleanup", { clear = true })
      vim.api.nvim_create_autocmd("BufReadCmd", {
        group = jupytext_group,
        pattern = "*.ipynb",
        callback = function(e)
          vim.b[e.buf].jupytext_loading = true
        end,
      })
      require("jupytext").setup({
        format = "auto:hydrogen", -- Hydrogen cells (# %%) con extensión según el lenguaje
      })

      -- Quitar el espacio entre un enunciado Markdown y su celda de código.
      vim.api.nvim_create_autocmd("FileType", {
        group = jupytext_group,
        pattern = "python",
        callback = function(e)
          if not vim.b[e.buf].jupytext_loading then
            return
          end
          vim.b[e.buf].jupytext_loading = nil

          local function preview_or_hover()
            local line = vim.api.nvim_win_get_cursor(0)[1]
            local lines = vim.api.nvim_buf_get_lines(e.buf, 0, -1, false)
            local function is_comment(text)
              return text ~= nil
                and text:match("^%s*#")
                and not text:match("^%s*# %%%%")
                and not text:match("^%s*# In%[%s*%d*%s*%]:%s*$")
            end

            if not is_comment(lines[line]) then
              if #vim.lsp.get_clients({ bufnr = e.buf, method = "textDocument/hover" }) > 0 then
                vim.lsp.buf.hover()
              else
                require("snacks").image.hover()
              end
              return
            end

            local first, last = line, line
            while is_comment(lines[first - 1]) do
              first = first - 1
            end
            while is_comment(lines[last + 1]) do
              last = last + 1
            end

            local contents = {}
            for i = first, last do
              contents[#contents + 1] = (lines[i]:gsub("^%s*# ?", "", 1))
            end
            vim.lsp.util.open_floating_preview(contents, "markdown", {
              focus_id = "notebook_instructions",
              border = "rounded",
              max_width = math.max(1, math.min(84, vim.api.nvim_win_get_width(0) - 4)),
              max_height = math.max(1, math.floor(vim.api.nvim_win_get_height(0) / 2)),
              wrap = true,
            })
          end

          local function map_preview()
            vim.keymap.set("n", "K", preview_or_hover, {
              buffer = e.buf,
              desc = "read notebook instructions or show hover",
              silent = true,
            })
          end

          map_preview()
          vim.api.nvim_clear_autocmds({ group = jupytext_group, event = "LspAttach", buffer = e.buf })
          vim.api.nvim_create_autocmd("LspAttach", {
            group = jupytext_group,
            buffer = e.buf,
            callback = function()
              vim.schedule(function()
                if vim.api.nvim_buf_is_loaded(e.buf) then
                  map_preview()
                end
              end)
            end,
          })

          local parser = vim.treesitter.get_parser(e.buf, "python", { error = false })
          if not parser then
            return
          end

          local lines = vim.api.nvim_buf_get_lines(e.buf, 0, -1, false)
          local root = parser:parse()[1]:root()
          local gaps = {}
          local in_markdown = false
          for node in root:iter_children() do
            local row, column = node:start()
            local line = lines[row + 1]
            if node:type() == "comment" and column == 0 and line:match("^# %%%%") then
              local markdown = line:match("^# %%%%[ \t]*%[markdown%]") ~= nil
              local raw = line:match("^# %%%%[ \t]*%[raw%]") ~= nil
              if in_markdown and not markdown and not raw then
                local first = row
                while first > 0 and not lines[first]:find("%S") do
                  first = first - 1
                end
                if first < row then
                  gaps[#gaps + 1] = { first, row }
                end
              end
              in_markdown = markdown
            end
          end

          if #gaps > 0 then
            for i = #gaps, 1, -1 do
              vim.api.nvim_buf_set_lines(e.buf, gaps[i][1], gaps[i][2], false, {})
            end
            vim.bo[e.buf].modified = false
          end
        end,
      })

      -- Antes de guardar, cerrar cualquier buffer .py asociado que cause E139
      vim.api.nvim_create_autocmd("BufWritePre", {
        group = jupytext_group,
        pattern = "*.ipynb",
        callback = function(e)
          -- jupytext genera el .py con la misma raíz que el .ipynb
          local py_file = vim.fn.resolve(vim.fn.expand(e.file:gsub("%.ipynb$", ".py")))
          for _, buf in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) then
              local buf_name = vim.fn.resolve(vim.api.nvim_buf_get_name(buf))
              if buf_name == py_file then
                vim.api.nvim_buf_delete(buf, { force = true })
              end
            end
          end
        end,
      })
    end,
  },

  -- molten-nvim: ejecucion de codigo y visualizacion de outputs
  {
    "benlubas/molten-nvim",
    version = "^1.0.0",
    build = {
      "uv tool install pynvim --with nbformat --with jupyter_client --with ipykernel --with cairosvg --with pnglatex --with plotly --with pyperclip --force",
      ":UpdateRemotePlugins",
    },
    init = function()
      vim.g.molten_output_win_max_height = 12
      vim.g.molten_auto_open_output = false
      vim.g.molten_wrap_output = true
      vim.g.molten_virt_text_output = true
      vim.g.molten_virt_lines_off_by_1 = true
    end,
    config = function()
      local molten_group = vim.api.nvim_create_augroup("MoltenConfig", { clear = true })

      local output_highlight = "NormalFloat"

      local function highlight_notebook_output()
        local highlights = vim.opt_local.winhighlight:get()
        if vim.fn.expand("%:e") == "ipynb" then
          highlights.MoltenVirtualText = output_highlight
        elseif highlights.MoltenVirtualText == output_highlight then
          highlights.MoltenVirtualText = nil
        else
          return
        end
        vim.opt_local.winhighlight = highlights
      end

      highlight_notebook_output()
      vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, {
        group = molten_group,
        callback = highlight_notebook_output,
      })

      -- keymaps
      vim.keymap.set("n", "M", ":noautocmd MoltenEnterOutput<CR>", { desc = "open output window", silent = true })
      vim.keymap.set("n", "<leader>mh", ":MoltenHideOutput<CR>", { desc = "close output window", silent = true })

      local marker = "^# %%%%[ \t]*"
      local function is_cell_marker(line)
        return line:match(marker) or line:match("^# In%[%s*%d*%s*%]:%s*$")
      end

      local function is_code_cell(line)
        return not (line:match(marker .. "%[markdown%]") or line:match(marker .. "%[raw%]"))
      end

      local function in_python_notebook()
        return vim.fn.expand("%:e") == "ipynb" and vim.bo.filetype == "python"
      end

      local function current_cell_header(lines)
        local header = vim.api.nvim_win_get_cursor(0)[1]
        while header > 0 and not is_cell_marker(lines[header]) do
          header = header - 1
        end
        return header
      end

      local function cell_end(lines, first)
        local last = first
        while last <= #lines and not is_cell_marker(lines[last]) do
          last = last + 1
        end
        return last - 1
      end

      local function trim_blank_end(lines, first, last)
        while last >= first and not lines[last]:find("%S") do
          last = last - 1
        end
        return last
      end

      vim.keymap.set("n", "<leader>mm", function()
        if not in_python_notebook() then
          vim.cmd("MoltenReevaluateCell")
          return
        end

        local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
        local header = current_cell_header(lines)
        if header == 0 or not is_code_cell(lines[header]) then
          vim.notify("Pon el cursor en una celda de código.", vim.log.levels.INFO)
          return
        end

        local first = header + 1
        local last = trim_blank_end(lines, first, cell_end(lines, first))
        if last < first then
          vim.notify("La celda de código está vacía.", vim.log.levels.INFO)
          return
        end

        vim.fn.MoltenEvaluateRange(first, last)
      end, { desc = "run cell", silent = true })

      vim.api.nvim_create_user_command("NotebookRunAbove", function(opts)
        if not in_python_notebook() then
          vim.notify("Abre un notebook de Python.", vim.log.levels.INFO)
          return
        end

        local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
        local current_header = current_cell_header(lines)
        local ranges = {}
        local line = 1
        while line < current_header do
          if is_cell_marker(lines[line]) then
            local first = line + 1
            local last = cell_end(lines, first)
            if is_code_cell(lines[line]) then
              local code_end = trim_blank_end(lines, first, last)
              if code_end >= first then
                ranges[#ranges + 1] = { first, code_end }
              end
            end
            line = last + 1
          else
            line = line + 1
          end
        end

        if #ranges == 0 then
          vim.notify("No hay celdas de código arriba.", vim.log.levels.INFO)
          return
        end

        local kernels = vim.fn.MoltenRunningKernels(true)
        if #kernels == 0 then
          vim.notify("Inicia el kernel con :MoltenInit y vuelve a ejecutar el comando.", vim.log.levels.WARN)
          return
        end
        if opts.args == "" and #kernels > 1 then
          vim.notify("Indica el kernel con :NotebookRunAbove <kernel>.", vim.log.levels.INFO)
          return
        end

        local kernel = opts.args == "" and kernels[1] or opts.args
        if not vim.tbl_contains(kernels, kernel) then
          vim.notify("El kernel no está activo en este notebook: " .. kernel, vim.log.levels.WARN)
          return
        end
        for _, range in ipairs(ranges) do
          vim.fn.MoltenEvaluateRange(kernel, range[1], range[2])
        end
      end, {
        desc = "run notebook cells above the cursor",
        nargs = "?",
        complete = function()
          return vim.fn.MoltenRunningKernels(true)
        end,
      })
      vim.keymap.set("n", "<leader>mB", "<Cmd>NotebookRunAbove<CR>", { desc = "run cells above", silent = true })
      vim.keymap.set(
        "v",
        "<leader>mm",
        ":<C-u>MoltenEvaluateVisual<CR>gv",
        { desc = "run visual range", silent = true }
      )
      vim.keymap.set("n", "<leader>mA", ":MoltenReevaluateAll<CR>", { desc = "run all cells", silent = true })
      vim.keymap.set("n", "<leader>ml", ":MoltenEvaluateLine<CR>", { desc = "run line", silent = true })
      vim.keymap.set("n", "<leader>md", ":MoltenDelete<CR>", { desc = "delete Molten cell", silent = true })
      vim.keymap.set("n", "<leader>mD", ":%MoltenDelete<CR>", { desc = "delete all Molten outputs", silent = true })

      -- Sobrescribir ]] y [[ para navegación de celdas en archivos jupyter
      vim.api.nvim_create_autocmd("FileType", {
        group = molten_group,
        pattern = "python", -- jupytext convierte .ipynb a python con style=hydrogen
        callback = function()
          vim.keymap.set("n", "]]", function()
            vim.cmd("MoltenHideOutput")
            vim.cmd("MoltenNext")
            vim.cmd("normal! zv") -- open fold if exists
            vim.cmd("normal! zt") -- scroll to put cursor at top
          end, { buffer = true, desc = "next cell", silent = true })

          vim.keymap.set("n", "[[", function()
            vim.cmd("MoltenHideOutput")
            vim.cmd("MoltenPrev")
            vim.cmd("normal! zv") -- open fold if exists
            vim.cmd("normal! zt") -- scroll to put cursor at top
          end, { buffer = true, desc = "prev cell", silent = true })

          vim.keymap.set("n", "<leader>]", function()
            vim.cmd("MoltenHideOutput")
            vim.cmd("MoltenNext")
            vim.cmd("normal! zv") -- open fold if exists
            vim.cmd("normal! zt") -- scroll to put cursor at top
            vim.cmd("MoltenReevaluateCell")
          end, { buffer = true, desc = "next cell", silent = true })
        end,
      })

      -- Guardar PATH original para no contaminarlo
      local original_path = vim.env.PATH

      -- Buscar .venv recursivamente en directorios padres
      local find_venv = function(start_path)
        local path = start_path
        while path ~= "/" and path ~= "" do
          local venv = path .. "/.venv"
          if vim.fn.isdirectory(venv) == 1 then
            return venv
          end
          path = vim.fn.fnamemodify(path, ":h")
        end
        return nil
      end

      -- auto-init kernel e importar outputs al abrir un .ipynb
      local imb = function(e)
        vim.schedule(function()
          local file_dir = vim.fn.fnamemodify(e.file, ":p:h")
          local venv = find_venv(file_dir)
          if venv then
            vim.env.VIRTUAL_ENV = venv
            -- Siempre partir del PATH original para no acumular entradas
            vim.env.PATH = venv .. "/bin:" .. original_path
            vim.env.JUPYTER_PATH = venv .. "/share/jupyter"

            -- Si el kernel usa "python" relativo, reinstalarlo con ruta absoluta
            local kernel_json_path = venv .. "/share/jupyter/kernels/python3/kernel.json"
            local f = io.open(kernel_json_path, "r")
            if f then
              local content = f:read("a")
              f:close()
              local kernel_spec = vim.json.decode(content)
              if kernel_spec.argv[1] == "python" then
                vim.fn.system(venv .. "/bin/python -m ipykernel install --prefix " .. venv .. " --name python3")
              end
            end
          else
            vim.env.JUPYTER_PATH = vim.fn
              .system("mise exec python -- python -c 'import jupyter_core.paths as p; print(p.jupyter_path()[0])'")
              :gsub("\n", "")
          end

          local kernels = vim.fn.MoltenAvailableKernels()
          local try_kernel_name = function()
            local f = io.open(e.file, "r")
            if not f then
              return nil
            end
            local content = f:read("a")
            f:close()
            local metadata = vim.json.decode(content)["metadata"]
            return metadata.kernelspec.name
          end
          local ok, kernel_name = pcall(try_kernel_name)
          if not ok or not vim.tbl_contains(kernels, kernel_name) then
            kernel_name = nil
            local venv_env = os.getenv("VIRTUAL_ENV") or os.getenv("CONDA_PREFIX")
            if venv_env ~= nil then
              kernel_name = string.match(venv_env, "/.+/(.+)")
            end
          end
          if kernel_name ~= nil and vim.tbl_contains(kernels, kernel_name) then
            vim.cmd(("MoltenInit %s"):format(kernel_name))
          end
          vim.cmd("MoltenImportOutput")
        end)
      end

      -- Usar BufAdd para inicializar molten (se ejecuta una vez al crear el buffer,
      -- a diferencia de BufWinEnter que se ejecuta en cada cambio de ventana)
      vim.api.nvim_create_autocmd("BufAdd", {
        group = molten_group,
        pattern = "*.ipynb",
        callback = imb,
      })

      -- Configurar los pliegues al mostrar el notebook, sin reiniciarlos al iniciar el kernel.
      vim.api.nvim_create_autocmd("BufWinEnter", {
        group = molten_group,
        pattern = "*.ipynb",
        callback = function()
          local foldexpr = "getline(v:lnum)=~'^# %%' ? '>1' : getline(v:lnum-1)=~'^# %%' ? 1 : '='"
          if vim.wo.foldexpr ~= foldexpr then
            vim.wo.foldmethod = "expr"
            vim.wo.foldexpr = foldexpr
            vim.wo.foldlevel = 99
          end
        end,
      })
    end,
  },
}
