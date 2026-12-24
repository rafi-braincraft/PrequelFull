# LumiCraft: working notes

Read this before changing the app. Claude Code loads this file by itself in a fresh clone. What was learned the hard way is in `Notes/Lessons.md`.

- The project, its folders and this repository carry older names: the project is `PrequelCraft.xcodeproj`, the repository is PrequelFull, and the app calls itself Lumicraft.
- Keep these notes current: when a decision, a rule or the state of the app changes, change it here in the same commit.

## What it is

An original iOS photo and video editor (SwiftUI, iPhone and iPad, iOS 17 or later): looks, stackable effects, fine adjustments, beauty, canvas, text, stickers, presets, video trimming and a camera with live looks.

- It follows the feature set of Prequel. No Prequel code, artwork, branding or look files.
- `AdjustKit` was rebuilt to give the same results as Prequel's adjustments. `AdjustTool.Provenance` says for each tool whether its recipe was observed, rebuilt or is our own.

## Where things are

| Folder | What it does |
|---|---|
| AdjustKit/ | Framework: the Adjust tools (light, colour, detail, stylize, depth, refocus, optical) with Metal kernels, the analysis of subject and depth, preview view and photo export |
| CraftKit/ | Framework: 29 looks, 15 animated effects, tune with HSL, beauty with face analysis, canvas, overlays, and the pipeline (`CraftPipeline`) that puts it all together, plus photo and video export |
| PrequelCraft/Home, Projects | The start screen, projects with autosave, presets |
| PrequelCraft/Editor | `EditorSession` (document, undo, preview), the stage, overlays, video playback |
| PrequelCraft/Panels | One panel per tab |
| PrequelCraft/Camera, Export | Live-look camera; export sheet |
| PrequelCraft/Support | Controls, theme, photo library, `SafeAreaFallback`, `DebugLaunch` |

- File-system-synchronized groups: a file put in `AdjustKit/`, `CraftKit/` or `PrequelCraft/` joins its target without editing the pbxproj.
- Swift 5 mode, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` in the app. The kits have no default isolation.
- Every size in pixels is scaled by the short side / 1080 (`RenderScale`), so preview and export look the same.
- An edit is one value, `EditDocument`. Undo keeps old copies of it.

## How the engine travels between the projects

PrequelAdjust → LumiCraft → CapcutCraft. PrequelAdjust is the user's own project and is the source of `AdjustKit`; it is never changed from here.

- The user wants every PrequelAdjust update in LumiCraft and in CapcutCraft.
- Taken over up to PrequelAdjust `c0a1f97` (Refocus, December 2026). For a newer version look at its history from there on, and compare its `AdjustKit` folder with this one. The only difference should be the public `init` in `Rendering/AdjustExporter.swift`, which the app needs.
- New settings also have to be connected in the app: editor, preview and the Adjust panel.
- CapcutCraft has its own copy of both kits with a few changes, listed in its `CLAUDE.md`. Don't copy its version back over this one.

## Testing

- `Scripts/typecheck.sh debug` and `release` check both kits and the app in about a minute.
- Schemes: `AdjustKit`, `CraftKit`, `PrequelCraft`. Build: `xcodebuild -project PrequelCraft.xcodeproj -scheme PrequelCraft -destination 'generic/platform=iOS Simulator' build`
- Debug builds open the editor in any state through launch arguments and can save what they show, for example `-CraftDemoImage photo.jpg -CraftDemoLook film.amber -CraftDemoAdjust "blurAmount=0.7" -CraftDemoTab adjust -CraftDemoSnapshot 4`. All arguments are explained at the top of `PrequelCraft/Support/DebugLaunch.swift`.
- After an engine update, tools that didn't change must give the same picture as before, bit for bit. Compare snapshots.
- The simulator can't recognise subjects, so depth tools and Refocus work there with a stand-in (`subject=fallbackEllipse` in the log). Judge them on a phone.
- A phone may hold the user's own projects. Never open, change or delete them, and don't uninstall the app.

## State (December 2026)

- Complete with the Refocus update from PrequelAdjust. `main` holds the finished state.
- The update was checked in the simulator: the refocus sliders react as they should, and five other tools gave the same pictures as before. Refocus on a recognised subject was only seen on a phone in CapcutCraft, which uses the same engine.

## Rules

- Quality over speed, but take every speed-up that costs no quality.
- Never commit secrets. Keep personal details out of notes and commits: no addresses, device or project ids, no paths from someone's computer.
- No files or screenshots from Prequel, and no pictures of real people.
- The repository holds the app, these notes and the script. Don't commit or push anything unless the user asks.
