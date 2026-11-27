# MeetCute (prototype)

> **Prototype. Do not distribute.** While the toggle is on, this build lets any nearby Bluetooth device read your first name, gender and "interested in". It is for the owner's own two test phones only.

MeetCute lets two people who are both "open to a meet cute" find each other: Bluetooth LE discovers who is nearby, a two-way filter on gender and "interested in" decides who is listed, and after both people wave, Ultra Wideband (Nearby Interaction) shows each phone a distance and an arrow to the other.

The full spec is in [docs/MEETCUTE_HANDOFF.md](docs/MEETCUTE_HANDOFF.md).

## What you need

- A Mac with Xcode 16 or later
- Two iPhones with UWB (iPhone 11 or later, not SE), on iOS 17 or later
- A free Apple ID (builds signed with a free personal team expire after 7 days)

## Run it on the iPhones

1. On each iPhone: Settings, Privacy & Security, Developer Mode, turn on, restart.
2. Open `MeetCute.xcodeproj` in Xcode.
3. In the left sidebar click the blue **MeetCute** project icon, select the **MeetCute** target, open the **Signing & Capabilities** tab.
   - Tick **Automatically manage signing**.
   - **Team**: choose your personal team (add your Apple ID under Xcode, Settings, Accounts if it is not listed).
   - **Bundle Identifier**: change `com.example.MeetCute` to something unique, for example `com.yourname.MeetCute`.
4. Plug the iPhone into the Mac and tap **Trust** on the phone.
5. Pick the iPhone in the device menu at the top of the Xcode window and press **Run** (the play button).
6. The first launch is blocked. On the phone: Settings, General, VPN & Device Management, tap your Apple ID, tap **Trust**. Press Run again.
7. Repeat steps 4 to 6 for the second iPhone. Give it a different first name and a profile that is compatible with the first one.

When the toggle is first turned on, allow Bluetooth. When the first finding session starts, allow Nearby Interaction.

### Trying it without phones

The Simulator has no Bluetooth or UWB. There the app starts in **demo mode**: turning the toggle on lists fake people, a wave is answered after two seconds, one fake person waves at you, and the finding screen shows a simulated approach. Demo mode can also be switched on for a real phone in Settings, Debug panel.

Unit tests (matching rule, rotating ID, message chunking, signal smoothing): Product, Test in Xcode, with a Simulator selected.

## Test plan

Phones are A and B. Keep both apps open and in the foreground.

| # | Scenario | Steps | Pass when |
| --- | --- | --- | --- |
| 1 | Discovery | Compatible profiles, both toggles on, 2 m apart | Each phone lists the other within 10 s |
| 2 | Toggle off | A turns the toggle off | A leaves B's list within 30 s |
| 3 | Filter | A's "interested in" excludes B's gender | Neither lists the other |
| 4 | One-way filter | A is interested in B's gender, B not in A's | Neither lists the other |
| 5 | Mutual wave | A waves, B waves back | Both open the finding screen within 5 s |
| 6 | Decline | A waves, B taps "Not now" | A sees no change; A's "Waved" clears after 2 min |
| 7 | Finding accuracy | Start 5 m apart, walk together | Distance falls steadily; under 0.5 m when phones touch |
| 8 | ID rotation | Debug: 60-second rotation, watch 3 min | ID changes each minute; B's row for A stays one row |
| 9 | Auto-expire | Debug: 2-minute timer, then toggle on | Toggle turns off by itself; A leaves B's list |

If something fails, open Settings, Debug panel on both phones and use **Share log**.

Things to expect:

- Phone-to-phone UWB ranging only works while both apps are in the foreground. Backgrounding the app ends the finding session on both phones.
- The arrow only appears while the other phone is inside a cone in front of yours. If the arrow never appears on newer iPhones, turn on **Camera assistance for direction** in the debug panel on both phones and start a new finding session.
- Editing your profile turns the toggle off. The other phone picks up the change the next time it reads your profile (on first sight, or when the ID rotates).

## How it works

| File | Role |
| --- | --- |
| `Profile.swift` | Profile, gender, `isCompatible`, on-device storage |
| `SessionKey.swift` | Per-session key and the rotating ID (first 16 bytes of HMAC-SHA256 over the time window number) |
| `Handshake.swift` | Wave / waveBack / decline / uwbToken / end messages, chunking and reassembly |
| `BluetoothService.swift` | Peripheral role (advertise, serve ID and Profile, receive handshake writes) and central role (scan, read, send) |
| `ProfileResolver.swift` | `ProfileResolver` protocol and `LocalResolver`. A server-backed resolver can replace it without touching the views |
| `FindingService.swift` | Nearby Interaction session |
| `AppModel.swift` | Toggle, timer, Nearby list, wave rules, demo mode |
| `Views/` | Onboarding, Home, PersonSheet, Finding, Settings, DebugPanel |

Design choices that the spec left open:

- **Two connections per pair.** Each phone *sends* by writing to the other phone's Handshake characteristic and *receives* on its own. Every message carries the sender's current rotating ID, which the receiver matches against the IDs it has read. If the ID is unknown (the sender just rotated or restarted), the receiver re-reads everyone's ID and retries for up to 15 seconds.
- **Handshake is write-only.** The spec listed "write, notify", but with the rule above nothing is ever notified, so the characteristic does not offer it.
- **The advertisement holds the service UUID only.** No local name, no profile data.
- **Declines are silent.** The decliner's phone does send a `decline` message so the waver's phone can drop the connection, but the waver's screen keeps showing "Waved" until the 2-minute timeout, exactly as if nobody answered.
- **No UWB on one phone.** The finding screen still opens and shows the Bluetooth distance label with no arrow.
