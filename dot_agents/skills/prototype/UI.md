# UI prototype

Use this workflow to compare different visual directions for the same task.
For behavior and state transitions, see [LOGIC.md](LOGIC.md).

## Where to compare

For an existing app, mount variants on the real page with the same shell, data and state.
Use a development-only `?variant=` switch and keep production paths untouched.
If there is no suitable host, use a throwaway route or self-contained local HTML.
In T3 Code, present standalone inline comparisons with `html_preview` then `html_render`.
For a single implementation or an exact reference, skip the switcher and follow [visual-prototyping](../visual-prototyping/SKILL.md).

## Build and inspect

1. State the question and make two or three alternatives that differ in composition, hierarchy or primary action.
   Keep real copy, assets and constraints constant.
   For Three.js, vary framing or interaction while keeping the scene and seed reproducible.
2. Give each option a descriptive name.
   Use accessible controls, preserve the selected view on reload and avoid stealing keyboard input from forms or the scene.
   Keep controls out of the way on mobile and hide them for clean captures.
3. Stub writes and isolate prototype state.
   Check the same interaction, narrow and wide layouts, and relevant loading or empty states for every option.
   Fix rendering defects before asking the user to compare.
4. Present the views with the main tradeoff and your recommendation.
   Follow [the prototype handoff](SKILL.md) and remove experiment controls from any production implementation.
