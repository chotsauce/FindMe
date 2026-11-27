# MeetCute iOS prototype: handoff for Claude Code

This file carries over a planning conversation. Read all of it before writing code. The goal of this session is to build the prototype described below so the owner can run it on two iPhones from Xcode on a MacBook.

> **Update since this handoff was written:** the non-binary option was removed, and a mutual wave now opens a "connected" stage (swap bios, swap live selfies, or meet) instead of going straight to finding. Photos and a bio are therefore in scope. The README describes the current flow.

## What the app is

MeetCute (working name) lets people who are out in public turn on a toggle saying they are open to meeting someone. Other nearby people with the toggle on, who are a two-way match on gender and "interested in", see their first name. If both people wave, each phone shows a distance and direction arrow to the other.

It uses the same radio technologies as AirTags, but not Apple's Find My network (which has no app API):

- Bluetooth LE (Core Bluetooth) for discovering who is nearby
- Ultra Wideband (Nearby Interaction framework) for distance and direction

## What this prototype must prove

Two iPhones running the app can discover each other over Bluetooth, pass a two-way compatibility filter, mutually opt in, and then guide each other together with a UWB distance and direction readout.

### In scope

- Profile setup: first name, gender, interested in
- An on/off toggle with an auto-expire timer
- Bluetooth discovery with a rotating ID
- Two-way filter on gender and interested in
- Wave and wave back (mutual opt-in)
- UWB finding screen with distance and direction
- A debug panel for testing

### Out of scope (do not build)

- Accounts, sign-in, age or identity verification
- A server, push notifications, GPS fallback
- Block and report, chat, photos
- Android
- App Store or TestFlight distribution
- Third-party packages

## Decisions already made

- **No backend in the prototype.** Phones exchange profile, wave messages and UWB tokens directly over Bluetooth. This is a test shortcut. Put it behind a protocol so a server implementation can replace it later without touching the views.
- **Nothing identifying in the advertisement.** Advertise the service UUID only. No local name, no profile data.
- **Rotating ID.** Derived from a per-session key; changes every 10 minutes (60 seconds in debug).
- **Sexual orientation is never displayed.** "Interested in" is used only for filtering. Show first name and gender.
- **Declines are silent.** The sender cannot tell a decline from no answer.
- **Toggle is off by default** and auto-expires after 2 hours.
- **SwiftUI, Swift, iOS 17.0 minimum, single app target.**

## Environment

- MacBook with current Xcode
- Two physical iPhones with UWB (iPhone 11 or later; SE models have no UWB chip). The Simulator has no Bluetooth, so it cannot run the core flow.
- Free Apple ID personal team for signing. Builds expire after 7 days.
- The owner is not an experienced iOS developer. Give exact Xcode steps when something must be done by hand.

## User flow

1. **Onboarding.** Enter first name, pick gender, pick one or more "interested in" options, confirm being 18 or older. Saved on the device.
2. **Home.** A large toggle labelled "Open to a meet cute". Off by default. Turning it on requests Bluetooth permission the first time, starts a 2-hour countdown, and shows a "Nearby" list. The toggle turns itself off when the countdown ends.
3. **Nearby list.** One row per compatible person in range: first name, gender, rough distance label ("very close", "nearby", "in range"). People who fail the filter never appear.
4. **Wave.** Tapping a row opens a sheet with a "Wave" button. The other phone shows "Sam waved" with "Wave back" and "Not now".
5. **Finding.** After both wave, both phones open the finding screen: distance, an arrow toward the other phone, and an "End" button. Ending on either phone closes it on both.

A settings screen holds profile editing, a "reset everything" button, and the debug panel.

## Data model

| Type | Fields | Stored |
| --- | --- | --- |
| `Profile` | `firstName: String`, `gender: Gender`, `interestedIn: Set<Gender>` | On device |
| `Gender` | `woman`, `man` | Enum |
| `Session` | `key` (32 random bytes), `startedAt`, `expiresAt` | Memory only; created at toggle on, wiped at toggle off |
| `NearbyPerson` | `rotatingID`, `firstName`, `gender`, `interestedIn`, `rssi`, `lastSeen` | Memory only; dropped 30 s after last seen |
| `Wave` | `peerID`, `direction` (sent or received), `state` (pending, accepted, declined) | Memory only |

## Matching rule

```swift
func isCompatible(_ me: Profile, _ them: Profile) -> Bool {
    me.interestedIn.contains(them.gender) && them.interestedIn.contains(me.gender)
}
```

