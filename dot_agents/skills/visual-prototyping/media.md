# Images and motion studies

Prefer the host's Codex image generation tool for original stills and edits.
Check the live tool instructions and input schema before use.
From another host, verify the chosen Codex worker actually has image generation access.
For a verbatim prompt handoff, a low-effort worker is enough.
Supply the exact prompt, reference order and intended output location.

Use SVG, a rendered Three.js scene or a supplied image as a reference when shape matters.
Keep exact logos, text, controls and silhouettes in deterministic layers.
Check composition, object counts, anatomy, lighting, edges and transparency before refining details.
Reference the previous output for a targeted edit and verify the actual returned file and dimensions.

## Metered fal tools

Use `genmedia` for explicitly requested models, specialized controls or a motion study when appropriate.
Read `genmedia --help`, verify sign-in, then use `models`, `schema` and `pricing` to check the actual endpoint, inputs and billing units.
Check whether the user authorized uploading the inputs to fal before any upload.
Never assume dashboard promotions apply to API or SDK runs.

Quote a batch estimate with a margin and obtain approval for a spending ceiling before any paid run.
Use the adjacent `fal-balance` helper before and after the batch.
It reads `FAL_KEY` or the macOS Keychain entry `fal-api-key`.
If the balance or pricing cannot be checked, stop before spending.
Start a new endpoint with one small job and recheck the balance before continuing.
Account for other jobs sharing the balance and stay within the approved ceiling.

Use `upload` for approved local files and `run --async` with the endpoint's schema fields.
Save each request ID and check `status` before retrying to avoid duplicate charges.
Download with the CLI's supported result options and inspect the file.

For video, start with a short low-resolution draft.
For a transition between known states, render the endpoints and look up a first-and-last-frame model.
Check both frame fields in its schema.
For interactive motion, implement the timing and movement in the product and test it at runtime.

Keep a local recipe with the prompt, tool, model, parameters, seed when supported, reference paths and cost.
Exclude credentials, signed URLs and sensitive inputs from version control.
