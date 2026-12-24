# OBD2

<img src="OBD2/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="96" alt="App icon: a rev counter">

An iPhone and iPad app that shows live engine data from an ELM327 Bluetooth OBD2 scanner.

> **Status:** reply decoding is covered by tests, but the app has not yet been tested with a real scanner or car.

## Screens

- **Dashboard:** cards with dials for revs, speed and coolant, plus the other main readings.
- **Sections:** the icons at the side open engine, air intake, fuel, throttle, temperatures, oxygen and emissions, and vehicle data.
- **Minimised view:** the arrows button at the top right hides the navigation and shows large speed and rev dials, fuel rate, mass air flow, coolant and throttle. The same button brings the navigation back.

Without a scanner connected, every gauge shows moving demo data and the connection button says **Demo**. It says **Live** when the readings come from the car.

Readings the car doesn't offer show "Not supported". Speed and temperature units follow the device's region settings.

The app only requests standard OBD2 live data (service 01), which is read-only. It doesn't read airbag/SRS, ABS or service light data, and it can't clear codes.

The redline (6,500 rpm) and normal coolant band (80–105°C) are set for a 2014 Mazda 3 2.0 petrol in `OBD2/PID.swift`. The coolant band is a general guide, not a manufacturer specification.

## Requirements

- iOS or iPadOS 17 or later
- A **Bluetooth LE** (4.0+) ELM327 scanner. iOS doesn't let apps use ordinary Bluetooth Classic scanners, often sold as "Android/Windows only".
- A recent Xcode with Swift 6.2 or later to build it (developed with Xcode 27.3)

## Install

1. Open `OBD2.xcodeproj` in Xcode.
2. Under the OBD2 target's **Signing & Capabilities**, choose your team. Change the bundle identifier if Xcode says it's unavailable.
3. Connect your iPhone or iPad, select it as the destination and press Run.

The simulator has no Bluetooth, so connecting to a scanner needs a real device.

## Use

Set it up while parked, and don't operate it while driving.

1. Plug the scanner into the car and turn the ignition on.
2. Open the app, tap **Demo · Connect** and allow Bluetooth access.
3. Choose your scanner. Likely OBD2 scanners are listed first, but you can pick any device.
4. Wait for the live data. Detecting the car's protocol can take up to 30 seconds.

## Troubleshooting

| Problem | Try |
| --- | --- |
| The scanner isn't listed | Check that it has power, close other OBD apps, and confirm it's a Bluetooth LE model. |
| "That device doesn't respond like an ELM327 scanner" | Choose another device from the list. |
| "The car isn't answering" | Push the scanner in fully and turn the ignition on. |

## How it works

ELM327 scanners have no standard Bluetooth profile. After you choose a device, the app tries its notify/write characteristic pairs until one answers a reset command with the ELM327 `>` prompt. It then lets the scanner detect the car's protocol, asks which readings are supported and polls the ones on screen.

| File | Purpose |
| --- | --- |
| `OBD2/OBDScanner.swift` | Bluetooth scanning, connection and polling |
| `OBD2/PID.swift` | Sections, OBD2 commands, reply decoding and units |
| `OBD2/Gauges.swift` | Dials and bars |
| `OBD2/ContentView.swift` | Navigation, dashboard and minimised view |
| `OBD2/ConnectionView.swift` | Scanner picker and connection controls |
| `OBD2Tests/PIDTests.swift` | Decoding, section and demo data tests |

## Tests

Press Cmd-U in Xcode, or run this with any installed simulator:

```sh
xcodebuild test -project OBD2.xcodeproj -scheme OBD2 -destination 'platform=iOS Simulator,name=iPhone 17'
```
