# CLI workers

Read `~/.agents/DELEGATION.md` first.
Inside T3 Code follow the host's dispatch rules and the policy's T3 provider table.
These shell recipes apply outside T3.
Check installed `--help` when a recipe no longer matches the client.
Use argument arrays, prompt files or stdin to keep prompt text out of shell code.

Give every worker the marker `DELEGATED_WORKER: complete only this bounded task; do not spawn other agents.` Run from the task's intended directory and provide an explicit output contract.
Set a finite timeout with the calling tool or a process wrapper; collect the exit status and final result before claiming completion.

## Codex

Read capacity without starting a model turn:

```sh
~/.local/bin/agent-capacity --provider codex --json
```

Example read-only worker, with the brief already saved at `work/worker-brief.txt`:

```sh
AGENT_DELEGATION_DEPTH=1 codex exec \
  --model gpt-6-luna \
  -c 'model_reasoning_effort="low"' \
  -c 'service_tier="default"' \
  --sandbox read-only --ephemeral \
  --output-last-message work/worker-result.txt \
  - < work/worker-brief.txt
```

Choose `--task webgl` for interactive Three.js work and `--task 3d` for authored assets.
When Codex wins, use the live Astra ID (currently `gpt-6.3-astra`).
Use medium effort by default and high for demanding visual work when supported and capacity allows.
Add `--skip-git-repo-check` only for an intentional task outside a repository.
For authorized edits, use `--sandbox workspace-write` from the assigned worktree; inspect inherited hooks before dispatch.
If noninteractive approval is required, let the worker report the blocked action for the parent to handle.
Never add a bypass flag.

The helper's Codex protocol is `initialize`, `initialized`, `account/rateLimits/read`, and `model/list` over `codex app-server` stdio.
It does not start Codex threads or model turns.
Limits are shared with other usage of the account; model listing is a catalog, not proof of entitlement.
On Windows the helper reads that stdio stream from a thread, because `select()` cannot wait on pipes.

## Grok Build

Run `agent-capacity --provider grok --json --task tiny`.
The probe prefers `grok` and can use the migrated `cursor-agent` link if needed.
The old provider spelling `--provider cursor` is an input alias only.
Schema 3 always reports `grok`.
Check `grok --help` and `grok inspect` for current features and inherited instructions.

The probe uses advertised `about --json`, `models` and `usage --json` commands without starting a turn.
It reports the signed-in plan's used percentage, reset and period under `grok_models`.
An incomplete reply, a missing reset or an API key, proxy or auth-provider override cannot qualify a route.
Pay-as-you-go settings never add included capacity.
The helper filters the catalog to bare, versioned Grok IDs.
Only the newest is eligible, even if the CLI offers Claude, OpenAI or other paid models.
Never substitute Auto, default or a third-party ID.

Example read-only job with the currently advertised model and a brief beginning with the worker marker:

```sh
AGENT_DELEGATION_DEPTH=1 grok --permission-mode plan --sandbox read-only \
  --no-subagents -m grok-4.7 --reasoning-effort high --output-format json \
  --prompt-file work/worker-brief.txt > work/worker-result.json
```

Use normal speed where selectable.
The current CLI exposes effort separately and advertises no Fast switch.
Plan mode alone may allow shell writes.
For authorized edits use normal permissions and `--sandbox workspace` in the assigned worktree.
Respect folder trust and approval prompts.
Do not enable paid overages or bypass permissions.

Grok Build reads `~/.cursor/rules` for compatibility.
The managed `~/.grok/config.toml` seeds `compat.claude.agents = false` to avoid loading the shared guidelines twice.
Leave Claude's MCP entries, hooks and skills enabled for Open Brain and the capacity line.

## Antigravity

Antigravity's CLI is `agy`.
It prints its help on stderr, so a probe that reads only stdout sees nothing.
`agy models` lists one id per effort (`gemini-4-neon-medium`, `claude-opus-5-5-medium`) as tab-separated id and label rows; `--model` also accepts the base id with `--effort`, verified with a real request on 2026-12-09.

For read-only work, run from the task's directory:

```sh
AGENT_DELEGATION_DEPTH=1 agy --model gemini-4-neon --effort medium \
  --mode plan --sandbox --output-format json --print-timeout 600s \
  -p "$(cat work/worker-brief.txt)" < /dev/null > work/worker-result.json
```

`-p` takes the prompt as its value: put it last, or a flag that follows it becomes the prompt.
The JSON reply carries `status`, `response`, `num_turns` and token counts.
Plan mode blocked both a file-edit tool and a shell write in a 2026-12-09 check; `--sandbox` adds terminal restrictions on top.
For authorized edits, use `--mode accept-edits` with `--sandbox` in the assigned worktree; a headless file edit worked that way on 2026-12-09.
Never add `--dangerously-skip-permissions`.

`agy` reads `~/.gemini/GEMINI.md` as its global rules, rendered from chezmoi with the shared hint and guidelines like the other clients.
It cuts a rule file off past 24 KB without warning, which a template test guards.

