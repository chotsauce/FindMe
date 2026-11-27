import Foundation

/// The in-app copies of docs/TERMS_DRAFT.md and docs/PRIVACY_DRAFT.md.
/// Drafts for a lawyer to review. Keep the two places in step.
enum LegalText {
    static let version = "draft-1"

    static let terms = """
# Terms of Service

DRAFT. Not reviewed by a lawyer. Do not rely on this text. Items in [BRACKETS] must be filled in.

Last updated: [DATE]

## 1. What this is

MeetCute is an app from [COMPANY NAME] ("we") that lets adults who are physically near each other signal that they are open to meeting. By using the app you agree to these terms. If you do not agree, do not use the app.

## 2. Who can use it

You must be at least 18 years old. You must give your real first name and describe yourself truthfully. You may not use the app if the law where you are forbids it.

## 3. What the app does and does not do

The app shows your first name to compatible people nearby while your toggle is on, lets two people wave at each other, and after a mutual wave lets them agree to swap a short bio, swap a live selfie, or be guided toward each other.

We do not run background checks. We do not verify anyone's identity, age, intentions or criminal history. The "real face" check on a selfie only confirms that a face was in front of the sending phone when the photo was taken. It does not confirm who that person is, and it can be defeated by someone using a modified app.

## 4. Meeting people is at your own risk

You alone decide whether to wave, what to share, and whether to meet. Meeting someone you do not know carries risk. Meet in a public place, tell someone you trust, and leave if you feel uncomfortable. You can end a connection or a meeting in the app at any time. In an emergency contact local emergency services.

## 5. How you must behave

You must not harass, threaten, stalk, deceive or harm anyone; pretend to be someone else; use the app if you are under 18; share someone's selfie or bio outside the app; photograph or record another person's selfie; use the app for commercial solicitation; or tamper with the app, modify it, or try to read other people's data.

## 6. Your content

Your first name, bio and selfies remain yours. You give us and the person you share with permission to transmit and display them as the app describes. Selfies are meant to be seen once and not kept, but we cannot prevent another person from capturing their screen by other means.

## 7. Blocking and removal

You can leave a connection or block a person at any time. We may suspend or end anyone's access if we believe they have broken these terms or put someone at risk.

## 8. No guarantees

The app is provided as is. We do not promise that it will work at all times, that distance or direction readings are accurate, that you will meet anyone, or that the people you meet are who they say they are.

## 9. Limit of our liability

To the fullest extent the law allows, [COMPANY NAME] is not liable for the conduct of any user, online or in person, or for indirect or consequential losses. Where liability cannot be excluded it is limited to [AMOUNT]. Nothing here limits liability that cannot legally be limited.

## 10. Disputes

These terms are governed by the law of [STATE OR COUNTRY]. [DISPUTE RESOLUTION CLAUSE TO BE DECIDED WITH COUNSEL.]

## 11. Changes

We may update these terms. If the change is significant we will ask you to accept them again in the app.

## 12. Contact

[CONTACT EMAIL]
"""

    static let privacy = """
# Privacy Policy

DRAFT. Not reviewed by a lawyer. Do not rely on this text. Items in [BRACKETS] must be filled in.

Last updated: [DATE]

## The short version

This version of MeetCute has no accounts and no server. Your information stays on your phone, except for what your phone sends directly to other nearby phones over Bluetooth as described below. [COMPANY NAME] does not receive or store it.

## What is kept on your phone

Your first name, gender, who you are looking for, your short bio, your settings, and the name and code of an event you have joined. Deleting the app, or choosing Reset everything in Settings, removes all of it.

## What your phone sends to other phones

While your toggle is on, and only then:

- To any nearby phone running the app: your first name, your gender, who you are looking for, and whether you are there for dating or to meet people. Who you are looking for is used to decide who sees whom and is never displayed, but in this version it is technically readable by a nearby device. Because it can reveal sexual orientation, treat it as sensitive.
- To one person, only after you have both waved and both agreed: your bio.
- To one person, only after you have both waved and both agreed: a selfie you take at that moment.
- To one person, after you both agree to meet: the technical tokens that let the two phones measure the distance between them.

Messages between two phones are encrypted so that other devices in range cannot read or forge them.

## Location

The app does not use GPS and does not know or record where you are. It uses Bluetooth to notice nearby phones and Ultra Wideband to measure the distance and direction between two phones that have agreed to meet. Those measurements stay on the two phones and are not stored.

## Camera and face data

The camera is used for three things: to take a live selfie when you agree to swap, to help work out direction on some iPhones when you meet, and to scan an event QR code. For a selfie, the app uses the iPhone's TrueDepth (Face ID) camera to check that a real three-dimensional face is present. That check happens on your phone. The app does not create, store or send a face template or any other biometric identifier, and does not use face data for advertising or identification.

A selfie you receive is held in memory, shown once for ten seconds, and then erased. It is never saved to storage or to your photo library. A selfie you send is not kept on your phone after sending. We cannot prevent the other person from photographing their screen with another device.

## Notifications

Notifications are created on your own phone. Nothing is sent through a notification service operated by us.

## What we do not do

No accounts, no advertising, no analytics, no tracking across apps, no selling or sharing of data, no contact list access, no photo library access.

## Children

The app is for adults only. Do not use it if you are under 18.

## Your choices

Turn the toggle off to stop sharing anything. Edit your profile or reset everything in Settings. Change permissions in the iPhone Settings app.

## Changes

If the app later adds accounts or a server, this policy will change and you will be asked to accept the new version.

## Contact

[CONTACT EMAIL]
"""
}