- A person who fails the filter is never added to the list.
- A wave can only be sent to someone in the list.
- Finding starts only when one side has sent `wave` and the other has replied `waveBack`.
- A sent wave times out after 2 minutes.
- One finding session at a time per phone. Incoming waves during a session are held, not shown.

## Bluetooth design

Each phone is both a peripheral (advertising) and a central (scanning) while the toggle is on.

### Service and characteristics

Generate four UUIDs once and hard-code them.

| Name | Properties | Contents |
| --- | --- | --- |
| MeetCute service | Advertised | Service UUID only |
| ID characteristic | Read | Current 16-byte rotating ID |
| Profile characteristic | Read | JSON of first name, gender, interested in. Prototype only |
| Handshake characteristic | Write, notify | `wave`, `waveBack`, `decline`, `uwbToken`, `end` |

### Rotating ID

- On toggle on, create a random 32-byte session key.
- Current ID = first 16 bytes of `HMAC-SHA256(key, windowNumber)`, with `windowNumber = floor(unixTime / 600)`. Use CryptoKit.
- A debug switch shortens the window to 60 seconds.
- On toggle off, stop advertising and scanning and erase the key.

### Peripheral role

- `CBPeripheralManager` advertises the service UUID only, with no local name.

### Central role

- `scanForPeripherals(withServices: [serviceUUID])` with duplicates allowed so RSSI keeps updating.
- On first sight of a peripheral: connect, read ID and Profile, subscribe to Handshake, run the filter.
- Keep the connection open only during a wave or finding session; otherwise disconnect after reading.
- Re-read the ID when the window rolls over. A known peripheral with a new ID stays the same row.

### Distance label

Smooth RSSI over the last 5 readings. Starting thresholds, to be tuned:

| Smoothed RSSI | Label |
| --- | --- |
| Above -60 dBm | Very close |
| -60 to -80 dBm | Nearby |
| Below -80 dBm | In range |

### Handshake messages

Small JSON messages with a `type` field. `uwbToken` carries base64 data. If a message exceeds `maximumWriteValueLength`, split it into numbered chunks and reassemble.

### Known design wrinkle to resolve early

Both phones are central and peripheral at once, so each pair can end up with two connections (A to B and B to A). Pick one rule and apply it everywhere, for example: each phone writes handshake messages to the other's peripheral, and receives on its own peripheral's Handshake characteristic. Also decide how a central's connection is tied to the peripheral identity it scanned, since `CBCentral` and `CBPeripheral` identifiers differ. Including the sender's rotating ID in every handshake message is the simplest way.

## UWB finding

1. Check `NISession.deviceCapabilities.supportsPreciseDistanceMeasurement`. If false, fall back to the Bluetooth distance label and no arrow.
2. Create an `NISession` and set its delegate.
3. Archive `session.discoveryToken` with `NSKeyedArchiver` and send it as `uwbToken`.
4. On receiving the peer's token, unarchive as `NIDiscoveryToken`, build `NINearbyPeerConfiguration(peerToken:)`, call `session.run(config)`.
5. In `session(_:didUpdate:)`, read `distance` and `direction` and update the screen.
6. On `end`, on backgrounding, or on session invalidation: call `session.invalidate()` and return to Home.

### Finding screen

- Distance in large type, feet or metres by locale.
- Arrow rotated by the horizontal angle from `direction`. When `direction` is nil, show distance only with the hint "Hold your phone upright and move it slowly".
- Light haptic tick as distance drops below 3 m, 1 m, 0.3 m.

### Expect

- Both apps must be in the foreground; phone-to-phone ranging stops when either is backgrounded.
- Direction only works within a cone, so the arrow comes and goes.
- On some newer iPhones direction may need camera assistance. If direction is always nil on device, try `isCameraAssistanceEnabled = true` on the configuration and add the camera usage string.

## Resolver interface

```swift
protocol ProfileResolver {
    func resolve(peer: PeerHandle) async throws -> Profile?
}
```

- `LocalResolver` (build now): reads the Profile characteristic and filters on the phone.
- `ServerResolver` (later, do not build): sends the rotating ID to a server that filters and returns first name and gender only for compatible people.

## Project setup

### Info.plist keys

| Key | Text |
| --- | --- |
| `NSBluetoothAlwaysUsageDescription` | MeetCute uses Bluetooth to find people nearby who are also open to meeting. |
| `NSNearbyInteractionUsageDescription` | MeetCute uses Nearby Interaction to guide you to someone after you both wave. |
| `NSCameraUsageDescription` | Only if camera assistance is enabled: The camera helps point you toward the other person. No images are saved. |

