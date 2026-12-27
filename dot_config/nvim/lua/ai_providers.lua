-- Multi-provider registry, quota-aware AutoBalanceProvider (backed by
-- ~/.local/bin/agent-capacity), and interactive provider/model/effort picker
-- for ThePrimeagen/99. Whichever provider is picked, by hand or by quota, a
-- failure moves the request to the next best one and is recorded with
-- agent-capacity, so a lapsed subscription can stay configured.
local api = vim.api
local ui = require("ui_float")

local M = {}

local ns = api.nvim_create_namespace("ai_providers_ui")

local CACHE_TTL_SEC = 600 -- 10 minutes, per ~/.agents/DELEGATION.md
local AGENT_CAPACITY = vim.fn.expand("~/.local/bin/agent-capacity")
local EFFORT_CYCLE = { "auto", "low", "medium", "high" }
-- A provider picked by hand is passed over this long after it failed; picking
-- it again tries it at once.
local CHOSEN_RETRY_SEC = 600
local CLAUDE_VERIFIED_ALIASES = { opus = true, sonnet = true, haiku = true }

local OP_TO_TASK = {
  visual = "routine",
  vibe = "routine",
  search = "research",
  tutorial = "writing",
}

local state = {
  _99 = nil,
  effort_override = nil, -- nil ("auto") | "low" | "medium" | "high"
  explicit_model = nil, -- preserved across effort changes until provider changes
  cache = {}, -- [task] = { fetched_at = epoch_s, data = decoded_json }
  failed_at = {}, -- [provider key] = epoch_s of the last failure when picked by hand
  cleared = {}, -- [provider key] = true once a success cleared its recorded failures
  last_route = nil, -- { task, provider, model, effort, remaining, slack, fallback, at }
  providers = {},
  order = {},
}

local function capacity_bin()
  if vim.fn.executable(AGENT_CAPACITY) == 1 then
    return AGENT_CAPACITY
  end
  if vim.fn.executable("agent-capacity") == 1 then
    return "agent-capacity"
  end
  return nil
end

local function effective_effort(context, default_effort)
  return state.effort_override or (context and context._effort) or default_effort or "medium"
end

local function only_unverified_reason(reasons)
  return type(reasons) == "table" and #reasons == 1 and reasons[1] == "model_availability_unverified"
end

-- Check if a candidate from agent-capacity routing can be dispatched locally.
local function candidate_usable(cand, reserve, exec_fn)
  if type(cand) ~= "table" then
    return false
  end
  local p = cand.provider
  local bin = ({
    claude = "claude",
    codex = "codex",
    antigravity = "agy",
    grok = "grok",
  })[p]
  if not bin or exec_fn(bin) ~= 1 then
    return false
  end
  if cand.eligible == true then
    return true
  end
  -- Claude CLI has no machine-readable model catalog, so agent-capacity marks
  -- native aliases (opus/sonnet/haiku) as model_availability_unverified even
  -- when quota is fresh and healthy.
  if
    p == "claude"
    and CLAUDE_VERIFIED_ALIASES[cand.model_id]
    and cand.freshness == "fresh"
    and only_unverified_reason(cand.reasons)
    and type(cand.remaining_percent) == "number"
    and cand.remaining_percent > (reserve or 15)
  then
    return true
  end
  return false
end

-- Pure routing decision from decoded `agent-capacity --json --task <task>`.
-- Providers in `tried` are left out.
-- Returns { provider_key, model, effort, service_tier, remaining, slack, fallback }
function M.pick_route(report, exec_fn, tried)
  exec_fn = exec_fn or vim.fn.executable
  local routing = type(report) == "table" and report.routing or nil
  if type(routing) ~= "table" then
    return nil
  end
  local reserve = routing.reserve_percent or 15
  local function usable(cand)
    return candidate_usable(cand, reserve, exec_fn) and not (tried and tried[cand.provider])
  end

  local function to_route(cand)
    return {
      provider_key = cand.provider,
      model = cand.model_id,
      effort = cand.reasoning_effort or (cand.provider == "grok" and "high" or "medium"),
      service_tier = cand.service_tier or "default",
      remaining = cand.remaining_percent,
      slack = cand.slack_percent,
      fallback = false,
    }
  end

  if usable(routing.preferred_unverified) then
    return to_route(routing.preferred_unverified)
  end
  if usable(routing.recommended) then
    return to_route(routing.recommended)
  end
  for _, cand in ipairs(routing.candidates or {}) do
    if usable(cand) then
      return to_route(cand)
    end
  end
  return nil
