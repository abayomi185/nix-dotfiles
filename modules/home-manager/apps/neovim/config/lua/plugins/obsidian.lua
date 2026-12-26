return {
  "obsidian-nvim/obsidian.nvim",
  -- the obsidian vault in this default config  ~/obsidian-vault
  -- If you want to use the home shortcut '~' here you need to call 'vim.fn.expand':
  -- event = { "bufreadpre " .. vim.fn.expand "~" .. "/my-vault/**.md" },
  event = { "BufReadPre  */iCloud~md~obsidian/*.md" },

  dependencies = { "nvim-lua/plenary.nvim" },
  ---@type obsidian.config
  opts = {
    legacy_commands = false,
    ui = { enabled = false }, -- render-markdown handles rendering
    workspaces = {
      {
        -- specify the vault location. no need to call 'vim.fn.expand' here
        path = vim.env.HOME .. "/Library/Mobile Documents/iCloud~md~obsidian/Documents/Life",
      },
    },
    open = {
      use_advanced_uri = true,
    },
    templates = {
      folder = "templates",
      date_format = "%Y-%m-%d-%a",
      time_format = "%H:%M",
    },
    attachments = {
      folder = "!assets",
    },
    daily_notes = {
      folder = "daily",
    },
  },
}
