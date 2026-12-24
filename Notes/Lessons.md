# Lessons

Things that cost time once. Each was seen in this app or its sister apps, not read somewhere.

## Swift and SwiftUI

- **Swift 6.4 / Xcode 27 bug:** one `let` or `var` that declares two or more *properties or globals* whose values contain closures (also hidden ones: `??`, `&&`, `||`, `.map {}`) silently gives the second one the first one's closure. Declare them one by one. Inside functions it is fine. This project was searched and has no such place.
- `State(initialValue: Model())` runs every time the parent looks at the view, so a model's `init` must not start anything.
- A `ZStack` grows to its largest child. Use `alignment: .topLeading` when children hang over the edge.
- A full-screen cover that opens while a sheet is still closing (the photo picker does that) can be laid out without safe areas. `SafeAreaFallback` adds what is missing, and the editor waits for the picker to finish.
- Gestures on overlays keep a live position of their own and write to the document once, when the finger lifts. Otherwise every movement redraws the photo.

## Pictures

- For adding light use `CILinearDodgeBlendMode`. `CIAdditionCompositing` also adds opacity, and every later step gets too bright. In CapcutCraft that made sparkle and snow drift. The sparkle effect here still uses it and is safe, because `craftAddGlow` only reads the colour.
- The kits work in linear light. An app whose renderer holds sRGB values has to convert before and after.
- The first use of every new chain of Core Image filters makes iOS compile it (0.1 to 0.3 s). `CraftPipeline.warmUp()` prepares the kernels at the start of the app.
- `MTKTextureLoader` mixes up the colour channels of some library photos. Upload pixels from an own RGBA8 context.
- Vision finds subjects on a grid of 512 × 512, which leaves steps of several pixels along edges in large photos.
- Never call `AVAssetReader.cancelReading()` while another thread is in `copyNextSampleBuffer()`: it waits for ever.

## Refocus

- Bright spots weigh more in the blur: colours are multiplied by 1/(1 − 0.8 × luminance) before it and divided by the same after.
- The blur radius follows 100 · m · amount^1.32 · |depth − focus| / (1 + 3.5 · range^0.9), where m is the short side / 1080.
- Photos without depth get a stand-in from the subject's mask. Refocus uses one with a softer edge (`refocusDepth`: 25 pixels at 1536 instead of 12), and the subject leans back by 0.18 so that its nearest part is sharpest.