end

-- Extract per-provider remaining % summary from a capacity report for UI display.
local function summarize_quotas(report)
  local out = {}
  local routing = type(report) == "table" and report.routing or nil
  for _, cand in ipairs((routing and routing.candidates) or {}) do
    local key = cand.provider
    if key and not out[key] and type(cand.remaining_percent) == "number" then
      out[key] = {
        remaining = math.floor(cand.remaining_percent + 0.5),
        slack = type(cand.slack_percent) == "number" and math.floor(cand.slack_percent + 0.5) or nil,
        model = cand.model_id,
        failed = vim.tbl_contains(cand.reasons or {}, "recent_failure"),
      }
    end
  end
  return out
end

function M.fetch_capacity(task, opts, callback)
  opts = opts or {}
  task = task or "routine"
  local now_s = os.time()
  local entry = state.cache[task]
  if not opts.force and entry and (now_s - entry.fetched_at) < CACHE_TTL_SEC then
    callback(entry.data, nil)
    return
  end

  local bin = capacity_bin()
  if not bin then
    callback(nil, "agent-capacity not found on PATH")
    return
  end

  vim.system(
    { bin, "--json", "--task", task },
    { text = true, timeout = 25000 },
    vim.schedule_wrap(function(obj)
      if obj.code ~= 0 or not obj.stdout or obj.stdout == "" then
        callback(nil, "agent-capacity failed (exit " .. tostring(obj.code) .. ")")
        return
      end
      local ok, decoded = pcall(vim.json.decode, obj.stdout)
      if not ok or type(decoded) ~= "table" then
        callback(nil, "agent-capacity returned invalid JSON")
        return
      end
      state.cache[task] = { fetched_at = os.time(), data = decoded }
      callback(decoded, nil)
    end)
  )
end

function M.invalidate_cache()
  state.cache = {}
end

local function run_capacity(args, stdin, on_done)
  local bin = capacity_bin()
  if not bin then
    if on_done then
      on_done()
    end
    return
  end
  vim.system(
    vim.list_extend({ bin }, args),
    { text = true, timeout = 5000, stdin = stdin or "" },
    vim.schedule_wrap(function()
      M.invalidate_cache()
      if on_done then
        on_done()
      end
    end)
  )
end

-- Tell agent-capacity that a route refused real work, so every client skips it
-- until the record expires. It has no kiro routes. `on_done` runs once the
-- record is written, so a probe it starts already sees it.
local function record_failure(key, model, err, on_done)
  if key == "kiro" then
    on_done()
    return
  end
  run_capacity({ "--record-failure", key .. "/" .. model, "--failure-reason", "auto" }, err, on_done)
end

-- 99 raises an error when a provider process fails, which is noise when
-- another provider takes over, so an attempt logs that as a warning.
local function attempt_context(context)
  return setmetatable({
    logger = {
      set_area = function(_, area)
        local logger = context.logger:set_area(area)
        return setmetatable({
          fatal = function(_, ...)
            logger:warn(...)
          end,
        }, { __index = logger })
      end,
    },
    _set_process = function(_, proc)
      context:_set_process(proc)
    end,
  }, { __index = context })
end

