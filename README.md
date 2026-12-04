# SpatialDesk

SpatialDesk is a native macOS Cover Flow application switcher. It captures live application windows with ScreenCaptureKit and renders them as angled 3D surfaces with Metal. Selecting a window activates its application and returns to the normal desktop.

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

SpatialDesk requires **Screen Recording** permission so ScreenCaptureKit can capture application window contents.

The onboarding window reports the permission state and opens the relevant system prompt. SpatialDesk does not enter the spatial workspace until permission is granted. Accessibility access and synthetic input events are not used.

## Controls

| Input | Action |
| --- | --- |
| `Option–Space` | Enter or leave Cover Flow |
| `Control–Option–Space` | Alternative global shortcut |
| `Escape` | Leave Cover Flow |
| Scroll | Browse windows |
| `Left` / `Right` | Browse windows |
| Left-click a window or `Return` | Activate its application and return to the desktop |
| Right-click drag | Orbit the camera |
| `Option` + left-click drag | Orbit the camera |
| Middle-click drag | Pan the camera |
| `Shift–Option` + left-click drag | Pan the camera |
| `Option` + scroll | Dolly zoom |
| Pinch | Dolly zoom |

If another application has already registered `Option–Space`, SpatialDesk reports `Control–Option–Space` as the available shortcut. The bottom HUD toggles floor reflections and bloom.

## Architecture

- `SpatialDesk/Capture/` — window discovery, per-window `SCStream` management, snapshot fallback, and direct `IOSurface` texture binding.
- `SpatialDesk/Scene/` — spatial window nodes, spring-damped transitions, layout calculations, and camera state.
- `SpatialDesk/Rendering/` — the multi-pass Metal renderer, planar reflections, post-processing, and shaders.
- `SpatialDesk/Interaction/` — mouse unprojection and ray-quad intersection for window selection.
- `SpatialDesk/UI/` — permission onboarding, the spatial HUD, and overlay input handling.
- `SpatialDesk/AppDelegate.swift` — overlay lifecycle, application switching, global hotkey, permission state, and subsystem coordination.

The renderer uses an HDR scene pass, a mirrored window reflection pass, and a three-step Kawase bloom chain. The final composite uses the exact linear-to-sRGB transfer curve without applying filmic tone mapping to captured SDR window content. Window textures are swapped under a lock so capture callbacks do not block rendering.

## Known Issues

- Global hotkeys are unreliable on some setups. `Option–Space` may not trigger even when Carbon registration succeeds. Investigation is paused for now; use the SpatialDesk menu-bar item to enter or leave Cover Flow.

## Current Limitations

- The overlay currently uses the main display.
- Only shareable, on-screen windows exposed by ScreenCaptureKit are included.
- At most 16 windows have concurrent live streams; additional windows use static snapshots that refresh periodically.
- Applications or windows excluded by macOS privacy and capture policies cannot be displayed.

## Privacy

SpatialDesk processes captured window contents locally. The project does not include analytics, telemetry, network upload code, or synthetic input injection. Screen Recording permission remains under the user's control in System Settings.
