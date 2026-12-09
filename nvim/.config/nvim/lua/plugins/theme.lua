-- Omarchy manages the colours itself (and changes them live), so use its theme
-- plugin there. Everywhere else (macOS) use everforest.
-- Same check omarchy-theme.nvim uses to know it is running on Omarchy.
local is_omarchy = vim.uv.fs_stat(vim.fn.expand("~/.local/state/omarchy/current/theme.name")) ~= nil

if is_omarchy then
  return {
    "EskelinenAntti/omarchy-theme.nvim",
    lazy = false,
    priority = 1000,
    config = function()
      vim.cmd.colorscheme("omarchy")
    end,
  }
end

return {
  "sainnhe/everforest",
  name = "everforest",
  config = function()
    vim.g.everforest_background = "hard"
    vim.g.everforest_transparent_background = 1
    vim.g.everforest_cursor = "purple"
    vim.opt.termguicolors = true

    -- everforest's DiffText is strong blue with a forced bg0 fg (near white in light mode): unreadable.
    -- Use a soft background and keep the syntax colours.
    vim.api.nvim_create_autocmd("ColorScheme", {
      pattern = "everforest",
      callback = function()
        local p = vim.fn["everforest#get_palette"](vim.g.everforest_background, vim.empty_dict())
        vim.api.nvim_set_hl(0, "DiffText", { bg = p.bg_yellow[1], bold = true })
      end,
    })

    vim.cmd("colorscheme everforest")
  end,
}
