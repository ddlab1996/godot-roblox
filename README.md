# Roblox Luau on Godot

A Godot 4.5 GDExtension that runs Roblox games written in Luau. It embeds the
real Luau VM and implements the Roblox engine API on top of Godot (Jolt) physics,
rendering and input.

```
demo/                     Godot project (open this in Godot 4.5)
  addons/roblox/          the addon: copy it into any Godot project
    bin/libroblox.so      the extension (built by CMake)
    runtime/*.luau        the Roblox API, written in Luau
  place/                  the demo game, Rojo layout
  tests/                  self-test place (42 checks)
src/                      C++ host: VM, bodies, welds, queries, input, GUI
```

## Use it

Add a `RobloxRuntime` node to a scene and point `place_path` at a folder in Rojo
layout. Either a `default.project.json` (Rojo project) or a plain layout where
every top-level folder is a service:

```
place/
  Workspace/Baseplate.model.json
  ServerScriptService/Main.server.luau     -> Script
  StarterPlayer/StarterPlayerScripts/Ui.client.luau   -> LocalScript
  ReplicatedStorage/Shared.luau             -> ModuleScript
  ReplicatedStorage/Folder/init.luau        -> ModuleScript with children
```

`.model.json`, `.meta.json`, `init.meta.json`, `.json` and `.txt` work as in
Rojo. `.rbxm` and `.rbxmx` files are not read yet.

Run the self-test with
`godot --headless --path demo res://tests/test.tscn` (prints `ROBLOX_SELFTEST passed=42 failed=0`).

## Build

```
cmake -S . -B build -DGODOTCPP_TARGET=template_debug
cmake --build build -j4
```

## What works

- **Luau**: the real VM, per-script sandboxed environments, `require` (cached,
  recursion detected), `task.*`, `wait`/`spawn`/`delay`, `typeof`, `shared`/`_G`,
  and a 10 s timeout for scripts that never yield.
- **Datatypes**: Vector3 (the native `vector` type), CFrame (full API), Color3,
  BrickColor, Vector2, UDim/UDim2, Ray, Region3, TweenInfo, Random,
  NumberRange/Sequence, ColorSequence, PhysicalProperties, RaycastParams,
  OverlapParams and DateTime. About 130 Enums.
- **Instances**: Parent rules, Changed and GetPropertyChangedSignal, attributes,
  tags, Clone with reference remapping, Destroy, WaitForChild and FindFirst*.
- **Physics**: Parts, WedgeParts, balls and cylinders. Welds, Motor6D and
  WeldConstraint build one rigid compound body. Anchoring, CanCollide,
  collision groups, materials and friction, Touched/TouchEnded, explosions,
  Terrain Fill* (as parts), Raycast/Spherecast/Blockcast and GetPartBounds*.
- **Movers**: BodyVelocity, BodyPosition, BodyGyro, BodyAngularVelocity,
  BodyForce, BodyThrust, RocketPropulsion, LinearVelocity, AngularVelocity,
  AlignPosition, AlignOrientation, VectorForce, Torque and LineForce.
  Rope/Rod/Spring/BallSocket/Hinge (motor/servo)/Prismatic/Cylindrical are
  approximations solved at the velocity level.
- **Humanoid**: Move, MoveTo/MoveToFinished, Jump, JumpPower/JumpHeight,
  WalkSpeed, HipHeight, AutoRotate, states, Health/Died/regen, TakeDamage with
  ForceField, Seats/VehicleSeat, Tools with grip welds, R6 characters with a
  walk animation, StarterCharacter, and respawning.
- **Services**: RunService (Heartbeat/Stepped/RenderStepped/BindToRenderStep),
  Players, UserInputService, ContextActionService, TweenService (all easing
  styles), Debris, CollectionService, PhysicsService, PathfindingService
  (straight-line paths), DataStoreService (saved to `user://`),
  MessagingService and MemoryStoreService (in-process), HttpService (JSON/GUID),
  Remote/Bindable events and functions, Lighting (clock time, fog, ambient),
  plus stubs for the rest.
- **Client**: the default camera (orbit, zoom, collision, first person,
  Scriptable), WASD and touch controls with a PlayerModule shim, Mouse,
  ClickDetector, ProximityPrompt (hold duration), and a tool hotbar.
- **GUI**: ScreenGui, BillboardGui, Frame, TextLabel, TextButton, TextBox,
  ScrollingFrame, CanvasGroup, UIListLayout, UIGridLayout, UIPadding, UICorner,
  UIStroke, UIScale, aspect, size and text-size constraints, AutomaticSize,
  button events, and the leaderstats board.

## Not yet

- No asset loading: rbxassetid meshes, images, sounds and animations. MeshParts
  render as boxes, sounds are silent, and AnimationTracks only run on a timer.
- No networking. Server and client scripts share one VM, so `IsServer()` and
  `IsClient()` are both true.
- SurfaceGui and ViewportFrame are not drawn, and particles, beams, trails and
  lights are data only.

## Building
```
git clone --recursive <this repo>
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build -j4
```
Output goes to `demo/addons/roblox/bin/`. Windows from Linux: add `-DCMAKE_TOOLCHAIN_FILE=cmake/mingw-w64.cmake`.
macOS (universal): add `-DCMAKE_OSX_ARCHITECTURES="arm64;x86_64"`.
GitHub Actions (`.github/workflows/build.yml`) builds all three on every push to `main` and commits
them to `demo/addons/roblox/bin/`.

On a Mac, if Godot says the library can't be opened after downloading a zip, run
`xattr -dr com.apple.quarantine addons/roblox/bin` inside the project.
