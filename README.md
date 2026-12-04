# SpatialDesk

SpatialDesk is a native macOS spatial desktop compositor. It captures live application windows with ScreenCaptureKit, renders them as textured 3D surfaces with Metal, and maps mouse and keyboard input back to the original windows.

The app runs as a non-sandboxed menu-bar application and is optimized for Apple Silicon.

## Requirements

- macOS 14.0 Sonoma or later
- A Metal-capable Mac
- Xcode with Swift 5.10 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) only when regenerating the Xcode project

## Build and Run

The generated Xcode project is included, so XcodeGen is not required for normal development.

1. Clone the repository and enter the project directory:

   ```sh
   git clone <repository-url>
   cd SpatialDesk
   ```

2. Open the project:

   ```sh
   open SpatialDesk.xcodeproj
   ```

3. Select the **SpatialDesk** scheme and **My Mac**, then run the app.

To build from the command line:

```sh
xcodebuild \
  -project SpatialDesk.xcodeproj \
  -scheme SpatialDesk \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath .build/DerivedData \
  build
```

The app is written to `.build/DerivedData/Build/Products/Debug/SpatialDesk.app`. Launch it with:

```sh
open .build/DerivedData/Build/Products/Debug/SpatialDesk.app
```

For a Release build, change `Debug` to `Release` in both the command and artifact path.

If the project configuration changes, regenerate the project with:

```sh
xcodegen generate
```

## Permissions

SpatialDesk requires two macOS privacy permissions:

- **Screen Recording** allows ScreenCaptureKit to capture application window contents.
- **Accessibility** allows the app to raise target windows and forward mouse, scroll, and keyboard events.

The onboarding window reports both permission states and links to the relevant system prompts. SpatialDesk does not enter the spatial workspace until both permissions are granted.

## Controls

| Input | Action |
| --- | --- |
| `Option–Space` | Enter or leave the spatial desktop |
| `Escape` | Leave the spatial desktop |
| Right-click drag | Orbit the camera |
| `Option` + left-click drag | Orbit the camera |
| Middle-click drag | Pan the camera |
| `Shift–Option` + left-click drag | Pan the camera |
| `Option` + scroll | Dolly zoom |
| Pinch | Dolly zoom |
| Double-click a window | Fly to a head-on, readable view |
| Left-click a window | Forward the click to its original application |
| Scroll over a window | Forward scrolling to its original application |
| Type after selecting a window | Forward keyboard input to its owning process |

The bottom HUD switches layouts and toggles floor reflections, bloom, and interaction passthrough.

## Architecture

- `SpatialDesk/Capture/` — window discovery, per-window `SCStream` management, snapshot fallback, and direct `IOSurface` texture binding.
- `SpatialDesk/Scene/` — spatial window nodes, spring-damped transitions, layout calculations, and camera state.
- `SpatialDesk/Rendering/` — the multi-pass Metal renderer, planar reflections, post-processing, and shaders.
- `SpatialDesk/Interaction/` — mouse unprojection, ray-quad intersection, Quartz coordinate mapping, accessibility window raising, and tagged `CGEvent` injection.
- `SpatialDesk/UI/` — permission onboarding, the spatial HUD, and overlay input handling.
- `SpatialDesk/AppDelegate.swift` — overlay lifecycle, global hotkey, permission state, and subsystem coordination.

The renderer uses an HDR scene pass, a mirrored window reflection pass, a three-step Kawase bloom chain, and ACES tone mapping. Window textures are swapped under a lock so capture callbacks do not block rendering.

## Current Limitations

- The overlay currently uses the main display.
- Only shareable, on-screen windows exposed by ScreenCaptureKit are included.
- At most 16 windows have concurrent live streams; additional windows use static snapshots that refresh periodically.
- Applications or windows excluded by macOS privacy and capture policies cannot be displayed.

## Privacy

SpatialDesk processes captured window contents and input events locally. The project does not include analytics, telemetry, or network upload code. Screen Recording and Accessibility permissions remain under the user's control in System Settings.
