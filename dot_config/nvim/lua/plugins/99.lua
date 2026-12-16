local _99 = require("99")
local ai_providers = require("ai_providers")

local cwd = vim.uv.cwd()
local basename = vim.fs.basename(cwd)

-- Registers Kiro, Claude, Antigravity, Codex, Grok Build, and the quota-aware
-- AutoBalanceProvider (backed by ~/.local/bin/agent-capacity) on _99.Providers.
local AutoProvider = ai_providers.setup(_99)

_99.setup({
  provider = AutoProvider,
  logger = {
    level = _99.DEBUG,
    path = "/tmp/" .. basename .. ".99.debug",
    print_on_error = true,
  },
  tmp_dir = "./tmp",
  completion = {
    custom_rules = { "scratch/custom_rules/" },
    files = {},
    source = "blink",
  },
  md_files = { "agents.md" },
})

require("ai_prompts").install(_99)

require("which-key").add({
  {
    -- Takes the current visual selection, opens a prompt buffer for instructions, then sends the selection + prompt to the AI provider which replaces the selection with the AI-generated result. Enters insert mode in the prompt buffer automatically.
    mode = "v",
    "<leader>av",
    function()
      _99.visual({})
      vim.schedule(function()
        vim.cmd("startinsert")
      end)
    end,
    desc = "99: visual edit selection",
  },
  {
    -- Fixes the diagnostic(s) or inline mentor note(s) on the current line using 99 vibe. Opens a picker if multiple exist, applies directly if straightforward, or shows a follow-up resolution popup if ambiguous.
    mode = "n",
    "<leader>af",
    function()
      require("ai_fix").fix()
    end,
    desc = "99: fix diagnostic / note",
  },
  {
    mode = "x",
    "<leader>af",
    function()
      require("ai_fix").fix({ visual = true })
    end,
    desc = "99: fix diagnostics in selection",
  },
  {
    -- Opens an interactive floating picker showing live agent-capacity quotas to switch between AutoBalance, Kiro, Claude, Antigravity, Codex, and Grok Build, change model, or cycle effort level.
    mode = "n",
    "<leader>ap",
    function()
      require("ai_providers").select_provider()
    end,
    desc = "AI: select provider / effort (99 + Mentor)",
  },
  {
    -- Picks a model for the currently active 99 provider.
    mode = "n",
    "<leader>am",
    function()
      require("ai_providers").select_model()
    end,
    desc = "AI: select model (99 + Mentor)",
  },
  {
    -- Stops/kills all in-flight AI requests. The underlying provider process is terminated and any partial results are discarded. Use this to cancel a request you no longer want.
    mode = "n",
    "<leader>ax",
    function()
      _99.stop_all_requests()
    end,
    desc = "99: stop all requests",
  },
  {
    -- Opens a prompt buffer for a "vibe" session - an open-ended agentic coding session where the AI provider can freely make changes across the project (like a vibe-coding session). Enters insert mode in the prompt buffer.
    mode = "n",
    "<leader>ad",
    function()
      _99.vibe({})
      vim.schedule(function()
        vim.cmd("startinsert")
      end)
    end,
    desc = "99: vibe",
  },
  {
    -- Read-only: searches the project for code matching the prompt and puts the hits, with notes, in the quickfix list.
    mode = "n",
    "<leader>as",
    function()
      _99.search({})
      vim.schedule(function()
        vim.cmd("startinsert")
      end)
    end,
    desc = "99: search",
  },
  {
    -- Opens a selection window listing previous successful AI interactions. Selecting one re-opens its results: for search/vibe it opens the quickfix list, for tutorial it opens a split with the tutorial content. Also an action for the list of previous.
    mode = "n",
    "<leader>ao",
    function()
      _99.open()
    end,
    desc = "99: open",
  },
  {
    -- Clears the history of all previous search and visual operations. This removes them from the tracking list so they no longer appear in the open selector.
    mode = "n",
    "<leader>aC",
    function()
      _99.clear_previous_requests()
    end,
    desc = "99: clear previous requests",
  },
  {

    -- Opens a prompt buffer for a tutorial request. The AI generates an interactive tutorial/explanation which is then displayed in a vertical split with word wrap enabled. Enters insert mode in the prompt buffer.
    mode = "n",
    "<leader>at",
    function()
      _99.tutorial({})
      vim.schedule(function()
        vim.cmd("startinsert")
      end)
    end,
    desc = "99: tutorial",
  },
})
