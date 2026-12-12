---
name: prototype
description: Build a throwaway prototype to answer a design question. Use when the user wants to sanity-check whether a state model or logic feels right, or explore what a UI should look like.
---

# Prototype

State the question the prototype should answer.
Choose the relevant workflow from the brief and surrounding code.

- For behavior and state, use [LOGIC.md](LOGIC.md).
- For visual choices, use [UI.md](UI.md) and [visual-prototyping](../visual-prototyping/SKILL.md).

## Rules for both

1. **Mark experiments clearly.**
   Follow the project’s directory and routing conventions.
2. **Make it easy to run.**
   Prefer a self-contained HTML demo or one project command.
3. **Use in-memory data.**
   If persistence is the subject of the experiment, isolate writes in a clearly named scratch store.
4. **Match fidelity to the question.**
   Keep logic experiments minimal.
   For visual decisions, render the actual typography, assets, motion and states being compared.
5. **Show the difference.**
   Expose relevant state in a logic demo and make visual variants easy to compare at the same size.
6. **Keep the result.**
   Report the question, evidence, verdict and how to rerun the prototype.
   Keep it local unless the user requested a branch, issue update or implementation.
   Ship only validated production changes.