Optional for background tests only: Background Modes capability with "Uses Bluetooth LE accessories" and "Acts as a Bluetooth LE accessory".

### Suggested files

- `Profile.swift`: profile, gender, compatibility check
- `SessionKey.swift`: key creation and rotating ID
- `BluetoothService.swift`: peripheral and central roles, handshake messages
- `FindingService.swift`: Nearby Interaction session
- `AppModel.swift`: toggle state, timer, nearby list, wave state
- `Views/`: Onboarding, Home, PersonSheet, Finding, Settings, DebugPanel

### Debug panel

Bluetooth state, current rotating ID, seconds to next rotation, raw and smoothed RSSI per peer, Nearby Interaction state, last 50 log lines, switches for the 60-second rotation window and a 2-minute toggle timer.

## Suggested build order

1. Create the Xcode project (or have the owner create it and point you at the folder). Confirm an empty build succeeds with `xcodebuild`.
2. `Profile`, `Gender`, `isCompatible`, `SessionKey` with unit tests. These are the only parts that can be fully tested without phones.
3. Onboarding, Home and Settings views with a stubbed model, so the app runs end to end with fake nearby people.
4. `BluetoothService`: advertise and scan, read ID and Profile, populate the Nearby list. Stop here for a device test (scenarios 1 to 4, 8, 9).
5. Handshake messages and wave flow. Device test (scenarios 5, 6).
6. `FindingService` and the Finding screen. Device test (scenario 7).
7. Debug panel polish and README with the run steps below.

After each device-test stop, ask the owner what they saw and read the debug log before continuing.

## Running on the iPhones (steps for the owner)

1. On each iPhone: Settings, Privacy & Security, Developer Mode, turn on, restart.
2. Plug the iPhone into the MacBook and tap "Trust" on the phone.
3. In Xcode, Signing & Capabilities: tick "Automatically manage signing", choose the personal team, use a unique bundle identifier.
4. Pick the iPhone in Xcode's device menu and press Run.
5. First launch is blocked. On the phone: Settings, General, VPN & Device Management, tap the Apple ID, tap Trust. Run again.
6. Repeat for the second iPhone with a different first name and a compatible profile.

## Test plan

Phones are A and B. The prototype passes when all nine pass.

| # | Scenario | Steps | Pass when |
| --- | --- | --- | --- |
| 1 | Discovery | Compatible profiles, both toggles on, app open, 2 m apart | Each phone lists the other within 10 s |
| 2 | Toggle off | A turns the toggle off | A leaves B's list within 30 s |
| 3 | Filter | A's "interested in" excludes B's gender | Neither lists the other |
| 4 | One-way filter | A is interested in B's gender, B not in A's | Neither lists the other |
| 5 | Mutual wave | A waves, B waves back | Both open the finding screen within 5 s |
| 6 | Decline | A waves, B taps "Not now" | A sees no change; wave times out after 2 min |
| 7 | Finding accuracy | Start 5 m apart, walk together | Distance falls steadily; under 0.5 m when phones touch |
| 8 | ID rotation | Debug window 60 s, watch 3 min | ID changes each minute; B's row for A stays one row |
| 9 | Auto-expire | Debug timer 2 min | Toggle turns off by itself; A leaves B's list |

## Cautions

- **API details here are from memory and were not compiled or run.** Check Core Bluetooth and Nearby Interaction calls against current Apple documentation, especially device capability checks, camera assistance, and background behaviour.
- **The Profile characteristic exposes first name, gender and interested in to any device that connects.** This build is for the owner's own two phones only. Put a visible "prototype, do not distribute" note in the README and the Settings screen.
- iOS throttles Bluetooth advertising in the background and hides it from non-iPhone scanners. Treat background discovery as a measurement, not a requirement.

## After the prototype (context only, not for this session)

1. Add a server and `ServerResolver` so phones broadcast only the rotating ID.
2. Sign-in, age verification, block and report.
3. Push notifications for waves (needs the paid developer membership).
4. Legal review of sexual orientation data handling before outside testers.
5. Settle the name: an app called "MeetCute - Real Approach" is already on the App Store.
6. TestFlight and a small venue test.

## First message to send in the Claude Code session

> Read MEETCUTE_HANDOFF.md, then tell me your plan for steps 1 to 3 of the build order and anything in the spec you'd change before starting. Don't write code until I confirm.
