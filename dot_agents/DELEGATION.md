# Delegation

The user authorizes native subagents and installed Codex, Claude, Grok Build and Antigravity workers for bounded parts of the current task.
Keep the chosen lead, design, architecture, ambiguous decisions and final acceptance with the lead.
Batch small jobs and use deterministic tools for explicit transformations.
A direct tool call usually suffices for one lookup.

## Choose the worker

Use fresh quota context supplied by T3 Code for the same environment and subscription when available.
Check each session and weekly window, remaining share and reset, keeping Antigravity Gemini and Claude/GPT separate.
Use the session capacity line or run `~/.local/bin/agent-capacity --json --task routine` with the appropriate class below.
The helper probes local providers without inference and shows all reported windows in `--brief`, even when the model catalog is missing.
Reset times are UTC and an unstarted window has no announced reset.
Treat reset credits as informational only.
Reuse a fresh result for up to ten minutes per batch.
Refresh after substantial use, a reset or a limit error.
For missing or conflicting data, probe that provider and compare observation times, account, environment and pool.
Keep any unresolved restriction and never apply a local probe to a different machine's account.
To inspect one subscription add `--provider codex`, `claude`, `grok` or `antigravity`.
The helper never starts a worker.

Read `routing.recommended`, the ordered `candidates` and their `reasons`.
Check a higher-ranked `preferred_unverified` manually before using it.
For example, Claude's CLI lacks a model catalog, so check the alias against the host's actual models.
If nothing qualifies automatically, a bounded job may use an authorized route with unknown capacity.
Report the uncertainty and stay within the task and subscription restrictions below.
A catalog listing alone cannot establish entitlement.

Each row lists quality tiers in order.
Commas join peers and arrows separate tiers.
Astra means GPT-6.3 Astra or newer in Codex.
Opus and Sonnet each have two routes, native Claude and Antigravity's separate third-party pool.

| Class | Typical work | Quality tiers |
| --- | --- | --- |
| `tiny` | Lookup, extraction, classification, narrow checks, repetitive edits | Luna, Terra, Grok, Astra → Haiku |
| `routine` | Code with explicit requirements | Astra, Neon, Opus, Fable → Terra → Luna → Grok, Haiku → Sonnet |
| `substantial` | Larger implementation or multi-step debugging | Astra, Neon, Opus, Fable → Sol → Sonnet |
| `review` | Review and QA | Astra, Sol, Neon → Opus → Sonnet |
| `research` | Sources, facts and comparisons | Astra, Sol, Neon → Terra → Grok, Haiku |
| `computer_use` | Desktop or browser operation, Codex only | Astra, Sol → Terra |
| `aesthetic` | Original UI, marketing sites, visual polish | Astra, Opus, Fable → Neon → older Astra |
| `reference` | Screenshot-to-code and matching a supplied design | Opus, Neon → Astra, Fable |
| `webgl` | Three.js scenes, browser 3D, shaders and interaction | Astra, Fable → Neon, Opus → older Astra |
| `3d` | Geometry, authored assets, rigging, Blender and offline renders | Astra, Opus → Fable → older Astra |
| `writing` | Clear explanations and prose from the lead's facts and outline | Astra, Neon → Opus, Fable → Sonnet |
| `performance` | Optimization against a reproducible baseline | Astra, Neon → Opus, Fable → Sol → Sonnet |

