---
name: visual-prototyping
description: Design and verify UI, websites, screenshot matches, interactive Three.js scenes, WebGL shaders, 3D assets, images and motion. Use for visual direction, prototyping, implementation and polish.
---

# Visual prototyping

Start with the artifact the user will judge.
Respect their chosen stack, existing design system and supplied assets.
Keep the design decision and final inspection with the lead.

## Choose a workflow

| Deliverable | Start here | Worker class |
| --- | --- | --- |
| Original UI or marketing site | Real content, type, composition and a working primary action | `--task aesthetic` |
| Match a screenshot or design | Same viewport, assets and state, then compare captures | `--task reference` |
| Interactive 3D, procedural scene, browser animation or shader | [Three.js in the target page](threejs.md) | `--task webgl` |
| Mesh, rig, baked texture or offline render | [Asset workflow](threejs.md#when-to-use-blender) | `--task 3d` |
| Still, edit or motion study | [Image and video tools](media.md) | Check tool access first |

Use the [delegate skill](../delegate/SKILL.md) and `agent-capacity --json --task webgl` or the class above for bounded worker jobs.
Give the worker the intended view, constraints, reference paths, interactions and acceptance checks.
For mixed work, choose a class per deliverable.
A reviewer matching a reference needs to see both images.
A model that can write code may lack the tools to view the result.

## Design and iterate

1. Inspect the existing product, real copy, content extremes and visual references.
   Identify the focal point, intended action, constraints and what should remain unchanged.
2. For an open brief, sketch two or three distinct compositions cheaply before committing to one.
   Vary hierarchy, framing or interaction.
   Use [prototype](../prototype/SKILL.md) when the user wants switchable alternatives.
   For a fixed reference, reproduce the layout first and skip competing concepts.
3. Build the smallest complete view with real assets and a working interaction.
   Use semantic HTML and CSS for controls and typography, SVG for precise vectors and canvas for work that benefits from it.
   Choose imagery that supports the content and reserve its layout space while loading.
4. Inspect the actual output at target sizes, including narrow and wide layouts for the web.
   Check focus order, contrast, long text, touch targets, scrolling, loading and error states.
   For motion, inspect the start, middle, end and reduced-motion behavior.
5. For reference work, align capture size, pixel ratio, data, font loading and animation time.
   Overlay or diff the renders and correct large discrepancies in layout and scale before spacing, type, color and surface detail.
   Preserve responsive behavior outside the reference size.
6. For substantial work, have an independent reviewer inspect the rendered evidence against the brief.
   Request specific defects by viewport, state or camera angle.
   Reproduce findings, correct them and re-render the same views.

Deliver the working artifact with its source and a repeatable way to view it.
State which views and interactions you checked and disclose any missing visual verification.
