---
name: delegate
description: Route bounded work to native subagents, T3 Code, or standalone Codex, Grok Build, Claude and Antigravity workers. Use before dispatch for independent tasks, repetitive work, or an independent review.
---

# Delegate

The user authorizes delegation for suitable work.
Keep design, judgment and acceptance with the lead.

## Choose a job

Give each worker a bounded deliverable, an owner, a time limit and a cheap check such as a test, diff or count.
Batch tiny jobs and use deterministic tools for arithmetic and mechanical transformations.
Keep ambiguous decisions with the lead.

## Choose a route

Read the [delegation policy](../../DELEGATION.md).
Use fresh T3 quota context for the target account and machine when supplied.
Otherwise check the session capacity line or `agent-capacity --brief`.
Check each session and weekly limit with its reset, separating Antigravity Gemini from Claude/GPT.
Refresh missing, conflicting or stale data and respect known limits even if another source omits them.
For the full ranking run `~/.local/bin/agent-capacity --json --task <class>`.
Reuse a fresh result for up to ten minutes per batch and refresh after substantial use or a limit error.

- Choose `tiny`, `routine`, `substantial`, `review`, `research`, `computer_use`, `aesthetic`, `reference`, `webgl`, `3d`, `writing` or `performance`.
- Start with `routing.recommended` and check any higher-ranked `preferred_unverified` against live capabilities and limits.
  With no verified pick, consider a bounded authorized route with unknown quota and disclose the uncertainty.
  Never bypass a known limit, a billing override or a task restriction.
- Quality comes first, then spare allowance relative to reset, then estimated cost for equally paced pools.
  Native workers spend the host subscription too.
  Use Standard service and the suggested effort.
  Consider high effort for demanding visual tasks when supported and capacity allows.
- Codex GPT-6.3 Astra fits every class and shares the top writing tier with Gemini Neon for clear explanations.
  For visuals distinguish original UI (`aesthetic`), screenshot matching (`reference`), Three.js and shaders (`webgl`) and authored assets (`3d`).
  Prefer inexpensive workers for simple extraction.
- Grok Build covers **Grok models only**.
  Choose the newest versioned Grok ID at high effort.
  Never use Auto, Claude, OpenAI, Gemini or another third-party model there, including as a manual fallback.

## Dispatch

Follow the current host's tool and permission rules.
In T3 Code, let its instructions decide between native workers and `delegate_task`.
Check `orchestrator_capabilities` as directed and match the actual provider, model and options using the [provider table](../../DELEGATION.md#t3-code).
T3 may still call Grok Build `cursor`.
If a provider fails, [record it and use the next best](../../DELEGATION.md#when-a-provider-fails) without asking, then report the switch.
In T3 Code dispatch the replacement through T3 as well and never start a CLI instead.

Outside T3, use a matching native worker or the [CLI recipes](../../DELEGATION-CLI.md).
Name the model on each dispatch.
Start each brief with `DELEGATED_WORKER: complete only this bounded task; do not spawn other agents.`
Set `AGENT_DELEGATION_DEPTH=1` for shell workers.
Give independent workers disjoint paths or isolated checkouts and use read-only access for investigation.
Run at most four native workers at once, subject to the host's limits.

## Accept

Inspect the result, run its check yourself and report which model did what.
Retry once with a sharper brief if the host permits, or take the work back.
