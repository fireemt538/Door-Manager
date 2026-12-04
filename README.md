# Door Manager

A SwiftUI iPhone app for controlling Arduino (UNO + Ethernet) garage and door controllers running the
MyDoorOpener-compatible sketch.

- Multiple controllers, each with any number of doors
- Every door tile is the same size; the Open/Close button is pinned to the bottom of the tile
- Whole tile turns red when the door is open and green when it is closed
- Optional photo on each door tile (photo library or camera)
- Confirmation pop-up before opening or closing, with a switch to turn it off in Settings
- Export and import all controllers, doors, photos, and passwords as a JSON file
- Light blue background, with a dark mode switch in Settings
- Optional live RTSP camera pop-up after Close, per door, for a set number of seconds (uses VLCKit)
- "Pull to refresh status" at the bottom of the dashboard
- Duck app icon, blue accent color, iOS 16+

## Build it on GitHub (no Mac needed)

1. Create a new GitHub repository and upload everything in this folder (keep the `.github` folder).
2. Open the **Actions** tab. The **Build Door Manager** workflow runs on every push, or run it by hand with **Run workflow**.
3. When it finishes, open the run and download the **DoorManager-unsigned-ipa** artifact.

The workflow installs [XcodeGen](https://github.com/yonaskolb/XcodeGen), generates the Xcode project from
`project.yml`, compiles the app for the iOS Simulator (a compile check), and builds an unsigned `.ipa` for devices.

### Installing on your iPhone

The `.ipa` is **unsigned**. Apple only lets you run an app after it is signed with your Apple ID or developer account:

- **Free Apple ID:** sideload the `.ipa` with [AltStore](https://altstore.io) or [Sideloadly](https://sideloadly.io). Free-account apps expire after 7 days and need re-signing.
- **Mac with Xcode:** run `brew install xcodegen && xcodegen generate`, open `DoorManager.xcodeproj`, choose your team under Signing, and press Run.
- **Paid developer account:** the workflow can be extended to sign and upload to TestFlight.

Change the bundle ID in `project.yml` (`PRODUCT_BUNDLE_IDENTIFIER`) to something unique to you if signing complains.

## Camera streams (RTSP)

1. Settings > **Show camera after Close** (on by default) and **Stream length** (5 to 120 seconds).
2. Settings > controller > door > **Enable RTSP stream on this door**, then enter the camera address, for example
   `rtsp://user:password@192.168.0.50:554/stream1`. Use **Test stream** to check it.
3. Confirm a **Close** on that door. The stream opens at the top, the door buttons shrink and move to the lower part
   of the screen, and everything returns to normal when the stream times out or you tap the X.

Streaming uses [VLCKit](https://code.videolan.org/videolan/VLCKit) through the `koombea/vlckit-spm` Swift package,
which GitHub downloads during the build. It adds roughly 50 MB or more to the app. Stream addresses can contain the
camera password and are included in exported settings.

### Snapshot mode (no video player)

If live video won't play, set the door's **Camera type** to **Snapshots (HTTP)**. The app fetches a picture about once a
second instead. For a Reolink camera enter just its IP address (for example `192.168.0.100`) plus the username and
password; the app builds Reolink's snapshot address itself. Any other camera can use its full snapshot address.
The login can also go in the **Username** and **Password** boxes for live video, which avoids special-character problems.

## First launch

A controller called **Default Name** is created with the address `192.168.0.102`, port `8090`, and three doors:

| Door | Status pin | Relay pin |
|------|-----------|-----------|
| Overhead Door | 3 (A3) | 6 |
| Walk-In Door | 2 (A2) | 9 |
| East Door | 1 (A1) | 7 |

Open **Settings** (gear icon), tap the controller, and enter the **app password**. It must match `PASSWORD`
in the Arduino sketch. The password is not stored in this repo.
Rename the controller and doors, add photos, and change pins from the same screens.

iOS will ask for **Local Network** permission the first time. Allow it, or the app can't reach the Arduino.

## How it talks to the Arduino

- `GET http://<ip>:8090/` returns XML with each `<status statusPin="N">Opened|Closed</status>` and a `<challengeToken>`.
  The app polls this every 2 seconds.
- To operate a door the app fetches a fresh token, encrypts the password with **AES-256 ECB** (key = token padded
  with zeros to 32 bytes, plaintext = password padded with zeros to 16 bytes), and calls
  `GET /?relayPin=<pin>&password=<hex>`. This is the same scheme the Arduino sketch decrypts.
- Status pins are the analog pin number in the XML (A3 = 3). Relay pins are the digital pin number.

Traffic is plain HTTP on your local network. If you reach the controller from outside your home, use a VPN.

## Project layout

```
project.yml                 XcodeGen project definition
.github/workflows/build.yml GitHub Actions build
DoorManager/
  App/                      App entry point
  Models/                   Controller, Door, export format
  Services/                 Networking, AES, storage, polling
  Views/                    Dashboard, tiles, confirm pop-up, settings
  Assets.xcassets/          App icon (duck), accent color
```

## If the build workflow is missing on GitHub

Dot-folders are often skipped by drag-and-drop uploads. If the **Actions** tab shows no workflow:

1. In your repo choose **Add file > Create new file**.
2. In the name box type `.github/workflows/build.yml` (typing the slashes creates the folders).
3. Paste in the contents of `build.yml` from the top level of this folder, then commit.
