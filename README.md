<p align="left">
  <img src="docs/icon.png" alt="Contrail App Icon" width="52" align="left" style="margin-right:12px;">
</p>

# Contrail

**Native macOS, iOS, and iPadOS flight tracker** built with SwiftUI, MapKit, SceneKit, and a pure-Foundation shared core (`FlightCore`).

![Swift 6](https://img.shields.io/badge/Swift-6.0-orange?logo=swift&logoColor=white)
![Platforms](https://img.shields.io/badge/Platforms-macOS%2015%2B%20%7C%20iOS%2018%2B%20%7C%20iPadOS%2018%2B-0A84FF)
![Tests](https://img.shields.io/badge/Swift%20Testing-100%20tests-34C759)
![Offline Ready](https://img.shields.io/badge/Data%20Packs-1.45%20MB%20zlib-5856D6)

### Full 1080p Walkthrough Video

https://github.com/zorral0/contrail/releases/download/v1.0/Contrail_Demo.mp4

*(Direct download: [Contrail_Demo.mp4 · 1080p, 77s](https://github.com/zorral0/contrail/releases/tag/v1.0) — all flights shown are synthetic sample data.)*

---

## Feature Screenshots

| 3D Aircraft Livery & Flight Path | Live Airport Gate & Terminal Map |
| :---: | :---: |
| ![3D Aircraft Livery and Flight Path](docs/01_plane_livery.png) | ![Toronto Pearson Satellite Gate Map](docs/02_airport_gates.png) |

| macOS 3D Satellite Globe | All-Time Flight Passport |
| :---: | :---: |
| ![macOS 3D Satellite Globe](docs/04_macos_globe.png) | ![All-Time Flight Passport](docs/05_passport_map.png) |

<p align="center">
  <img src="docs/03_live_activity.png" alt="Dynamic Island Live Activity and Home Screen Widget" width="760">
</p>

---

## Key Engineering Highlights

### 1. Smooth 3D Globe Camera & Polar Framing
Because macOS MapKit snaps globe moves regardless of SwiftUI animation duration and caps camera distance near the poles, Contrail implements:
- **`MapGlider` + `MapGlide`**: Per-frame `CADisplayLink` camera driver following a **van Wijk–Nuij (2003)** smooth zoom-and-pan curve that preserves velocity across mid-flight interruptions and yields instantly to user drag or Reduce Motion.
- **`Geo.standpoint` & `Geo.ceiling`**: Shifts the camera center equatorward on high-latitude crossings so both endpoints stay visible across wide windows.

### 2. Free-First Multi-Source Telemetry & Cost-Capped API Orchestration
- **Swift Concurrency actors** (`Radar`, `AeroAPI`) fuse free `adsb.lol`, FAA XML/JSON runway status, and NOAA METAR feeds with optional FlightAware AeroAPI updates.
- **Rate & budget guardrails**: `Radar` caps calls at 1 req/s with a 450/day allowance and disambiguates regional callsigns via corridor/speed bounds; `AeroAPI` skips paid calls whenever free radar is fresh and enforces a hard **\$4.50/month** budget ceiling.
- **Offline data packs**: Streams `adsb.lol` history into raw-deflate `zlib` packs — **`Timetable.z`** (73,787 legs, 939 airports, 241 airlines) and **`Routes.z`** (194,846 routes) — in **1.45 MB combined**.

### 3. Build-Time SceneKit Livery Transfer Pipeline
- `PlaneArt.swift` transfers **210 airline liveries** across mismatched 3D aircraft meshes using three offscreen `SCNRenderer` passes (shaded color, geometric edge normal/depth, part ID/z-depth), seam division, inverse-distance gap interpolation, and median tail-registration removal before baking crisp HEIC side views.

### 4. Serverless Multi-Device Sync & Widgets
- **`SharedFlights`**: Per-device atomic JSON logs under `NSFileCoordinator` with separate user-edit and live-feed timestamps plus tombstones — zero backend server required.
- **Keychain widget sharing**: Shares live flight state with iOS widgets, Dynamic Island Live Activities, and Siri App Intents even under free Apple provisioning profiles (no App Group entitlement required).
- **Delay Outlook Simulator**: Common-random-numbers **3,000-trial Monte Carlo** aircraft-rotation simulator decomposing late-inbound, ATC, weather, and airline delay factors (pre-departure outcome logger included; calibration parameters pending real trip data).

---

## Architecture

```
Sources/
├── FlightCore/      # Pure Foundation core: Radar, AeroAPI, Glide, Geo, DelayModel, SharedFlights (100 @Test specs)
└── Contrail/        # Shared SwiftUI app layer, MapGlider, SceneKit PlaneArt baker, macOS/iOS views
iOS/                 # Xcode project, Widgets, Live Activities, BackgroundTasks, AppIntents
Tests/
└── FlightCoreTests/ # 9 Swift Testing suites (Core, Radar, Live, SharedFlights, Glide, Timetable, Logbook, Trip, Assistant)
Data/                # Compressed offline Timetable.z & Routes.z (1.45 MB combined)
tools/               # Python & Swift offline data/timetable/livery builders + mock FlightAware server
```

## Build & Test

```bash
# Run the pure-Swift FlightCore test suite on macOS
swift test

# Build & launch the macOS app (requires Xcode / macOS 15+)
./run.sh
```

> **Note on Excluded Assets & Licensing:** For licensing compliance, third-party airline logos (`Logos/`), GPLv2/trademarked aircraft meshes (`Planes/`), and personal logbook files are excluded from this public repository. Open geographic and flight reference data credits: `adsb.lol` (ODbL), `vradarserver/standing-data` (CC0), OurAirports (Public Domain), Natural Earth (Public Domain), OpenStreetMap (ODbL), and Apple Maps. This is an independent personal project with no affiliation to any commercial flight-tracking app.