Quota comes from `agy usage --json` with no model turn (`num_turns` is 0).
It reports two groups, each with a weekly and a five-hour window: Gemini Models (Neon, Carbon, Hydrogen, the Orchestrators) and "Claude and GPT models" (Claude Opus and Sonnet).
`remaining_fraction` is the remaining share, consumed in proportion to token cost, so lower effort lasts longer.
A window not yet used has no `reset_time`; the helper treats it as starting now.
A reply whose `status` is not `SUCCESS` leaves sign-in and quota unknown.
`agy` has no status command, so a successful usage reply is the sign-in evidence, for the account the CLI uses.

## Claude

Check `claude auth status --json` and `claude --help`.
Select a model accepted by the installed client and account; aliases and availability change.

For a pure text transformation, `claude --print --model '<verified model>' --effort low --tools '' --strict-mcp-config --mcp-config '{"mcpServers":{}}' --no-session-persistence --output-format json` can read the brief from stdin.
The tool flags disable built-in and MCP tools for that text-only job.
For work requiring tools, grant only the tools and directories needed under the current permission policy.
Use `--permission-prompts none` for headless runs only when unsupported approval requests should fail back to the parent.
It does not grant approval.

For machine-checked output, add `--json-schema '<schema>'` and inspect `structured_output` in the response envelope.
Choose an alias accepted by the installed client and inspect the returned model identity.
An alias is not a promise of a particular model generation.

The helper checks CLI authentication separately and reads Claude quota from two local sources without a model prompt.
Claude Code rewrites its native account-bound usage cache only when `/usage` opens, on a once-a-day check, or on an SDK `get_usage` request (observed in 2.1.323), so that cache is usually hours old.
The Claude Code statusline receives the five-hour and seven-day windows from every API response, so the managed `statusLine` runs `agent-capacity --record-claude-statusline`, which prints nothing and records them in `~/.cache/agent-capacity/claude-statusline.json` with a one-way account tag.
It uses the transcript's last write as the observation time, and a write never replaces a newer observation.
A newer record overrides the cache's shared windows; model-scoped windows such as Fable's exist only in the native cache and keep its staleness.
Both sources must match the signed-in CLI account and be no older than ten minutes; anything older or absent is reported as stale or unknown and is not refreshed here.
The statusline is seeded only when none is configured; a custom statusline should call the record command too, or Claude quota falls back to the native cache.
Unknown quota does not block a bounded worker request through a working authenticated client.
Never guess that an unverified `/usage` prompt will stay local.
`--max-budget-usd` is not a subscription-allowance guard.

Use the minimum remaining allowance across the common session/week and applicable model-specific limits. The server's `is_active` flag chooses a headline display; it does not remove other applicable constraints. The native CLI does not advertise a machine-readable model catalog, so the helper exposes Claude aliases as manual choices whose availability must be checked separately.

## Routing and another machine

Follow the task table in [the delegation policy](DELEGATION.md#choose-the-worker).
A partial result intentionally exits zero, so inspect JSON status fields and observation times.
Respect server retry delays after a quota error.
When a worker exits with a provider error, follow [the fallback rule](DELEGATION.md#when-a-provider-fails).
For a saved error log, `agent-capacity --record-failure grok/grok-4.7 --failure-reason auto < work/worker-error.txt` classifies the text without storing it.

Chezmoi manages `~/.local/bin/agent-capacity`, its standard-library modules under `~/.local/lib/agent_capacity/`, both shared delegation documents, and the existing native instruction pointers.
Deploy the helper and modules together.
Paths resolve from the installed location and the current user's home.
Python 3 and the chosen provider CLI must be available on PATH.
The managed zsh setup adds `~/.local/bin`, or invoke its full path.
On Windows, PowerShell runs `agent-capacity.cmd` from that directory, which calls `python`.
Git Bash runs the extensionless script when `python3` is on PATH.
macOS is live-tested.
Windows and Linux have not been live-tested with this Grok Build setup.

Sign in to each provider locally on each machine.
Credentials, trust decisions and usage snapshots stay local.
The helper keeps two persistent files under `~/.cache/agent-capacity/`: the Claude statusline record and `route-failures.json`, which holds the provider, model, reason and expiry of recent failures.

## Tool upkeep and shared instructions

Run `agent-tools-update` to inspect the update plan and `agent-tools-update --apply` to execute it from a host with package-install and network access.
The updater supports macOS and Linux, follows active npm, Homebrew, or native CLI ownership, and resolves current releases at execution time.
On Windows it reports an explicit manual update requirement rather than guessing ownership of npm command shims.
It reports failed or unsupported updates instead of treating an installed binary as current.
A zero updater exit only means the observed update commands exited zero; inspect native output for declined or skipped updates, and verify versions independently, before claiming a tool is current.
The chezmoi apply scripts still install missing prerequisites; they do not upgrade existing binaries on every dotfile apply.
Bundled AXI skills follow their npm package updates.
Custom shared skills and delegation policy remain in chezmoi instead of being overwritten by a blanket skills update.

The compact delegation hint has one source, `.chezmoitemplates/delegation-hint.md` in chezmoi.
Native global instruction files render the same text near their beginning for Codex, Claude Code, Grok Build, Antigravity and Kiro.
The general guidelines, Open Brain rules, coding rules, and workflow have one source too, the `guidelines*.md` partials beside it, rendered into the same clients.
Capacity hooks add live status; the standing instruction is present even if a quota probe fails.
Keep worker recursion suppression in both the shared hint and the capacity hook.
