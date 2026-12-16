-- Multi-provider registry, quota-aware AutoBalanceProvider (backed by
-- ~/.local/bin/agent-capacity), and interactive provider/model/effort picker
-- for ThePrimeagen/99.
local api = vim.api

local M = {}

local ns = api.nvim_create_namespace("ai_providers_ui")

local CACHE_TTL_SEC = 600 -- 10 minutes, per ~/.agents/DELEGATION.md
local AGENT_CAPACITY = vim.fn.expand("~/.local/bin/agent-capacity")
local EFFORT_CYCLE = { "auto", "low", "medium", "high" }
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
  cache = {}, -- [task] = { fetched_at = epoch_s, data = decoded_json }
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
-- Returns { provider_key, model, effort, service_tier, remaining, slack, fallback }
function M.pick_route(report, exec_fn)
  exec_fn = exec_fn or vim.fn.executable
  local routing = type(report) == "table" and report.routing or nil
  if type(routing) ~= "table" then
    return nil
  end
  local reserve = routing.reserve_percent or 15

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

  if candidate_usable(routing.preferred_unverified, reserve, exec_fn) then
    return to_route(routing.preferred_unverified)
  end
  if candidate_usable(routing.recommended, reserve, exec_fn) then
    return to_route(routing.recommended)
  end
  for _, cand in ipairs(routing.candidates or {}) do
    if candidate_usable(cand, reserve, exec_fn) then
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
        local seen, models = {}, {}
        for line in (obj.stdout or ""):gmatch("[^\n]+") do
          local id = line:match("^(%S+)")
          if id then
            local base = id:gsub("%-%a+$", "")
            if base ~= "" and not seen[base] then
              seen[base] = true
              models[#models + 1] = base
            end
          end
        end
        if #models == 0 then
          models = { "gemini-4-neon", "claude-opus-5-5", "claude-sonnet-5-5" }
        end
        cb(models, nil)
      end)
    )
  end

  -- 5. GrokProvider (Grok Build CLI - Grok models only per DELEGATION.md)
  local Grok = setmetatable({}, { __index = Base })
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
      context.model,
      "--reasoning-effort",
      effective_effort(context, "high"),
      "-p",
      query,
    }
  end
  function Grok.fetch_models(cb)
    cb({ "grok-4.7" }, nil)
  end

  local by_capacity_key = {
    claude = Claude,
    codex = Codex,
    antigravity = Antigravity,
    grok = Grok,
  }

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
    local task = OP_TO_TASK[context.operation] or "routine"

    M.fetch_capacity(task, {}, function(report, err)
      if context:is_cancelled() then
        observer.on_complete("cancelled", "")
        return
      end

      local route = report and M.pick_route(report) or nil
      local target_provider, target_model, target_effort, target_tier, note

      if route and by_capacity_key[route.provider_key] then
        target_provider = by_capacity_key[route.provider_key]
        target_model = route.model
        target_effort = state.effort_override or route.effort
        target_tier = route.service_tier
        local slack_str = type(route.slack) == "number" and (", slack %+d%%"):format(math.floor(route.slack + 0.5))
          or ""
        note = ("99 auto (%s) -> %s / %s [effort: %s, %d%% rem%s]"):format(
          task,
          route.provider_key,
          target_model,
          target_effort,
          math.floor((route.remaining or 0) + 0.5),
          slack_str
        )
        state.last_route = {
          task = task,
          provider = route.provider_key,
          model = target_model,
          effort = target_effort,
          remaining = route.remaining,
          slack = route.slack,
          fallback = false,
          at = os.time(),
        }
      else
        target_provider = Kiro
        target_model = Kiro._get_default_model()
        target_effort = state.effort_override or "medium"
        local why = err or "all subscription pools below reserve"
        note = ("99 auto (%s) -> KiroProvider / %s [fallback: %s]"):format(task, target_model, why)
        state.last_route = {
          task = task,
          provider = "kiro",
          model = target_model,
          effort = target_effort,
          fallback = true,
          at = os.time(),
        }
      end

      vim.notify(note, vim.log.levels.INFO)
      context.model = target_model
      context._effort = target_effort
      context._service_tier = target_tier

      local delegated = vim.tbl_extend("force", observer, {
        on_start = function() end,
        on_complete = function(status, res)
          if status == "failed" then
            -- Force fresh quota probe next time after a failure or limit hit.
            state.cache[task] = nil
          end
          observer.on_complete(status, res)
        end,
      })

      target_provider:make_request(query, context, delegated)
    end)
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
  local ok, mentor = pcall(require, "mentor")
  if not ok or type(mentor.set_cloud_provider) ~= "function" then
    return
  end
  local _99 = state._99 or require("99")
  local p = _99.get_provider()
  local pname = p and p._get_provider_name and p._get_provider_name() or "AutoBalanceProvider"
  local mprov = MENTOR_PROVIDER_MAP[pname] or "auto"
  local model = nil
  if explicit_model then
    model = explicit_model
  elseif mprov ~= "auto" and mprov ~= "claude-cli" then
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
  local _99 = state._99 or require("99")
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
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].buftype = "nofile"
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].swapfile = false
    vim.bo[buf].filetype = "ai_model_picker"

    local cols, total_lines = vim.o.columns, vim.o.lines
    local width = math.min(math.max(cols - 18, 44), 66)
    local selected = 1
    for i, m in ipairs(models) do
      if m == current then
        selected = i
        break
      end
    end

    local win
    local function render()
      if not (win and api.nvim_win_is_valid(win)) then
        return
      end
      local lines = {}
      local marks = {}
      for i, m in ipairs(models) do
        local star = m == current and "*" or " "
        local text = (" %s %d  %s"):format(star, i, m)
        lines[#lines + 1] = text
        if m == current then
          marks[#marks + 1] = { row = #lines - 1, col = 1, end_col = 2, hl = "DiagnosticOk" }
        end
        marks[#marks + 1] = { row = #lines - 1, col = 3, end_col = 3 + #tostring(i), hl = "Special" }
      end
      lines[#lines + 1] = string.rep("-", width - 2)
      marks[#marks + 1] = { row = #lines - 1, col = 0, end_col = width - 2, hl = "Comment" }
      lines[#lines + 1] = " 1-9/<CR> select   q/<Esc> back"
      marks[#marks + 1] = { row = #lines - 1, col = 0, end_col = #lines[#lines], hl = "Comment" }

      local height = math.min(#lines, math.max(total_lines - 6, 6))
      api.nvim_win_set_config(win, {
        relative = "editor",
        width = width,
        height = height,
        row = math.max(math.floor((total_lines - height) / 2) - 1, 1),
        col = math.max(math.floor((cols - width) / 2), 1),
      })
      vim.bo[buf].modifiable = true
      api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      vim.bo[buf].modifiable = false
      api.nvim_buf_clear_namespace(buf, ns, 0, -1)
      for _, mk in ipairs(marks) do
        pcall(api.nvim_buf_set_extmark, buf, ns, mk.row, mk.col, { end_col = mk.end_col, hl_group = mk.hl })
      end
      pcall(api.nvim_win_set_cursor, win, { selected, 0 })
    end

    win = api.nvim_open_win(buf, true, {
      relative = "editor",
      width = width,
      height = 8,
      row = math.max(math.floor((total_lines - 8) / 2) - 1, 1),
      col = math.max(math.floor((cols - width) / 2), 1),
      style = "minimal",
      border = "rounded",
      title = (" 99 · Model (%s) "):format(pname:gsub("Provider$", "")),
      title_pos = "center",
      zindex = 265,
    })
    vim.wo[win].cursorline = true

    local function close()
      if api.nvim_win_is_valid(win) then
        pcall(api.nvim_win_close, win, true)
      end
    end

    local function pick(idx)
      local model = models[idx]
      if not model then
        return
      end
      close()
      _99.set_provider(provider)
      _99.set_model(model)
      M.sync_mentor(model)
      vim.notify(("AI: %s -> %s (effort: %s)"):format(pname, model, M.get_effort()), vim.log.levels.INFO)
      if on_done then
        on_done()
      end
    end

    local function bmap(lhs, fn)
      vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, nowait = true })
    end

    bmap("j", function()
      selected = (selected % #models) + 1
      render()
    end)
    bmap("<Down>", function()
      selected = (selected % #models) + 1
      render()
    end)
    bmap("k", function()
      selected = ((selected - 2) % #models) + 1
      render()
    end)
    bmap("<Up>", function()
      selected = ((selected - 2) % #models) + 1
      render()
    end)
    bmap("<CR>", function()
      pick(selected)
    end)
    bmap("q", close)
    bmap("<Esc>", close)
    for i = 1, math.min(#models, 9) do
      bmap(tostring(i), function()
        pick(i)
      end)
    end

    render()
  end)
end

-- Sleek floating Provider + Quota + Effort picker (<leader>ap).
function M.select_provider()
  local _99 = state._99 or require("99")
  local current_provider = _99.get_provider()
  local current_name = current_provider and current_provider._get_provider_name() or ""

  local cols, total_lines = vim.o.columns, vim.o.lines
  local width = math.min(math.max(cols - 6, 64), 84)

  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "ai_provider_picker"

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
  local list_start = 4
  local win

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
  if cached then
    update_from_report(cached.data, nil)
  end

  local function render()
    if not (win and api.nvim_win_is_valid(win)) then
      return
    end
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
    add(string.rep("-", width - 2), "Comment")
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
          right_hl = q.remaining <= 15 and "DiagnosticWarn" or "DiagnosticOk"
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

    add(string.rep("-", width - 2), "Comment")
    add(" 1-6/<CR> pick  m model  e effort  r refresh  q/<Esc> close", "Comment")

    local height = math.min(#lines, math.max(total_lines - 6, 8))
    api.nvim_win_set_config(win, {
      relative = "editor",
      width = width,
      height = height,
      row = math.max(math.floor((total_lines - height) / 2) - 1, 1),
      col = math.max(math.floor((cols - width) / 2), 1),
    })

    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false

    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for _, mk in ipairs(marks) do
      pcall(api.nvim_buf_set_extmark, buf, ns, mk.row, mk.col, { end_col = mk.end_col, hl_group = mk.hl })
    end
    pcall(api.nvim_win_set_cursor, win, { list_start + selected - 1, 0 })
  end

  win = api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = 11,
    row = math.max(math.floor((total_lines - 11) / 2) - 1, 1),
    col = math.max(math.floor((cols - width) / 2), 1),
    style = "minimal",
    border = "rounded",
    title = " AI · Global Provider & Quota (99 + Mentor) ",
    title_pos = "center",
    zindex = 260,
  })
  vim.wo[win].cursorline = true
  vim.wo[win].wrap = false

  local function close()
    if api.nvim_win_is_valid(win) then
      pcall(api.nvim_win_close, win, true)
    end
  end

  local function choose(idx)
    local name = state.order[idx]
    local meta = name and state.providers[name]
    if not meta then
      return
    end
    close()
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
    refreshing = true
    render()
    M.fetch_capacity("routine", { force = force }, function(report, err)
      update_from_report(report, err)
      render()
    end)
  end

  local function bmap(lhs, fn)
    vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, nowait = true })
  end

  local function step(delta)
    selected = ((selected - 1 + delta) % #state.order) + 1
    render()
  end

  bmap("j", function()
    step(1)
  end)
  bmap("<Down>", function()
    step(1)
  end)
  bmap("k", function()
    step(-1)
  end)
  bmap("<Up>", function()
    step(-1)
  end)
  bmap("<CR>", function()
    choose(selected)
  end)
  bmap("e", function()
    M.cycle_effort()
    render()
  end)
  bmap("m", function()
    local name = state.order[selected]
    close()
    M.select_model(name)
  end)
  bmap("r", function()
    refresh(true)
  end)
  bmap("q", close)
  bmap("<Esc>", close)

  for i = 1, math.min(#state.order, 9) do
    bmap(tostring(i), function()
      choose(i)
    end)
  end

  render()
  if not cached then
    refresh(false)
  end
end

function M._state()
  return state
end

return M
