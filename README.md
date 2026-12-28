# ESP Bootloader for iPhone and Mac

An app that manages the apps on an ESP32 over Bluetooth. It works with devices that run a launcher made with [esp_bootloader](https://github.com/mastashake08/esp_bootloader).

- Find devices nearby and pair with the PIN that the device shows
- See which app is in each slot
- Install an app from a `.bin` file, with progress
- Start, replace and remove apps

![The list of apps on a device, an install in progress, and a started app](docs/iphone.jpg)

One SwiftUI codebase runs natively on iPhone, iPad and Mac.

**Requirements:** iOS 17 or macOS 14, and Xcode 16 or newer to build it.

**Status:** tested with a simulated device, and against the bootloader's own protocol code. It has not been tested over Bluetooth with a physical board yet.

## Run it

1. Open `ESPBootloader.xcodeproj` in Xcode.
2. Under Signing & Capabilities of the ESPBootloader target, choose your team.
3. Choose your iPhone or My Mac at the top of the window, and press Run.

To see the app without hardware, choose **Demo Device** in the device list. The iPhone simulator has no Bluetooth, so the demo is the only device there.

## Install an app on your ESP32

1. Flash a launcher on the device, for example [`examples/launcher`](https://github.com/mastashake08/esp_bootloader/tree/main/examples/launcher).
2. Build the app with `idf.py build`. The file to send is `build/<project>.bin`. For the iPhone, put it in iCloud Drive or send it with AirDrop.
3. Choose the device in the app and enter the PIN that it shows. The example launcher prints the PIN on its serial monitor.
4. Press **Install…** on a slot and choose the file.

Starting an app restarts the device, which ends the connection. To manage the device again, return to its launcher first.

## How it is organized

| Path | Contents |
| --- | --- |
| `BootloaderKit` | A Swift package with the [transfer protocol](https://github.com/mastashake08/esp_bootloader/blob/main/docs/ble-protocol.md), the app image reader and the simulated device. It does not depend on CoreBluetooth. |
| `ESPBootloader` | The app: Bluetooth and the user interface |
| `ESPBootloaderUITests` | A walk through the app with the demo device |

## Test

```sh
swift test --package-path BootloaderKit
xcodebuild test -project ESPBootloader.xcodeproj -scheme ESPBootloader -destination 'platform=macOS'
```

To also run the package against the device's C++ protocol code, build `test/host` in the `esp_bootloader` repository and set `SESSION_BRIDGE` to the path of its `session_bridge` program. GitHub runs all of this on every push.
