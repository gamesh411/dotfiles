---
name: visual-prototyping
description: Generate images, video clips and Blender renders to explore a visual style, a motion idea or a 3D asset. Use when a task needs style frames, concept art, a motion reference, or a Blender scene or model.
---

# Visual prototyping

**Geometry from code, style from the model.**
Render the exact shape yourself (SVG, canvas, Blender) and hand it to the model as a reference.
A model asked to invent a shape redraws it differently every time; a model given the shape keeps it and adds the look.

## Choose the tool

| Need | Tool | Cost |
| --- | --- | --- |
| A still: material, lighting, mood | Codex image tool | Codex subscription |
| A still where size, seed, count or a named model matters | `genmedia` | billed per run |
| A motion reference | `genmedia` video | billed per second, expensive |
| 3D form, camera, extruded vector art, anything repeatable | `blender-axi` | free |

## Codex image tool

The tool is `image_gen__imagegen`, available only inside Codex.
From another agent, use the `delegate` skill and check which Codex worker can access the image tool.
For a verbatim prompt handoff choose an available low-effort worker such as Terra.
Include the exact prompts and absolute reference and output paths.

- Parameters are `prompt`, `referenced_image_paths` (several allowed, order matters), `transparent_background` and `num_last_images_to_include`. Size, aspect, seed and count are set by the reference image: crop the reference to the shape you want back.
- One image takes about 25 seconds.
- Chain stages by passing each result as the next reference: thumbnail, value study, colour, final.
- Count figures and objects at the first stage. A miscount survives every later stage.
- Fix one detail with a one-sentence edit prompt that references the image being fixed.
- When a worker reports that saving failed, the PNGs are in `~/.codex/generated_images/<session-id>/`.

## genmedia (fal)

Check `genmedia --help` and verify local sign-in before use.
The balance helper reads `FAL_KEY` or the macOS Keychain entry `fal-api-key` on this machine.
The loop is `models` to find an endpoint, `schema` for its fields, `pricing` for its price, `upload` for each local input file, `run --async` to submit, then `status --download` to fetch.
Flags on `run` are the schema's field names.

**State the cost first.**
Work out the price from `genmedia pricing` and the run's parameters, tell the user the total for the batch, and start after their go-ahead.
Stay inside the approved amount; a larger batch is a new ask.
Run `fal-balance` from this skill's folder before and after a batch: every fal model draws on one shared credit balance, so the difference is what the batch cost.
An estimate from unit prices ran 37% under the real bill on a five-model video batch, so quote the estimate with a margin, and on a new endpoint run one job and read the balance before queuing more.

Video drafts start small: a Flash or draft tier, 480p, 4 to 5 seconds.
Token-priced video costs `height * width * seconds * 24 / 1024` tokens, so 5 seconds at 854x480 is about 48,000 tokens.

To prototype a transition between two known states, render both frames exactly and use an endpoint that takes a first frame and a last frame.
The model then invents only the in-between.
Find these with `genmedia models "first last frame" --category image-to-video`, and read each schema: the frame fields are named differently per endpoint, and prices differ by more than ten times.
Run the same frame pair through several cheap endpoints before paying for the best one.

A generated clip is a reference for look and timing.
Motion that ships in a product is rebuilt procedurally.

Fetch results with `genmedia status <endpoint> <request_id> --result --json` and download the media URL it returns.

The dashboard's per-model "free generations" are spent only by fal Agent chat runs and the Playground, never by the API or `genmedia`.
An Agent chat picked a different model than asked and ran before approval, so treat that route as uncontrolled.
A run through the Agent SDK on a model with free runs left was billed from the paid balance, so the SDK is no route to them either.

`genmedia skills list` holds prompting guides for specific jobs, installed per project when one fits.

## blender-axi

For delegated 3D work, use the `delegate` skill and `agent-capacity --json --task 3d`.
Prefer Codex GPT-6.3 Astra at Standard speed for geometry, lighting, materials and camera work.
Give the worker the intended view and require both a reproducible scene and a render to inspect.

`blender-axi --help` is the source of truth.
Use the background target for renders that must repeat, and the live target when the user wants to watch or adjust the scene.
Keep the Python that builds a scene in a file in the project and run that file, so the render can be reproduced.

## Keep the recipe

Save each output with what produced it: tool, endpoint or model, full prompt, parameters, seed, reference paths, and cost.
An image with no recipe cannot be regenerated or varied.
