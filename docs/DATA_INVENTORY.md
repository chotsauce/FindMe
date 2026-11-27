# Data inventory

What the app handles, where it lives, and where it goes. Written to match the code as of this commit, for the lawyer's review and for the App Store privacy questions.

| Data | Stored on the phone | Leaves the phone | Who can receive it | Kept by the receiver |
| --- | --- | --- | --- | --- |
| First name | Yes (UserDefaults) | Yes, while the toggle is on | Any nearby device that connects over Bluetooth | In memory while in range |
| Gender | Yes | Yes, while the toggle is on | Any nearby device that connects | In memory while in range |
| "Looking for" (can reveal sexual orientation) | Yes | Yes, while the toggle is on | Any nearby device that connects. Never displayed | In memory while in range |
| Purpose (dating or meeting people) | Yes | Yes, while the toggle is on | Any nearby device that connects | In memory while in range |
| Bio | Yes | Only after a mutual wave and a mutual agreement, encrypted | One person | In memory until the connection ends |
| Selfie | No | Only after a mutual wave and a mutual agreement, encrypted | One person | In memory until viewed once (10 s) |
| Face geometry (TrueDepth) | No | No | Nobody. Used on-device only to enable the shutter | Not applicable |
| Distance and direction | No | Ranging tokens only, encrypted | One person | Not stored |
| Rotating ID and session public key | Memory only | Yes, while the toggle is on | Any nearby device | Until the session ends |
| Event name and code | Yes, for up to 24 hours | The code determines the Bluetooth service that is advertised | Anyone scanning for that event | Not applicable |
| Settings and debug switches | Yes | No | Nobody | Not applicable |
| Debug log (first names, message types) | Memory only, last 50 lines, Debug builds | Only if the tester taps Share log | Whoever the tester sends it to | Not applicable |

Not collected at all: location, contacts, photos library, device identifiers, analytics, advertising identifiers, accounts, email, phone number, date of birth, payment details.

Third parties: none. No server, no SDKs, no network requests.

Open items for counsel:

1. "Looking for" is technically readable by nearby devices in this serverless version. A server-based design removes that.
2. Age is self-declared.
3. TrueDepth use must be disclosed in the App Store listing and privacy policy.
4. Whether transient on-device face detection triggers state biometric laws.
