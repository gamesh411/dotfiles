# Three.js workflow

Start interactive web work in Three.js so each iteration can be judged in its final camera, lighting and input environment.
Use the project's renderer and framework when one is already established.
Keep simple 2D effects in CSS, SVG or canvas.
Use the project's pinned Three.js version and matching addons.

## Build the view

1. Set a consistent world scale, up axis and origin.
   Block out the subject, support surfaces, foreground and background with simple geometry.
   Frame the main silhouette at desktop and phone aspect ratios before adding detail.
   Tune camera position, field of view and clipping planes together.
2. Model real volume for objects that turn or move past one another.
   Use parent groups for joints and pivots, check proportions from a second angle and verify contact points through the motion.
   Use repeated geometry or instancing for repeated objects.
   Keep the seed and camera reproducible.
3. Light for separation and shape.
   Place a key light, environment or fill and contact shadows where they explain depth.
   Tune roughness, scale and bevels under a neutral light before adding stylization.
   Mark color textures with the correct color space and keep data maps such as normals and roughness linear.
   Check the output color conversion once at the end of the render pipeline.
4. Drive movement from elapsed time or a bounded simulation step.
   Check acceleration, inertia, weight, collisions and joint limits as applicable.
   Keep page scrolling usable on touch screens and offer keyboard controls and a stable reduced-motion view.
   Rebuild animated form with geometry, rigs or shaders.
   A warped still cannot supply missing sides or parallax.

## Verify the runtime

- Resize from the canvas's displayed dimensions, update the projection and bound the drawing buffer on high-density devices.
  See [responsive rendering](https://threejs.org/manual/pages/responsive.html).
- For static views [render on change](https://threejs.org/manual/pages/rendering-on-demand.html), including asset completion, controls and resize.
  For animation, use one loop and suspend unnecessary work offscreen.
- Inspect the intended view, a side or reverse angle and a close-up.
  Test a narrow viewport, resize, pointer and touch input, asset failure and repeated mount/unmount.
  Check console and shader errors, clipping, z-fighting, intersections, floating feet and shadow artifacts.
- Measure frame time and draw calls on representative hardware when performance matters.
  Optimize the measured bottleneck, then repeat the same camera path.
  Release owned GPU resources, listeners, controls and animation callbacks on teardown.
  Avoid disposing resources still shared by other views.
- Preserve a useful fallback when WebGL is unavailable.
  Keep essential text and navigation accessible outside the canvas.

## When to use Blender

Use Blender for authored topology, sculpting, UV work, rigging, baking, offline rendering or a requested Blender source file.
For deterministic procedural assets, keep the construction script with the source.
Check `blender-axi --help` if installed and choose background rendering for repeatability or live editing when requested.

For web delivery, export [glTF or GLB](https://docs.blender.org/manual/en/5.1/addons/import_export/scene_gltf2.html) and load with [GLTFLoader](https://threejs.org/docs/pages/GLTFLoader.html).
Verify scale, orientation, normals, texture paths, material appearance, pivots, skinning and clips after import.
Recreate unsupported lighting and effects in the web scene.
Judge the exported asset in the target renderer.
