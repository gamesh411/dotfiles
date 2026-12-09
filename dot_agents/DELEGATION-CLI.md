# CLI workers

Read `~/.agents/DELEGATION.md` first. These recipes are for hosts without a native cross-provider dispatcher; inside T3 Code use `delegate_task` instead. Check installed `--help` when a recipe no longer matches the client. Use an argument array through a process API, or quote shell arguments. Put long prompts in files or stdin; never interpolate prompt text into shell code.

Give every worker the marker `DELEGATED_WORKER: complete only this bounded task; do not spawn other agents.` Run from the task's intended directory and provide an explicit output contract. Set a finite timeout with the calling tool or a process wrapper; collect the exit status and final result before claiming completion.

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

Use an available Terra or Sol identifier when the task warrants it. Add `--skip-git-repo-check` only for an intentional task outside a repository. For authorized edits, use `--sandbox workspace-write` from the assigned worktree; inspect inherited hooks before dispatch. If noninteractive approval is required, let the worker report the blocked action for the parent to handle. Never add a bypass flag.

The helper's Codex protocol is `initialize`, `initialized`, `account/rateLimits/read`, and `model/list` over `codex app-server` stdio.
It does not start Codex threads or model turns.
Limits are shared with other usage of the account; model listing is a catalog, not proof of entitlement.
On Windows the helper reads that stdio stream from a thread, because `select()` cannot wait on pipes.

## Cursor

The Cursor CLI became Grok Build on 2026-12-05: `cursor-agent` now runs `~/.grok/bin/agent-host`, keeps its state in `~/.grok`, and asks for a new sign-in after the switch (`cursor-agent login`).
Check `cursor-agent --help`, `cursor-agent about --json`, and `cursor-agent models`.
`agent-capacity` runs only commands the help lists, so it reads the sign-in state from `about --json`; the hidden `status` command still answers but may not last.
`cursor-agent inspect` shows, without a model request, which instruction files, skills, MCP servers and hooks a directory gets.

For read-only work, use `cursor-agent -p --permission-mode plan --sandbox read-only -m '<verified model identifier>' --reasoning-effort high --output-format json` with the brief passed as one argument through a process API.
Plan mode alone blocks the edit tools but not a shell command that writes; the `read-only` sandbox profile is what keeps the project files untouched.
Use the newest `grok-<version>` in the live model list, which `agent-capacity` recommends; a real request verified `grok-4.7` at high effort on 2026-12-05.
For authorized edits, use the client's normal permission mode in the assigned worktree with `--sandbox workspace` and the host's permission constraints.
Do not use `--always-approve`, `bypassPermissions` or another unattended approval override to fix a blocked run.
Folder trust lives in `~/.grok/trusted_folders.toml`; how a headless run behaves in an untrusted folder, and whether `-m` changes the interactive default, have not been checked.

Grok Build reads Claude Code's and Cursor's files side by side: `~/.claude/CLAUDE.md` as well as `~/.cursor/rules`, both skill folders, both MCP configs and Claude's hooks.
The managed `~/.grok/config.toml` turns off `compat.claude.agents` so the guidelines load once, from the Cursor rules.
Claude's MCP entries stay on: with them off, Open Brain is dropped instead of falling back to the Cursor entry of the same name.
Claude's session hooks run too, so a Grok Build session gets the capacity line and Open Brain recall; its session-end miner finds no Claude transcript and skips.

Quota comes from `cursor-agent usage --json`: one used percentage for the whole plan with its reset time, for the account the CLI is signed in to.
The separate Cursor Models and Other Models pools are no longer reported.
A reply with `partialFailure` set, or any status but `ok`, leaves the quota unknown.
So does an API key, proxy or auth-provider override in the environment (`XAI_API_KEY`, `GROK_CLI_CHAT_PROXY_BASE_URL`, `GROK_MODELS_BASE_URL`, `GROK_AUTH_PROVIDER_COMMAND`): the plan figure says nothing about a run those send elsewhere.

### Older Cursor CLI

A `cursor-agent` whose help still lists `status` is probed the way it was before the switch, and the notes below apply to it alone.

Check `cursor-agent status --format json` and `cursor-agent models`. A successful status alone is insufficient if model discovery fails. `agent-capacity` reports the contradiction instead of assuming readiness.

For read-only work, use `cursor-agent --print --mode ask --sandbox enabled --model '<verified model identifier>' --output-format json` with the brief passed as one argument through a process API. Use the newest Grok `-high-fast` identifier in the live model list, which `agent-capacity` recommends; a real request verified `grok-4.7-high-fast` on 2026-11-23. Pass it exactly as listed. For authorized edits, use the client's normal mode in the assigned worktree with sandboxing enabled and the host's permission constraints. Do not use `--force` or unattended approval overrides to fix a blocked run.

Workspace trust is separate from login and command permissions.
When Cursor reports `Workspace Trust Required`, add `--trust`: the user gave standing approval on 2026-10-22 to trust the directory a delegated task runs in.
This flag persists trust for every effective workspace directory, including additional roots; restrict the invocation to the task's own directory.
It does not replace `--sandbox enabled` or grant permission for commands.
`--model` also persists as the interactive default model in `~/.cursor/cli-config.json`, so every worker run changes the user's Cursor selection.
Run `chezmoi apply ~/.cursor/cli-config.json` after a batch to restore the tracked choice.

