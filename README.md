# MeetCute (prototype)

> **Prototype. Do not distribute.** While the toggle is on, this build lets any nearby Bluetooth device read your first name, gender and "interested in". It is for the owner's own two test phones only.

MeetCute lets two people who are both "open to a meet cute" find each other: Bluetooth LE discovers who is nearby, a two-way filter on gender and "interested in" decides who is listed, and after both people wave they can swap short bios, swap live selfies, or simply agree to meet. When both agree to meet, Ultra Wideband (Nearby Interaction) shows each phone a distance and an arrow to the other.

## The flow

1. **Onboarding.** Welcome, how it works, first name, "I am a ... looking for ...", short bio, ground rules with the 18+ confirmation, then a permission primer.
2. **Toggle.** "Open to a meet cute".
3. **Who you are visible to.** Either everyone nearby with the same purpose ("Dating", which applies the two-way gender filter, or "Meeting people", which does not), or only the guests of an event you have joined.
4. **Nearby.** First names of compatible people in range.
5. **Wave / wave back.** A mutual wave connects the two phones. Nothing else is shared yet.
6. **Connected.** Either person can ask for any of these; each only happens if the other agrees, and "Not now" is silent:
   - **Swap bios.** Both bios are sent at the same moment.
   - **Swap live selfies.** Each person takes a selfie on the spot. The front (TrueDepth / Face ID) camera must be tracking a real three-dimensional face or the shutter stays disabled. The other person's selfie can only be opened after yours has been sent, is shown once for 10 seconds, and is never written to disk. If a screenshot or screen recording happens while it is on screen, the person in the photo gets an alert.
   - **Meet now.** Works without swapping anything, so the first look can be in person.
7. **Finding.** Distance and arrow until either person taps End. The first time someone asks or agrees to meet, a safety screen is shown first.

### Events

A host taps **Host an event**, names it, and chooses what it is for. The app shows a QR code and a 7-character code. Guests tap **Join an event** and scan or type it. The Bluetooth service a phone advertises and scans for is derived from the event code, so guests only discover each other and are invisible to everyone else. An event sets the purpose for all its guests and lapses after 24 hours.

### Safety, blocking and terms

