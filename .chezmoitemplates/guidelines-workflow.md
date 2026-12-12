One task, one thread: this loop covers most work.
Trivial fixes skip it.

### Orient

Search Open Brain before forming a plan.
On unfamiliar or legacy code, load the `why` skill to recover the design history first.

### Shape

When requirements or a design choice are open, load `grilling` and settle them with the user before writing code; add `domain-modeling` when terms or ADRs are in play.
Render substantial plans or option comparisons as Lavish HTML artifacts (`lavish-axi`) so review happens visually, by annotation, rather than by reading walls of markdown.

### Build

Hand independent parts, mechanical bulk, and second-model reviews to workers per the Delegation section.
Load `tdd` for features and bug fixes that have a testable seam.

### Verify

Observe the change working the way a user reaches it; for anything with a web UI that means `chrome-devtools-axi`.
Load `code-review` before calling a non-trivial change done.

### Ship

Write the PR body with the `pr` skill.
Watching a PR to green happens when the user asks: T3 Code's pull request tools inside T3, the `babysit` skill elsewhere.

### Inside T3 Code

Follow T3's current dispatch rules for native workers and `delegate_task`, including capability checks and failure handling.
Use T3's pull request tools for PRs and its preview tools when the user asks for browser work or names a page.
`chrome-devtools-axi` stays the tool for your own verification.

### Large features

Work too big for one thread runs spec-first, and the user starts each step because agents cannot invoke these commands: `/grill-with-docs`, then `/to-spec` and `/to-tickets` (tracer-bullet vertical slices with explicit blocking edges) in one unbroken context, then `/implement` per ticket in a fresh thread.
When a task has grown to that size, say so and name the next command instead of improvising the phase.
Parallel tickets each get an isolated worktree: a T3 worktree thread, or `treehouse` outside T3.
Unattended or multi-hour runs keep a decision log per the `show-me-your-work` skill.

### Feedback

When an agent errs, record the correction in memory (project CLAUDE.md, AGENTS.md, or Open Brain) instead of silently redoing the work by hand.