Astra and Neon are both strong at making complex work understandable.
Use [visual-prototyping](skills/visual-prototyping/SKILL.md) for visual work.
Check the live version and tool access for each family, especially image input and generation.
These tiers reflect user experience and task-specific evidence from [web design](https://arena.ai/leaderboard/code/webdev/frontend), [reference matching](https://intelligence.ai/leaderboard/code/image-to-webapp) and [interactive 3D](https://artificialanalysis.ai/methodology/aa-3d).
Treat them as preferences and re-evaluate against accepted work as model versions change.
For performance, remeasure the worker's before and after results.
For writing and visual work, the lead owns the message and direction.

**Grok Build covers Grok models only.**
The current plan excludes Claude Opus and OpenAI models even when the catalog advertises them.
Use only the newest bare numeric Grok ID such as `grok-4.7` at high reasoning effort.
Never use Auto, Composer, Gemini or other third-party models on this subscription, even as a fallback.
Use Codex for OpenAI models and Antigravity for Neon.
Keep the Gemini and Claude/GPT pools in Antigravity separate.

## Capacity and estimated cost

1. Use the highest quality tier with a usable route and check all applicable account, model, short and weekly limits.
   Automatic picks require fresh data, a current reset and more than the local reserve in every window.
   The default `--reserve-percent 15` protects higher-value work.
   A known limit, account mismatch, failed login or metered override rules a route out.
2. Within the tier, spend the pool furthest ahead of its own pace.
   For each applicable window subtract the percentage of time still to run from the percentage of allowance remaining.
   The lowest result is `slack_percent`.
   A full unstarted Antigravity window starts on pace.
   Missing or inconsistent durations rank behind measured pace.
3. Compare slack rounded to a whole percentage point because some counters report only integers.
   For a measured tie, prefer the lower `estimated_cost` band, then listed order and the latest version.
   With no measured pace use listed order.
   No estimate can override a known limit, change a quality tier or turn raw percentages into a shared token budget.

These bands are estimates for comparable jobs at normal speed, checked 2026-12-12.
They describe likely relative consumption, with no conversion to billable dollars or guaranteed task counts.

| Band | Models | Basis |
| --- | --- | --- |
| minimal | Luna, Haiku | Small models for mechanical work |
| low | Terra | Roughly twice Sol's included message capacity |
| standard | Astra 6.3, Sol, Neon, Grok, Sonnet | Similar included Codex usage for Astra 6.3 and Sol, moderate token prices elsewhere |
| high | Opus | Roughly twice Sonnet's token price |
| premium | Fable, older Astra | Roughly twice Opus's price for Fable, much less included use for older Astra |

[OpenAI's included usage ranges](https://learn.chatgpt.com/docs/pricing) put Standard Astra 6.3 close to Sol 6.2 on Plus.
[OpenAI reports about three times the included usage of Astra 6.2](https://help.openai.com/en/articles/20001275-chatgpt-work-and-codex) on Plus and Pro despite identical Standard credit rates.
Use Standard service for Codex workers.
For other pools the weaker proxies are [Claude model prices](https://platform.claude.com/docs/en/models/fable-5-2/overview), [Gemini Neon pricing](https://aistudio.google.com/docs/pricing#gemini-4-neon) and [Grok pricing](https://docs.grok.com/developers/pricing).
Reasoning, caching, context size, speed, tools and rework can all change the cost of an accepted result.
For substantial jobs note the actual provider, model, effort, elapsed time, acceptance and rework, with quota before and after when available.
Only attribute a change to that job if no reset or concurrent use intervened.
Keep observations local to the task.

## T3 Code

Use the helper to choose a subscription and model, then obey T3's current dispatch instructions.
When T3 directs native dispatch for a matching foreground worker, use it.
Use `delegate_task` for cross-provider work, separate checkouts, background jobs and other cases T3 assigns to it.
Check `orchestrator_capabilities` before the first such dispatch and refresh only as T3 directs.
Resolve the provider instance, exact model and supported `target.options` against the live catalog.
These examples describe the current installation.

| Helper | T3 provider instance | Example model | Options |
| --- | --- | --- | --- |
| `codex` | `codex` | `gpt-6.3-astra` | `reasoningEffort`, `serviceTier: default` |
| `claude` | `claudeAgent` | `claude-opus-5-5` for `opus` | `effort` |
| `grok` | `cursor` on migrated installs | `grok-4.7` only from the Grok family | `reasoning_effort: high`, `fastMode: false` where available |
| `antigravity` | `antigravity` | `gemini-4-neon` or `claude-opus-5-5` | `thought_level` where offered |

Match the measured account and environment.
Use the suggested effort, usually low for tiny work and medium otherwise.
For demanding visual composition, geometry or shader work, raise effort to high when supported and justified by headroom.
Keep standard speed.
Never omit the model to inherit a more expensive lead by accident.
Report unavailable targets and follow the host's failure instructions.
Do not switch providers or fall back to a shell worker behind T3's back.

## Dispatch and accept

Outside T3, choose a matching native subagent or read [the CLI recipes](DELEGATION-CLI.md).
A native worker spends the host pool and must meet the same quality and capacity checks.
Use live commands and response shapes for capability checks.
Never spend a model turn to ask about quota, purchase credits, enable overages or redeem a reset.

- Start every brief with `DELEGATED_WORKER: complete only this bounded task; do not spawn other agents.`
  Set `AGENT_DELEGATION_DEPTH=1` for shell workers.
  A worker seeing either marker executes only the assigned task.
- Specify the deliverable, relevant context, owned paths, constraints, deadline, checks and return format.
  Use read-only access for investigation and disjoint paths or isolated worktrees for edits.
  Preserve user changes and verify the worker's sandbox and hooks.
  Never bypass approvals or broaden access.
- Follow the host's limits and completion protocol.
  Inspect each result and observe the check pass yourself.
  Retry once if permitted or take the task back.
  Report which model handled each part and what was verified.
