---
name: why
description: Investigate design rationale, regressions, postmortems or data-backed thresholds using primary evidence. Use when an earlier decision or constraint could affect the current work.
---

# Why

Identify the decision, the affected code and the question that would change today's choice.
For runtime mechanics, inspect the implementation and tests directly.

## Start with the change

1. Read the surrounding code, callers, tests and relevant design notes.
2. Trace the behavior to its introduction with `git blame`, `git log -S` or `git log -G`.
   Follow renames and look past formatting commits.
   Inspect the introducing diff, linked review and subsequent corrections.
3. Check what the author explicitly said, which alternatives were rejected and whether the constraint still applies.
   Stop when the evidence answers the question.

## Follow gaps

For an unexplained tradeoff, follow the ticket or decision record.
For a regression, compare known good and bad behavior and look for the incident or test that explains the guard.
For a threshold, find the measurement and its date.
Use the [source playbooks](references/source-playbook.md) for relevant, authorized sources.
Keep queries narrow and avoid sending private context to external searches.

Delegate independent investigations when useful, using the [worker brief](references/investigator-prompt.md) and the host's dispatch rules.
Budget the search according to the stakes.
Skip unrelated systems and duplicate searches.
Use the [synthesis checklist](references/synthesizer-prompt.md) for complex or contradictory histories.

## Answer

Lead with the strongest supported explanation and its consequence for the current task.
Cite specific commits, reviews, documents or measurements for claims about intent.
Separate explicit rationale from inference using the [confidence guide](references/epistemics.md).
Report material contradictions, missing evidence and plausible alternatives.
A failed search establishes only what you checked.
