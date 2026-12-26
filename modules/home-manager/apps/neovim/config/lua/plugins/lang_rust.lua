local prefix = "<Leader>r"

---@type LazySpec
return {
  {
    "AstroNvim/astrocore",
    opts = function(_, opts)
      local maps = opts.mappings

      -- Rust mappings
      maps.n[prefix] = { desc = "󱘗 Rust" }
      maps.n[prefix .. "e"] = { "<cmd>RustLsp expandMacro<Cr>", desc = "Expand Macro" }
      maps.n[prefix .. "g"] = { "<cmd>RustLsp crateGraph<Cr>", desc = "Expand Macro" }
      maps.n[prefix .. "o"] = { "<cmd>RustLsp openCargo<Cr>", desc = "Expand Macro" }
      maps.n[prefix .. "d"] = { "<cmd>RustLsp openDocs<Cr>", desc = "Expand Macro" }
      maps.n[prefix .. "r"] = { "<cmd>RustLsp reloadWorkspace<Cr>", desc = "Expand Macro" }
      maps.n[prefix .. "l"] = { "<cmd>RustLsp explainError<Cr>", desc = "Expand Macro" }
    end,
  },
  {
    "mrcjkb/rustaceanvim",
    version = "^9",
    ft = "rust",
    specs = {
      {
        "AstroNvim/astrolsp",
        optional = true,
        ---@type AstroLSPOpts
        opts = {
          handlers = { rust_analyzer = false }, -- disable setup of `rust_analyzer`
        },
      },
    },
    opts = function()
      -- Set by project dev shells; otherwise rustaceanvim finds codelldb itself
      local adapter
      local codelldb, liblldb = vim.env.CODE_LLDB_PATH, vim.env.LIB_LLDB_PATH
      if codelldb and liblldb then
        liblldb = liblldb .. (vim.uv.os_uname().sysname == "Linux" and ".so" or ".dylib")
        adapter = require("rustaceanvim.config").get_codelldb_adapter(codelldb, liblldb)
      end

      return {
        server = {
          default_settings = {
            ["rust-analyzer"] = {
              cargo = { features = "all" },
              completion = { postfix = { enable = false } },
              files = { exclude = { ".direnv", ".git", "target" } },
              imports = { granularity = { enforce = true } },
              inlayHints = { lifetimeElisionHints = { enable = "always", useParameterNames = true } },
            },
          },
        },
        dap = { adapter = adapter, load_rust_types = true },
      }
    end,
    config = function(_, opts) vim.g.rustaceanvim = require("astrocore").extend_tbl(opts, vim.g.rustaceanvim) end,
  },
  {
    "Saecki/crates.nvim",
    lazy = true,
    event = { "BufRead Cargo.toml" },
    opts = {
      completion = {
        crates = { enabled = true },
      },
      lsp = {
        enabled = true,
        on_attach = function(...) require("astrolsp").on_attach(...) end,
        actions = true,
        completion = true,
        hover = true,
      },
    },
  },
  {
    "nvim-neotest/neotest",
    optional = true,
    opts = function(_, opts)
      if not opts.adapters then opts.adapters = {} end
      local rustaceanvim_avail, rustaceanvim = pcall(require, "rustaceanvim.neotest")
      if rustaceanvim_avail then table.insert(opts.adapters, rustaceanvim) end
    end,
  },
}
