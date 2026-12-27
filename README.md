<h1><picture><source media="(prefers-color-scheme: dark)" srcset="docs/icon_dark.png?v=3" /><source media="(prefers-color-scheme: light)" srcset="docs/icon.png?v=3" /><img src="docs/icon.png?v=3" alt="Contrail icon" width="40" valign="middle" /></picture> &nbsp;Contrail</h1>

A flight tracker for macOS, iOS, and iPadOS built with SwiftUI, MapKit, and SceneKit. The tracking, timetable, and sync logic lives in a pure-Foundation package (`FlightCore`) shared across Apple platforms.

![Contrail overview](docs/hero.png)

[Watch the walkthrough video (1080p, 77s)](https://github.com/zorral0/contrail/releases/tag/v1.0). All flights shown are synthetic sample data.

| Live Flight & Globe | Airport Gate Map | Passport | Flight Details |
| :---: | :---: | :---: | :---: |
| ![Live Flight and Globe](docs/01_live_flight.png) | ![Toronto Pearson Satellite Gate Map](docs/02_airport_gates.png) | ![All-Time Flight Passport](docs/03_passport_globe.png) | ![Flight Details](docs/04_flight_detail.png) |

## How it works

**Globe camera and framing.** On macOS, MapKit snaps globe moves regardless of SwiftUI animation duration and caps zoom near the poles. `MapGlider` and `MapGlide` drive the camera per frame with `CADisplayLink` along a van Wijk-Nuij (2003) zoom-and-pan curve, keeping momentum through interruptions and yielding immediately to user drag or Reduce Motion. `Geo.standpoint` shifts the camera equatorward on high-latitude flights so both airports stay on screen.

**Free-first live data.** `Radar` and `AeroAPI` are Swift actors that combine free `adsb.lol`, FAA runway status, and NOAA METAR feeds with optional FlightAware AeroAPI updates. `Radar` caps calls at 1 request/s and 450/day and filters regional callsigns using corridor and speed bounds. `AeroAPI` skips paid lookups whenever free radar is fresh and enforces a \$4.50/month ceiling. Offline reference packs compress `adsb.lol` history into raw-deflate zlib files (`Timetable.z` and `Routes.z`, 1.45 MB combined).

**Aircraft liveries.** At build time, `PlaneArt.swift` transfers airline liveries across mismatched 3D aircraft meshes using three offscreen SceneKit passes (shaded color, geometric edge normal/depth, and part ID/z-depth), divides seams, fills gaps by inverse-distance weighting, removes tail registrations by median, and bakes HEIC side views.

**Sync, widgets, and delay outlook.** `SharedFlights` stores per-device atomic JSON logs under `NSFileCoordinator` with separate user-edit and live-feed timestamps plus tombstones, so no server is needed. Live flight state reaches iOS widgets, Dynamic Island Live Activities, and App Intents through Keychain sharing so it works on a free Apple provisioning profile without an App Group entitlement. The delay outlook uses a 3,000-trial common-random-numbers Monte Carlo simulation across late-inbound, ATC, weather, and airline delay factors.

## Project structure

```
Sources/
├── FlightCore/      # Foundation core: Radar, AeroAPI, Glide, Geo, DelayModel, SharedFlights
└── Contrail/        # Shared SwiftUI views, MapGlider, SceneKit PlaneArt baker
iOS/                 # Xcode project, Widgets, Live Activities, App Intents
Tests/
└── FlightCoreTests/ # 100 Swift Testing tests across 6 suites
Data/                # Compressed Timetable.z and Routes.z packs
tools/               # Offline data, timetable, livery scripts, and mock FlightAware server
```

## Running tests

```bash
./test.sh
```

`./test.sh` runs the `FlightCore` test suite on macOS (100 tests across 6 suites, verified with Xcode's Swift 6 toolchain).

Building the full macOS app with `./run.sh` requires Xcode on macOS 15+ and the local `Planes/` and `Logos/` asset directories, which are excluded from this repository.

## Known limitations

- Third-party airline logos (`Logos/`) and trademarked aircraft meshes (`Planes/`) are not included for licensing reasons.
- The Monte Carlo delay outlook parameters are not yet calibrated against collected trip history.
- Free Apple provisioning profiles do not allow App Groups for widgets, so widget sharing relies on Keychain storage instead.

## Data and credits

Open geographic and flight reference data: `adsb.lol` (ODbL), `vradarserver/standing-data` (CC0), OurAirports (Public Domain), Natural Earth (Public Domain), OpenStreetMap (ODbL), and Apple Maps. Personal project with no affiliation to any commercial flight tracker.
