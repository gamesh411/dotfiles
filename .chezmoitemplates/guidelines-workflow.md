One task, one thread: this loop covers most work.
Skip unnecessary steps for trivial changes.
When a skill refers to the Skill tool, use the host's skill loader or read the installed `SKILL.md`.

### Orient and shape

Use `why` when design history could change the decision.
Resolve questions from the project and user context first.
Use `grilling` for material open choices and `domain-modeling` for shared terms or ADRs.
For substantial visual comparisons outside T3, use `lavish-axi` when annotation would help.

### Build and verify

Delegate independent work as described above.
Use `tdd` for features and fixes with an observable interface.
Use `visual-prototyping` for UI, imagery, motion and 3D.
Use Three.js first for interactive 3D on the web.
Respect the requested stack and existing renderer.
Verify the actual result, including screenshots at relevant viewport sizes and camera angles.
Use `chrome-devtools-axi` for your own web verification where the host permits it.
Load `code-review` before calling a non-trivial change done.

### Ship

Use `pr` for PR bodies and `babysit` for requested monitoring outside T3.
Follow the host's rules for PR actions and approvals.

### Inside T3 Code

Follow T3's current capability, dispatch and failure rules.
Use `delegate_task` for background or separate-checkout workers, with worktree isolation for the latter.
Start top-level threads only on explicit request.
Use T3's PR tools and `watch_pull_request` when monitoring is required.
Use T3 preview tools for user-requested browser work and named pages.
For inline HTML visuals use `html_preview` then `html_render` without starting a server.

### Large features

When work needs a spec and separate tickets, the user starts each step.
Use `/grill-with-docs`, `/to-spec` and `/to-tickets` in sequence, then `/implement` per ticket or `/implement-spec` for the whole graph.
Keep independent tickets in isolated checkouts using the host's mechanism or `treehouse` outside T3.
For unattended or multi-hour runs, keep a decision log with `show-me-your-work`.

### Feedback

Record durable corrections in project guidance or Open Brain under the memory rules.
