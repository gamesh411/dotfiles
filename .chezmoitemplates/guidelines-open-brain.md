### Search

Search **before** you form a plan on an unfamiliar project, not after you get stuck.
Use `brain_search` before non-trivial answers that depend on the user's context, preferences, people or past decisions.
Skip general knowledge, trivia and cases where the user supplied the full context.

### Capture

Use `brain_capture` silently when you learn something durable.
This applies to subagents too.
Capture decisions with rejected alternatives and reasons, failed approaches and why they failed, hard-won facts and user preferences or constraints.
Skip information recoverable from the repository and avoid padding.
Never store secrets, keys, passwords, codes or credential-bearing connection strings.

Name the project in the body and set a traceable `source`.
Use `agent_asserted` by default, `agent_inferred` for unattended inference and `vouched` only for exact wording the user approved.
Set `valid_from` when the fact predates the session and its start is known.

### Correct

Check returned neighbours and duplicate matches.
Use `force` only for genuinely distinct memories.
For stale, misleading or overbroad entries, propose a complete corrected version with `brain_revise`.
Use `brain_forget` for entries that should be removed, with hard deletion reserved for secrets or genuine junk.
Always quote the original and obtain permission before revising or forgetting, including after a duplicate refusal.
Get the ID from `brain_search` or `brain_recent`.