The helper reads the first-party `/api/usage-summary` endpoint with the native Cursor session; no model prompt, browser-cookie extraction, or token refresh is used. It keeps the server-reported Cursor Models and Other Models percentages separate. Aggregate monetary fields do not reconstruct either pool. The Grok Fast family uses the Cursor Models pool; model identifiers come from the live catalog, and routing qualifies only the newest version at high-fast. Auto and Router can consume either pool and receive no automatic recommendation. The endpoint is internal and may change; a missing field stays unknown.

A fresh CLI status is matched in memory to the native session before its allowance can guide a CLI worker.
Mismatched accounts stop the request; unverifiable matches remain display-only.
On macOS the CLI stores its token in the login Keychain item `cursor-access-token`, which the adapter reads silently with `/usr/bin/security` before falling back to the Cursor app.
Newer Cursor app builds encrypt `cursorAuth/accessToken`, which reports `native_session_encrypted` rather than a usable session.
The Keychain path was live-checked on 2026-11-20 and matched the CLI account.
Native Linux session files are supported.
On Windows the helper reads `%APPDATA%\Cursor\auth.json` first.
A signed-in desktop install also stores `cursorAuth/accessToken` in `%APPDATA%\Cursor\User\globalStorage\state.vscdb`, which is the fallback when that auth file is absent.
The auth-file path was live-checked on 2026-10-14 and matched the CLI account.
An API-key or alternate endpoint override is not treated as included personal quota.
HTTP 429 reports a retry delay when available; wait for that delay instead of repeatedly probing.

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

Check `claude auth status --json` and `claude --help`. Select a model accepted by the installed client and account; aliases and availability change.

For a pure text transformation, `claude --print --model '<verified model>' --effort low --tools '' --strict-mcp-config --mcp-config '{"mcpServers":{}}' --no-session-persistence --output-format json` can read the brief from stdin. The tool flags disable built-in and MCP tools for that text-only job. For work requiring tools, grant only the tools and directories needed under the current permission policy. Use `--permission-prompts none` for headless runs only when unsupported approval requests should fail back to the parent. It does not grant approval.

For machine-checked output, add `--json-schema '<schema>'` and inspect `structured_output` in the response envelope.
Choose an alias accepted by the installed client and inspect the returned model identity.
An alias is not a promise of a particular model generation.

Claude quota comes from two local sources, and the helper never launches the CLI, sends a control request, or sends a model prompt for quota.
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

For quota-based advice, use `~/.local/bin/agent-capacity --json --task routine` (or `tiny` / `substantial` / `review` / `research` / `computer_use` / `aesthetic` / `writing` / `performance`). Inspect `routing.recommended`, candidate reasons, and the observation timestamp. Advice never starts a worker. `--reserve-percent 15` is the default local reserve and can be adjusted for the batch. A partial result intentionally exits zero; JSON status fields determine readiness. Reuse fresh output for up to ten minutes; refresh after substantial work or a quota error, respecting server retry delays.

Chezmoi manages `~/.local/bin/agent-capacity`, its standard-library modules under `~/.local/lib/agent_capacity/`, both shared delegation documents, and the existing native instruction pointers.
Deploy the helper and modules together.
Paths resolve from the installed location and the current user's home.
Python 3 and the chosen provider CLI must be available on PATH.
The managed zsh setup adds `~/.local/bin`, or invoke its full path.
On Windows, PowerShell runs `agent-capacity.cmd` from that directory, which calls `python`.
Git Bash runs the extensionless script when `python3` is on PATH.
macOS is live-tested.
Linux paths are implemented but not live-tested.
Windows was live-tested on 2026-10-14 for Codex app-server and Cursor usage without a model turn.

Sign in to each provider locally on each machine. Credentials, usage snapshots, trust decisions, and native runtime caches stay on that machine; this helper adds no credentials to chezmoi, and its only persistent file is the local Claude statusline record. Cursor workspace trust remains a separate decision for the intended directory. Updating chezmoi source locally does not publish it to the Git remote.

## Sources checked 2026-10-13

- Installed Codex, Cursor Agent, and Claude Code help and read-only probes.
- [Codex app-server](https://learn.chatgpt.com/docs/app-server), [models](https://learn.chatgpt.com/docs/models), and [speed](https://learn.chatgpt.com/docs/agent-configuration/speed).
- [Claude statusline quota fields](https://code.claude.com/docs/en/statusline), [Claude model configuration](https://code.claude.com/docs/en/model-config), [Cursor headless mode](https://prod.cursor.com/docs/cli/headless), and [Cursor usage pools](https://prod.cursor.com/help/models-and-usage/usage-limits).
- [CodexBar Cursor provider](https://github.com/steipete/CodexBar/blob/main/docs/cursor.md) and its native-session usage implementation; checked against the installed client and live server response.
- Provider-specific quota limitations are also returned by `agent-capacity`. Refresh this reference when client capabilities change.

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
Native global instruction files render the same text near their beginning for Codex, Claude Code, Cursor, and Kiro.
The general guidelines, Open Brain rules, coding rules, and workflow have one source too, the `guidelines*.md` partials beside it, rendered into the same four clients.
Capacity hooks add live status; the standing instruction is present even if a quota probe fails.
Keep worker recursion suppression in both the shared hint and the capacity hook.
