<p align="center">
  <img src="docs/raise-hand.gif" width="200" alt="Raise a hand to enter DeskFlow Cover Flow">
</p>
<h1 align="center">DeskFlow</h1>

DeskFlow is a native macOS Cover Flow application switcher. It captures live application windows with ScreenCaptureKit and renders them as angled 3D surfaces with Metal, with an application icon and title below each window. Selecting a window focuses it and returns to the normal desktop.

The app runs as a non-sandboxed menu-bar application and is optimized for Apple Silicon.

## Requirements

- macOS 14.0 Sonoma or later
- An Apple Silicon Mac (required by MLX)
- Xcode with Swift 5.10 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) only when regenerating the Xcode project

## Build and Run

The generated Xcode project is included, so XcodeGen is not required for normal development. Xcode automatically downloads the MLX Swift package on the first build.

1. Clone the repository and enter the project directory:

   ```sh
   git clone <repository-url>
   cd DeskFlow
   ```

2. Open the project:

   ```sh
   open DeskFlow.xcodeproj
   ```

3. Select the **DeskFlow** scheme and **My Mac**, then run the app.

To build from the command line:

```sh
xcodebuild \
  -project DeskFlow.xcodeproj \
  -scheme DeskFlow \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath .build/DerivedData \
  build
```

The app is written to `.build/DerivedData/Build/Products/Debug/DeskFlow.app`. Launch it with:

```sh
open .build/DerivedData/Build/Products/Debug/DeskFlow.app
```

For a Release build, change `Debug` to `Release` in both the command and artifact path.

If the project configuration changes, regenerate the project with:

```sh
xcodegen generate
```

## Permissions

DeskFlow requires **Screen Recording** permission so ScreenCaptureKit can capture application window contents.

**Camera** permission is requested separately when hand gestures are enabled. It is optional: denying it disables gesture control without preventing keyboard, mouse, or menu-bar operation. Camera access can be revoked or the feature switched off in the DeskFlow menu at any time.

The onboarding window reports permission states and opens the relevant system prompts. DeskFlow requires both **Screen Recording** and **Accessibility** before entering Cover Flow. Accessibility is used to raise and focus the selected window across Spaces, never to inject input events. Camera permission remains optional.

## Controls

| Input                                 | Action                                                              |
| ------------------------------------- | ------------------------------------------------------------------- |
| Hold an open palm up for 0.38 seconds | Enter Cover Flow                                                    |
| Wave an open palm left                | Move the current window left and select the window on its right     |
| Wave an open palm right               | Move the current window right and select the window on its left     |
| Hold a fist for 0.25 seconds          | Activate the current window's application and return to the desktop |
| `Option–Space`                        | Enter or leave Cover Flow                                           |
| `Control–Option–Space`                | Alternative global shortcut                                         |
| `Escape`                              | Leave Cover Flow                                                    |
| Scroll                                | Browse windows                                                      |
| `Left` / `Right`                      | Browse windows                                                      |
| Left-click a window or `Return`       | Activate its application and return to the desktop                  |
| Right-click drag                      | Orbit the camera                                                    |
| `Option` + left-click drag            | Orbit the camera                                                    |
| Middle-click drag                     | Pan the camera                                                      |
| `Shift–Option` + left-click drag      | Pan the camera                                                      |
| `Option` + scroll                     | Dolly zoom                                                          |
| Pinch                                 | Dolly zoom                                                          |

Enable **Camera Hand Gestures** in the menu before using gestures. Keep one hand visible with the palm facing the camera and fingers extended. Window motion follows your hand in the mirrored view. Pause briefly between swipes to browse one window at a time. The bottom HUD reports gesture status and toggles floor reflections and bloom.

If another application has already registered `Option–Space`, DeskFlow reports `Control–Option–Space` as the available shortcut.

## Architecture

- `DeskFlow/Capture/` — window discovery, per-window `SCStream` management, snapshot fallback, and direct `IOSurface` texture binding.
- `DeskFlow/Gestures/` — camera capture, Vision hand landmarks, MLX GPU inference, and temporal gesture recognition.
- `DeskFlow/Scene/` — spatial window nodes, spring-damped transitions, layout calculations, and camera state.
- `DeskFlow/Rendering/` — the multi-pass Metal renderer, planar reflections, post-processing, and shaders.
- `DeskFlow/Interaction/` — mouse unprojection, ray-quad intersection, and Accessibility-based exact window activation across Spaces.
- `DeskFlow/UI/` — permission onboarding, the spatial HUD, and overlay input handling.
- `DeskFlow/AppDelegate.swift` — overlay lifecycle, application switching, global hotkey, permission state, and subsystem coordination.

The renderer uses an HDR scene pass, a mirrored window reflection pass, and a three-step Kawase bloom chain. The final composite uses the exact linear-to-sRGB transfer curve without applying filmic tone mapping to captured SDR window content. Window textures are swapped under a lock so capture callbacks do not block rendering.

## Hand Gesture Model

Vision extracts 21 hand landmarks from at most one hand. DeskFlow converts them into 14 scale-independent geometric features, then runs a `14 → 24 → 12 → 4` multilayer perceptron with MLX explicitly scoped to the Metal GPU. The network classifies other poses, open palms, raised palms, and fists; a temporal state machine turns those predictions into enter, swipe, and select actions.

The bundled model was trained with MLX on procedurally varied landmark geometry rather than a real-user dataset. This keeps the model small and reproducible, but recognition can vary with lighting, camera angle, hand orientation, and occlusion. The training set's validation accuracy is not a claim about real-camera accuracy.

To regenerate the weights, install Python MLX in an isolated environment and run:

```sh
python3 -m venv .build/mlx-training
.build/mlx-training/bin/pip install mlx
.build/mlx-training/bin/python Training/train_gesture_model.py \
  DeskFlow/Gestures/HandGestureModel.json
```

Both training and application inference use MLX's GPU backend. The application validates representative raised-palm and fist inputs on the GPU when gesture capture starts.

## Known Issues

- Global hotkeys are unreliable on some setups. `Option–Space` may not trigger even when Carbon registration succeeds. Investigation is paused for now; use the DeskFlow menu-bar item to enter or leave Cover Flow.

## Current Limitations

- The overlay currently uses the main display.
- Cover Flow lists titled application windows that WindowServer reports as ordered on any desktop or full-screen Space. Hidden and minimized windows are filtered. If the private WindowServer query is unavailable, Cover Flow is limited to on-screen windows.
- At most 16 windows have concurrent live streams, including ordinary and full-screen windows on other Spaces. Off-screen windows without a live stream use static snapshots that refresh periodically, so their content may not be as current as live windows.
- Applications or windows excluded by macOS privacy and capture policies cannot be displayed.
- Gesture control tracks one hand and requires a supported camera, adequate lighting, and clearly visible hand landmarks.
- Exact navigation to a window on another Space requires Accessibility permission.

## Privacy

DeskFlow processes captured window contents and camera frames locally. Camera frames are passed directly to Vision for landmark extraction and are not saved to disk or displayed; only normalized geometric features are sent to the MLX model. The project does not include analytics, telemetry, network upload code, or synthetic input injection. Screen Recording and Camera permissions remain under the user's control in System Settings.