- **Staying safe** is shown before the first meet and kept in Settings.
- **Block** (on a person's sheet and on the connected screen) hides someone and ignores everything they send. With no accounts, a block only lasts until one of you starts a new session.
- **Terms of Service and Privacy Policy** are accepted on the ground-rules step of onboarding and readable in Settings. They are drafts: see `docs/TERMS_DRAFT.md`, `docs/PRIVACY_DRAFT.md` and `docs/DATA_INVENTORY.md`, written for a lawyer to review.

### With the phone in a pocket

The app declares the two Bluetooth background modes, so iOS keeps it advertising and listening after you lock the phone or switch apps, and wakes it when something arrives. It then posts a local notification (no server, no push): someone compatible is nearby, someone waved, both waved, a request to swap or meet, a selfie arrived, the other person left, or the toggle expired.

Limits to expect, all of which need checking on the two phones:

- Finding and selfies need the app open. If a meet is agreed while your phone is away, the notification asks you to open the app and finding starts then.
- Background Bluetooth is slower and less reliable than foreground, especially when **both** phones are locked. Discovery can take much longer than 10 seconds.
- If the app is force-quit from the app switcher, nothing runs until it is opened again.
- The two-hour limit still holds: iOS does not run timers while the app is suspended, so the expiry is also checked every time Bluetooth wakes the app, and an expired phone refuses to hand out its ID or profile.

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

On the last onboarding screen, allow Bluetooth and notifications. Nearby Interaction is asked for at the first finding session, and the camera at the first live selfie.

### Trying it without phones

The Simulator has no Bluetooth or UWB. There the app starts in **demo mode**: turning the toggle on lists fake people, a wave is answered after two seconds, one fake person waves at you, and the finding screen shows a simulated approach. Demo mode can also be switched on for a real phone in Settings, Debug panel.

Unit tests (matching rule, rotating ID, message chunking, signal smoothing): Product, Test in Xcode, with a Simulator selected.

## Test plan

Phones are A and B. Keep both apps open and in the foreground unless the scenario says to lock one.

| # | Scenario | Steps | Pass when |
| --- | --- | --- | --- |
| 1 | Discovery | Compatible profiles, both toggles on, 2 m apart | Each phone lists the other within 10 s |
| 2 | Toggle off | A turns the toggle off | A leaves B's list within 30 s |
| 3 | Filter | A's "interested in" excludes B's gender | Neither lists the other |
| 4 | One-way filter | A is interested in B's gender, B not in A's | Neither lists the other |
| 5 | Mutual wave | A waves, B waves back | Both open the connected screen within 5 s |
| 6 | Decline | A waves, B taps "Not now" | A sees no change; A's "Waved" clears after 2 min |
| 7 | Finding accuracy | Connected, A taps Meet now, B accepts, start 5 m apart, walk together | Both open finding; distance falls steadily; under 0.5 m when phones touch |
| 8 | ID rotation | Debug: 60-second rotation, watch 3 min | ID changes each minute; B's row for A stays one row |
| 9 | Auto-expire | Debug: 2-minute timer, then toggle on | Toggle turns off by itself; A leaves B's list |
| 10 | Bio swap | Connected, A taps Swap bios, B accepts | Each phone shows the other's bio |
| 11 | Silent "Not now" | Connected, A asks for anything, B taps Not now | A keeps seeing "Asked"; it clears after 2 min |
| 12 | Selfie swap | Both agree, both take a selfie | Shutter only enables with a real face in view; each can view the other's once for 10 s; it cannot be reopened |
| 13 | Screenshot alert | B takes a screenshot while A's selfie is on screen | A sees an alert naming B |
| 14 | Selfie orientation | Look at the selfie received in 12 | Upright and not mirrored (tell me if it is rotated) |
| 15 | Pocket: wave | B locks the phone with the toggle on, A waves | B gets a "waved at you" notification |
| 16 | Pocket: nearby | A locks the phone with the toggle on, then B turns its toggle on | A gets an "is nearby" notification (note how long it takes) |
| 17 | Both pocketed | Both toggles on, both phones locked, then walk into range | Record whether either phone notifies, and after how long |
| 19 | Event | A hosts an event and shows the QR code, B scans it, both toggles on | Each lists the other |
| 20 | Event isolation | B leaves the event, both toggles on | Neither lists the other |
| 21 | Typed code | B joins by typing the code instead of scanning | Same as 19 |
| 22 | Meeting people | No event, both set to "Meeting people", profiles that would fail the dating filter | Each lists the other, with no gender shown |
| 23 | Mixed purpose | One on "Dating", one on "Meeting people" | Neither lists the other |
| 24 | Safety screen | First tap on Meet now, or first accept of a meet | "Before you meet" appears once, then never again |
| 25 | Block | A blocks B | B vanishes from A's list and A ignores B until either toggles off and on |
| 18 | Pocket: expiry | Debug: 2-minute timer, toggle on, lock A for 3 min, B looks at its list | A is not listed, or drops off as soon as B's phone tries to read it |

If something fails, open Settings, Debug panel on both phones and use **Share log**. The debug panel only exists in Debug builds, which is what Xcode's Run button installs.

Things to expect:

- Phone-to-phone UWB ranging only works while both apps are in the foreground. Backgrounding the app ends the finding session on both phones.
- On newer iPhones the arrow needs the camera: the phone combines distance changes with camera motion tracking to work out direction. The app turns this on automatically where the phone needs it, asks for camera access at the first meet, and shows no arrow until it has a real direction. Hold the phone upright with the back camera uncovered and sweep it slowly left and right.
- Editing your profile turns the toggle off. The other phone picks up the change the next time it reads your profile (on first sight, or when the ID rotates).

## How it works

| File | Role |
| --- | --- |
| `Profile.swift` | Profile, gender, `isCompatible`, on-device storage |
| `SessionKey.swift` | Per-session key and the rotating ID (first 16 bytes of HMAC-SHA256 over the time window number) |
| `Handshake.swift` | Wave / waveBack / decline / uwbToken / end messages, chunking and reassembly |
| `BluetoothService.swift` | Peripheral role (advertise, serve ID and Profile, receive handshake writes) and central role (scan, read, send) |
| `ProfileResolver.swift` | `ProfileResolver` protocol and `LocalResolver`. A server-backed resolver can replace it without touching the views |
| `Event.swift` | Event codes, QR payload, and the per-event Bluetooth service |
| `LegalText.swift` | In-app copies of the draft Terms and Privacy Policy |
| `Connection.swift` | The connected stage: the request / accept / lapse rules for bio, selfie and meet |
| `SelfieCamera.swift` | Live selfie capture with the TrueDepth real-face check |
| `Notifier.swift` | Local notifications when the app is in the background |
| `FindingService.swift` | Nearby Interaction session |
| `AppModel.swift` | Toggle, timer, Nearby list, wave rules, demo mode |
| `Views/` | Onboarding, Home, PersonSheet, Connected (with selfie capture and viewer), Finding, Settings, DebugPanel |

Design choices that the spec left open:

- **Two connections per pair.** Each phone *sends* by writing to the other phone's Handshake characteristic and *receives* on its own.
- **Messages are encrypted and authenticated.** Each session has a fresh Curve25519 key pair; the public key is served next to the rotating ID. Every message is sealed with ChaCha20-Poly1305 under a key derived by X25519 between the two phones, with both public keys bound in and a per-sender counter. A third device in range cannot read a bio or selfie in transit, cannot send a message in someone else's name, cannot bounce a message back at its sender, and cannot replay a recorded one. If the sender's key is unknown (it just restarted its session), the receiver re-reads everyone and retries for up to 15 seconds.
- **Handshake is write-only.** The spec listed "write, notify", but with the rule above nothing is ever notified, so the characteristic does not offer it.
- **The advertisement holds the service UUID only.** No local name, no profile data.
- **Declines are silent.** "Not now" sends nothing at all, for waves and for every request, so even a modified app on the other phone cannot tell it from no answer.
- **The bio is never broadcast.** The Profile characteristic serves first name, gender and "interested in" only. The bio travels in a handshake message to one person after both agree.
- **What "verified" means for a selfie.** The TrueDepth camera confirms a real 3D face is in front of the phone at capture time. It does not confirm identity, and iOS cannot block screenshots, only report them. These checks run on the sender's phone, so they hold only if the other person is running the real app: someone with a modified app could send any image, keep yours, or suppress the screenshot alert. Closing that needs Apple's App Attest and a server, which is outside this prototype.
- **Selfies are small.** About 480 pixels wide and under 40 KB so they cross Bluetooth in a few seconds; a progress bar shows while sending.
- **No UWB on one phone.** The finding screen still opens and shows the Bluetooth distance label with no arrow.