-- Parse `agy models` output (`<id>\t<label>`), ignoring status lines and
-- stripping only known effort suffixes (-low, -medium, -high, -xhigh).
function M.parse_agy_models(stdout)
  local seen, models = {}, {}
  for line in (stdout or ""):gmatch("[^\n]+") do
    local id = line:match("^(%S+)\t")
    if id then
      local base = id:gsub("%-x?high$", ""):gsub("%-medium$", ""):gsub("%-low$", "")
      if base ~= "" and not seen[base] then
        seen[base] = true
        models[#models + 1] = base
      end
    end
  end
  return models
end

local function ensure_99()
  if state._99 then
    return state._99
  end
  return require("plugins.99").ensure()
end

local function build_providers(_99)
  local Base = _99.Providers.BaseProvider

  -- 1. KiroProvider (patched on 99's existing table so it survives picker switches)
  local Kiro = _99.Providers.KiroProvider
  local orig_kiro_cmd = Kiro._orig_build_command or Kiro._build_command
  Kiro._orig_build_command = orig_kiro_cmd
  function Kiro._build_command(self, query, context)
    local cmd = orig_kiro_cmd(self, query, context)
    table.insert(cmd, #cmd, "--effort")
    table.insert(cmd, #cmd, effective_effort(context, "medium"))
    return cmd
  end
  function Kiro._get_default_model()
    return "claude-opus-5.5"
  end
  function Kiro.fetch_models(cb)
    cb({ "claude-opus-5.5", "claude-sonnet-4.5", "claude-haiku-4.5" }, nil)
  end

  -- 2. ClaudeCodeProvider (patched in place for --effort and live native aliases)
  local Claude = _99.Providers.ClaudeCodeProvider
  function Claude._build_command(_, query, context)
    return {
      "env",
      "AGENT_DELEGATION_DEPTH=1",
      "claude",
      "--dangerously-skip-permissions",
      "--model",
      context.model,
      "--effort",
      effective_effort(context, "medium"),
      "--print",
      query,
    }
  end
  function Claude._get_default_model()
    return "opus"
  end
  function Claude.fetch_models(cb)
    cb({
      "opus",
      "sonnet",
      "haiku",
      "claude-opus-5-5",
      "claude-sonnet-4-5",
      "claude-haiku-4-5",
    }, nil)
  end

  -- 3. CodexProvider (OpenAI Codex CLI)
  local Codex = setmetatable({}, { __index = Base })
  function Codex._get_provider_name()
    return "CodexProvider"
  end
  function Codex._get_default_model()
    return "gpt-6.3-astra"
  end
  function Codex._build_command(_, query, context)
    local effort = effective_effort(context, "medium")
    local tier = (context and context._service_tier) or "default"
    return {
      "env",
      "AGENT_DELEGATION_DEPTH=1",
      "codex",
      "exec",
      "--model",
      context.model,
      "-c",
      ('model_reasoning_effort="%s"'):format(effort),
      "-c",
      ('service_tier="%s"'):format(tier),
      "--sandbox",
      "workspace-write",
      "--ephemeral",
      "--skip-git-repo-check",
      query,
    }
  end
  function Codex.fetch_models(cb)
    cb({ "gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna" }, nil)
  end

  -- 4. AntigravityProvider (agy CLI)
  local Antigravity = setmetatable({}, { __index = Base })
  function Antigravity._get_provider_name()
    return "AntigravityProvider"
  end
  function Antigravity._get_default_model()
    return "gemini-4-neon"
  end
  function Antigravity._build_command(_, query, context)
    return {
      "env",
      "AGENT_DELEGATION_DEPTH=1",
      "agy",
      "--model",
      context.model,
      "--effort",
      effective_effort(context, "medium"),
      "--mode",
      "accept-edits",
      "--sandbox",
      "--print-timeout",
      "600s",
      "-p",
      query,
    }
  end
  function Antigravity.fetch_models(cb)
    if vim.fn.executable("agy") ~= 1 then
      cb({ "gemini-4-neon", "claude-opus-5-5", "claude-sonnet-5-5" }, nil)
      return
    end
    vim.system(
      { "agy", "models" },
      { text = true, timeout = 8000 },
      vim.schedule_wrap(function(obj)
        if obj.code ~= 0 then
          cb({ "gemini-4-neon", "claude-opus-5-5", "claude-sonnet-5-5" }, nil)
          return
        end
        local models = M.parse_agy_models(obj.stdout)
        if #models == 0 then
          models = { "gemini-4-neon", "claude-opus-5-5", "claude-sonnet-5-5" }
        end
        cb(models, nil)
      end)
    )
  end

  -- 5. GrokProvider (Grok Build CLI - Grok models only per DELEGATION.md)
  local Grok = setmetatable({}, { __index = Base })
  -- Ask for the fast tier by name: the default for a plain model id is the
  -- server's to change. An id that already carries settings is left alone.
  local function grok_fast(model)
    if model:match("%]$") or model:match("%-fast$") then
      return model
    end
    return model .. "[fast=true]"
  end
  function Grok._get_provider_name()
    return "GrokProvider"
  end
  function Grok._get_default_model()
    return "grok-4.7"
  end
  function Grok._build_command(_, query, context)
    return {
      "env",
      "AGENT_DELEGATION_DEPTH=1",
      "grok",
      "--permission-mode",
      "acceptEdits",
      "--sandbox",
      "workspace",
      "--no-subagents",
      "-m",
      grok_fast(context.model),
      "--reasoning-effort",
      effective_effort(context, "high"),
      "-p",
      query,
    }
  end
  function Grok.fetch_models(cb)
    cb({ "grok-4.7" }, nil)
  end

  local by_key = {
    kiro = Kiro,
    claude = Claude,
    codex = Codex,
    antigravity = Antigravity,
    grok = Grok,
  }

  -- One 99 request on its way through the providers; each gets at most one try.
  local function new_run(query, context, observer)
    return {
      query = query,
      context = context,
      observer = observer,
      task = OP_TO_TASK[context.operation] or "routine",
      tried = {},
      errors = {},
    }
  end

  local function complete(run, status, res)
    run.observer.on_complete(status, res)
  end

  -- Run on one provider. `on_failed` takes over when it does not work.
  local function attempt(run, route, on_failed)
    local context = run.context
    local key = route.provider_key
    run.tried[key] = true
    context.model = route.model
    context._effort = route.effort
    context._service_tier = route.service_tier
    state.last_route = {
      task = run.task,
      provider = key,
      model = route.model,
      effort = route.effort,
      remaining = route.remaining,
      slack = route.slack,
      fallback = route.fallback or #run.errors > 0,
      at = os.time(),
    }

    local query = run.query
    if #run.errors > 0 then
      -- An agent that failed midway may have edited files or left a partial
      -- response, which must not be repeated or read as this one's.
      vim.fn.delete(context.tmp_file)
      query = query
        .. "\nAnother agent started this request and failed. "
        .. "Check the files for its partial edits before you change anything, and do not apply a change twice."
    end

    local stderr = {}
    local observer = vim.tbl_extend("force", run.observer, {
      on_start = function() end,
      on_stderr = function(line)
        stderr[#stderr + 1] = line
        run.observer.on_stderr(line)
      end,
      on_complete = function(status, res)
        if status ~= "failed" then
          if status == "success" then
            state.failed_at[key] = nil
          end
          complete(run, status, res)
          return
        end
        -- The provider ran but wrote no response: worth another try elsewhere,
        -- though no sign that the provider itself is down.
        local text = vim.trim(table.concat(stderr))
        run.errors[#run.errors + 1] = key .. ": " .. (text:match("[^\n]+$") or res)
        if res:find("^process exit code") then
          record_failure(key, route.model, text ~= "" and text:sub(-4000) or res:sub(-4000), on_failed)
        else
          on_failed()
        end
      end,
    })
    -- vim.system raises when the CLI is not installed.
    local ok, err = pcall(Base.make_request, by_key[key], query, attempt_context(context), observer)
    if not ok then
      run.errors[#run.errors + 1] = key .. ": " .. tostring(err)
      on_failed()
    end
  end

  -- Run on the best provider not yet tried, moving on until one works. Kiro
  -- comes after everything agent-capacity ranks.
  local function run_next(run)
    local function pick(report, err)
      if run.context:is_cancelled() then
        complete(run, "cancelled", "")
        return
      end
      run.report = report
      local route = report and M.pick_route(report, nil, run.tried) or nil
      if not route and not run.tried.kiro then
        route = { provider_key = "kiro", model = Kiro._get_default_model(), effort = "medium", fallback = true }
      end
      -- With nowhere else to go, the provider picked by hand is still the best bet.
      if not route and run.passed_over then
        route, run.passed_over = run.passed_over, nil
      end
      if not route then
        complete(run, "failed", "every AI provider failed\n" .. table.concat(run.errors, "\n"))
        return
      end
      route.effort = state.effort_override or route.effort

      local detail = ("effort: %s"):format(route.effort)
      if type(route.remaining) == "number" then
        detail = detail .. (", %d%% rem"):format(math.floor(route.remaining + 0.5))
      end
      if type(route.slack) == "number" then
        detail = detail .. (", slack %+d%%"):format(math.floor(route.slack + 0.5))
      end
      if route.fallback then
        detail = detail .. ", fallback: " .. (err or "no other subscription available")
      end
      local note = ("99 auto (%s) -> %s / %s [%s]"):format(run.task, route.provider_key, route.model, detail)
      if #run.errors > 0 then
        note = ("99: %s failed, trying the next best (%s)\n%s"):format(
          run.last_key,
          run.errors[#run.errors]:sub(1, 200),
          note
        )
      end
      vim.notify(note, #run.errors > 0 and vim.log.levels.WARN or vim.log.levels.INFO)
      run.last_key = route.provider_key
      attempt(run, route, function()
        run_next(run)
      end)
    end
    -- A failure clears the shared cache, but this run's ranking still stands.
    if run.report then
      pick(run.report)
    else
      M.fetch_capacity(run.task, {}, pick)
    end
  end

  -- A provider picked by hand runs first, then the same chain.
  for key, provider in pairs(by_key) do
    function provider.make_request(_, query, context, observer)
      observer.on_start()
      local run = new_run(query, context, observer)
      if os.time() - (state.failed_at[key] or 0) < CHOSEN_RETRY_SEC then
        run.tried[key] = true
        run.passed_over = {
          provider_key = key,
          model = context.model,
          effort = provider == Grok and "high" or "medium",
        }
        run_next(run)
        return
      end
      run.last_key = key
      local on_complete = observer.on_complete
      run.observer = vim.tbl_extend("force", observer, {
        on_complete = function(status, res)
          -- A renewed subscription works again: let auto routing use it now.
          if status == "success" and #run.errors == 0 and key ~= "kiro" and not state.cleared[key] then
            state.cleared[key] = true
            run_capacity({ "--clear-failure", key })
          end
          on_complete(status, res)
        end,
      })
      attempt(run, { provider_key = key, model = context.model, effort = state.effort_override }, function()
        state.failed_at[key] = os.time()
        state.cleared[key] = nil
        run_next(run)
      end)
    end
  end

  -- 6. AutoBalanceProvider (quota-aware dispatcher using agent-capacity)
  local Auto = setmetatable({}, { __index = Base })
  function Auto._get_provider_name()
    return "AutoBalanceProvider"
  end
  function Auto._get_default_model()
    return "auto"
  end
  function Auto._build_command(_, query, context)
    -- Only used as a signature check by 99 pickers; real dispatch goes through make_request.
    return Kiro:_build_command(query, context)
  end
  function Auto.fetch_models(cb)
    cb({ "auto" }, nil)
  end
  function Auto.make_request(_, query, context, observer)
    observer.on_start()
    run_next(new_run(query, context, observer))
  end

  _99.Providers.CodexProvider = Codex
  _99.Providers.AntigravityProvider = Antigravity
  _99.Providers.GrokProvider = Grok
  _99.Providers.AutoBalanceProvider = Auto

  state.providers = {
    AutoBalanceProvider = { provider = Auto, label = "AutoBalance", key = "auto", cli = "agent-capacity" },
    KiroProvider = { provider = Kiro, label = "Kiro", key = "kiro", cli = "kiro-cli" },
    ClaudeCodeProvider = { provider = Claude, label = "Claude", key = "claude", cli = "claude" },
    AntigravityProvider = { provider = Antigravity, label = "Antigravity", key = "antigravity", cli = "agy" },
    CodexProvider = { provider = Codex, label = "Codex", key = "codex", cli = "codex" },
    GrokProvider = { provider = Grok, label = "Grok Build", key = "grok", cli = "grok" },
  }
  state.order = {
    "AutoBalanceProvider",
    "KiroProvider",
    "ClaudeCodeProvider",
    "AntigravityProvider",
    "CodexProvider",
    "GrokProvider",
  }

  return Auto
end

function M.setup(_99)
  state._99 = _99
  return build_providers(_99)
end

local MENTOR_PROVIDER_MAP = {
  AutoBalanceProvider = "auto",
  KiroProvider = "kiro",
  ClaudeCodeProvider = "claude-cli",
  AntigravityProvider = "antigravity",
  CodexProvider = "codex",
  GrokProvider = "grok",
}

-- Push the active global provider/model/effort to nvim-mentor for cloud-policy
-- files. Local-policy files in nvim-mentor always remain on local Ollama.
function M.sync_mentor(explicit_model)
  if explicit_model ~= nil then
    state.explicit_model = explicit_model
  end
  local ok, mentor = pcall(require, "mentor")
  if not ok or type(mentor.set_cloud_provider) ~= "function" then
    return
  end
  local _99 = state._99
  local p = _99 and _99.get_provider() or nil
  local pname = p and p._get_provider_name and p._get_provider_name() or "AutoBalanceProvider"
  local mprov = MENTOR_PROVIDER_MAP[pname] or "auto"
  local model = nil
  if state.explicit_model then
    model = state.explicit_model
  elseif _99 and mprov ~= "auto" and mprov ~= "claude-cli" then
    model = _99.get_model()
  end
  mentor.set_cloud_provider({
    provider = mprov,
    model = model,
    effort = state.effort_override,
  })
end

function M.set_effort(level)
  if level == "auto" or level == nil then
    state.effort_override = nil
  else
    state.effort_override = level
  end
  M.sync_mentor()
end

function M.get_effort()
  return state.effort_override or "auto"
end

function M.cycle_effort()
  local cur = M.get_effort()
  for i, lvl in ipairs(EFFORT_CYCLE) do
    if lvl == cur then
      local nxt = EFFORT_CYCLE[(i % #EFFORT_CYCLE) + 1]
      M.set_effort(nxt)
      return nxt
    end
  end
  M.set_effort("auto")
  return "auto"
end

function M.select_model(provider_name, on_done)
  local _99 = ensure_99()
  local meta = provider_name and state.providers[provider_name] or nil
  local provider = meta and meta.provider or _99.get_provider()
  local pname = provider._get_provider_name()

  if pname == "AutoBalanceProvider" then
    vim.notify("99: AutoBalanceProvider picks the model automatically from quota & task class", vim.log.levels.INFO)
    if on_done then
      on_done()
    end
    return
  end

  provider.fetch_models(function(models, err)
    if err or not models or #models == 0 then
      vim.notify("99: " .. (err or "no models available"), vim.log.levels.WARN)
      return
    end

    local current = _99.get_model()
    local selected = 1
    for i, m in ipairs(models) do
      if m == current then
        selected = i
        break
      end
    end

    local render
    local handle = ui.open_window({
      filetype = "ai_model_picker",
      width = 66,
      min_width = 36,
      pad_x = 18,
      height = 8,
      title = (" 99 · Model (%s) "):format(pname:gsub("Provider$", "")),
      zindex = 265,
      ns = ns,
      cursorline = true,
      wrap = false,
      on_resize = function()
        render()
      end,
    })

    local function current_index()
      if not handle.is_valid() then
        return nil
      end
      local row = api.nvim_win_get_cursor(handle.win)[1]
      if row >= 1 and row <= #models then
        return row
      end
      return nil
    end

    render = function()
      local w = handle.recompute_width()
      local lines = {}
      local marks = {}
      for i, m in ipairs(models) do
        local star = m == current and "*" or " "
        lines[#lines + 1] = (" %s %d  %s"):format(star, i, m)
        if m == current then
          marks[#marks + 1] = { row = #lines - 1, col = 1, end_col = 2, hl = "DiagnosticOk" }
        end
        marks[#marks + 1] = { row = #lines - 1, col = 3, end_col = 3 + #tostring(i), hl = "Special" }
      end
      lines[#lines + 1] = string.rep("-", w - 2)
      marks[#marks + 1] = { row = #lines - 1, col = 0, end_col = w - 2, hl = "Comment" }
      lines[#lines + 1] = " 1-9/<CR> select   q/<Esc> back"
      marks[#marks + 1] = { row = #lines - 1, col = 0, end_col = #lines[#lines], hl = "Comment" }

      handle.render(lines, marks, selected)
    end

    local function pick(idx)
      local model = idx and models[idx]
      if not model then
        return
      end
      handle.close()
      state.failed_at = {}
      _99.set_provider(provider)
      _99.set_model(model)
      M.sync_mentor(model)
      vim.notify(("AI: %s -> %s (effort: %s)"):format(pname, model, M.get_effort()), vim.log.levels.INFO)
      if on_done then
        on_done()
      end
    end

    local function step(delta)
      local idx = current_index() or selected
      selected = ((idx - 1 + delta) % #models) + 1
      render()
    end

    api.nvim_create_autocmd("CursorMoved", {
      buffer = handle.buf,
      callback = function()
        local idx = current_index()
        if idx then
          selected = idx
        end
      end,
    })

    handle.bmap("j", function()
      step(1)
    end)
    handle.bmap("<Down>", function()
      step(1)
    end)
    handle.bmap("k", function()
      step(-1)
    end)
    handle.bmap("<Up>", function()
      step(-1)
    end)
    handle.bmap("<CR>", function()
      pick(current_index())
    end)
    handle.bmap("q", handle.close)
    handle.bmap("<Esc>", handle.close)
    for i = 1, math.min(#models, 9) do
      handle.bmap(tostring(i), function()
        pick(i)
      end)
    end

    render()
  end)
end

-- Sleek floating Provider + Quota + Effort picker (<leader>ap).
function M.select_provider()
  local _99 = ensure_99()
  local current_provider = _99.get_provider()
  local current_name = current_provider and current_provider._get_provider_name() or ""

  local selected = 1
  for i, name in ipairs(state.order) do
    if name == current_name then
      selected = i
      break
    end
  end

  local quotas = {}
  local auto_preview = "checking quota..."
  local refreshing = false
  local refresh_seq = 0
  local list_start = 4

  local function update_from_report(report, err)
    refreshing = false
    if report then
      quotas = summarize_quotas(report)
      local route = M.pick_route(report)
      if route then
        auto_preview = ("%s / %s (%s)"):format(route.provider_key, route.model, route.effort)
      else
        auto_preview = "KiroProvider fallback"
      end
    else
      auto_preview = err or "KiroProvider fallback"
    end
  end

  local cached = state.cache.routine
  local cache_fresh = cached and (os.time() - cached.fetched_at) < CACHE_TTL_SEC
  if cache_fresh then
    update_from_report(cached.data, nil)
  end

  local render
  local handle = ui.open_window({
    filetype = "ai_provider_picker",
    width = 84,
    min_width = 40,
    pad_x = 6,
    height = 11,
    title = " AI · Global Provider & Quota (99 + Mentor) ",
    zindex = 260,
    ns = ns,
    cursorline = true,
    wrap = false,
    on_resize = function()
      render()
    end,
  })

  local function current_index()
    if not handle.is_valid() then
      return nil
    end
    local row = api.nvim_win_get_cursor(handle.win)[1]
    local idx = row - list_start + 1
    if idx >= 1 and idx <= #state.order then
      return idx
    end
    return nil
  end

  render = function()
    local w = handle.recompute_width()
    local lines = {}
    local marks = {}

    local function add(text, hl)
      lines[#lines + 1] = text
      if hl then
        marks[#marks + 1] = { row = #lines - 1, col = 0, end_col = #text, hl = hl }
      end
    end

    local cur_model = _99.get_model() or "auto"
    add(
      (" Active: %-20s  Model: %-16s  Effort: %s"):format(current_name:gsub("Provider$", ""), cur_model, M.get_effort()),
      "DiagnosticInfo"
    )
    add(string.rep("-", w - 2), "Comment")
    list_start = #lines + 1

    for i, name in ipairs(state.order) do
      local meta = state.providers[name]
      local is_cur = name == current_name
      local star = is_cur and "*" or " "
      local installed = vim.fn.executable(meta.cli) == 1 or (meta.key == "auto" and capacity_bin() ~= nil)
      local right
      local right_hl = "Comment"

      if meta.key == "auto" then
        right = refreshing and "probing agent-capacity..." or ("-> " .. auto_preview)
        right_hl = "DiagnosticHint"
      elseif not installed then
        right = "(cli not found)"
        right_hl = "DiagnosticWarn"
      else
        local def_m = is_cur and cur_model or meta.provider._get_default_model()
        local q = quotas[meta.key]
        if q then
          local slack = q.slack and (" %+d%%"):format(q.slack) or ""
          right = ("%-15s  %3d%% rem%s"):format(def_m, q.remaining, slack)
          right_hl = (q.failed or q.remaining <= 15) and "DiagnosticWarn" or "DiagnosticOk"
          if q.failed then
            right = right .. "  failed recently"
          end
        else
          right = def_m
        end
      end

      local left = (" %s %d  %-13s  "):format(star, i, meta.label)
      add(left .. right)
      local r = #lines - 1
      if is_cur then
        marks[#marks + 1] = { row = r, col = 1, end_col = 2, hl = "DiagnosticOk" }
      end
      marks[#marks + 1] = { row = r, col = 3, end_col = 3 + #tostring(i), hl = "Special" }
      marks[#marks + 1] = { row = r, col = #left, end_col = #left + #right, hl = right_hl }
    end

    add(string.rep("-", w - 2), "Comment")
    add(" 1-6/<CR> pick  m model  e effort  r refresh  q/<Esc> close", "Comment")

    handle.render(lines, marks, list_start + selected - 1)
  end

  local function choose(idx)
    local name = idx and state.order[idx]
    local meta = name and state.providers[name]
    if not meta then
      return
    end
    handle.close()
    state.explicit_model = nil
    state.failed_at = {}
    _99.set_provider(meta.provider)
    M.sync_mentor()
    vim.notify(
      ("AI: Provider -> %s (model: %s, effort: %s; local files stay on Ollama)"):format(
        name,
        _99.get_model(),
        M.get_effort()
      ),
      vim.log.levels.INFO
    )
  end

  local function refresh(force)
    refresh_seq = refresh_seq + 1
    local my_seq = refresh_seq
    refreshing = true
    render()
    M.fetch_capacity("routine", { force = force }, function(report, err)
      if my_seq ~= refresh_seq or not handle.is_valid() then
        return
      end
      update_from_report(report, err)
      render()
    end)
  end

  local function step(delta)
    local idx = current_index() or selected
    selected = ((idx - 1 + delta) % #state.order) + 1
    render()
  end

  api.nvim_create_autocmd("CursorMoved", {
    buffer = handle.buf,
    callback = function()
      local idx = current_index()
      if idx then
        selected = idx
      end
    end,
  })

  handle.bmap("j", function()
    step(1)
  end)
  handle.bmap("<Down>", function()
    step(1)
  end)
  handle.bmap("k", function()
    step(-1)
  end)
  handle.bmap("<Up>", function()
    step(-1)
  end)
  handle.bmap("<CR>", function()
    choose(current_index())
  end)
  handle.bmap("e", function()
    M.cycle_effort()
    render()
  end)
  handle.bmap("m", function()
    local idx = current_index()
    if not idx then
      return
    end
    local name = state.order[idx]
    handle.close()
    M.select_model(name)
  end)
  handle.bmap("r", function()
    refresh(true)
  end)
  handle.bmap("q", handle.close)
  handle.bmap("<Esc>", handle.close)

  for i = 1, math.min(#state.order, 9) do
    handle.bmap(tostring(i), function()
      choose(i)
    end)
  end

  render()
  if not cache_fresh then
    refresh(false)
  end
end

function M._state()
  return state
end

return M
