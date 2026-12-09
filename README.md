# About This Mac

**English** | [Русский](README.ru.md)

![macOS](https://img.shields.io/badge/macOS-15.0%2B-blue)
![Architecture](https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-lightgrey)
![Swift](https://img.shields.io/badge/Swift-6-orange)
[![License: MIT](https://img.shields.io/badge/License-MIT-green)](LICENSE)
[![Build Status](https://github.com/iTGower/AboutThisMac/actions/workflows/build.yml/badge.svg)](https://github.com/iTGower/AboutThisMac/actions/workflows/build.yml)


**Your Mac. At a glance.**

A native macOS utility styled after the classic "About This Mac" window, expanded with real-time hardware sensors, power consumption metrics, custom fan curve controls, and detailed audio/display management.

---

## Screenshots

| System Overview | Displays |
| :---: | :---: |
| ![Overview](screenshots/overview.png) | ![Displays](screenshots/displays.png) |

| Storage | Audio Devices |
| :---: | :---: |
| ![Storage](screenshots/storage.png) | ![Audio](screenshots/audio.png) |

| Sensors & Power | Custom Fan Curve Control |
| :---: | :---: |
| ![Sensors](screenshots/sensors.png) | ![Fan Control](screenshots/fan-control.png) |

| Network | Bluetooth Devices |
| :---: | :---: |
| ![Network](screenshots/network.png) | ![Bluetooth](screenshots/bluetooth.png) |

| Support | Language Switcher |
| :---: | :---: |
| ![Support](screenshots/support.png) | ![Language](screenshots/language.png) |
---

## Features

* **Comprehensive System Overview:** Displays macOS version & build, exact Mac model identifier, CPU cores, RAM type, GPU (Metal version), display resolution, startup disk, bootloader (Apple iBoot), and toggleable serial number visibility.
* **Real-Time Sensors & Power Monitoring:** Live temperature tracking for CPU, GPU, Apple SSD, RAM, Wi-Fi module, and airflow, alongside real-time CPU/GPU/Total wattage metrics and temperature history graphs.
* **Advanced Cooling Control (`FanHelper`):** View live fan RPM and switch between **Auto**, **Manual**, or a customizable **4-point temperature/speed curve**.
* **Audio Device Manager:** Switch input/output devices (Bluetooth, DisplayPort, HDMI, USB, built-in speakers), adjust volume, and inspect device connection details.
* **Bluetooth Manager:** Inspect local Bluetooth controller status & MAC address, paired devices, connection states, battery levels, and signal strength (RSSI).
* **Displays, Storage, Network & Support:** Dedicated tabs for quick hardware diagnostics.
* **Built-in Multi-Language Support:** Instant in-app language switching (English, Français, Deutsch, Italiano, Русский, Español).

## System Requirements

* **OS:** macOS 15.0 (Sequoia) or later
* **Architecture:** Apple Silicon (M1 / M2 / M3 / M4 and newer) or Intel processors

---

## Installation

1. Go to the **[Releases](../../releases)** page and download the appropriate `.dmg` installer:
   * `About This Mac-vX.X.X-arm64.dmg` — for **Apple Silicon** Macs
   * `About This Mac-vX.X.X-x86_64.dmg` — for **Intel-based** Macs
   * `About This Mac-vX.X.X-universal.dmg` — **Universal** build (compatible with all Macs)
2. Open the downloaded `.dmg` file and drag **About This Mac** into your **Applications** folder.

<p align="center">
  <img src="screenshots/dmg-installer.png" alt="DMG Installer" width="600">
</p>

### First Launch (Gatekeeper)
Because this app is not notarized with a paid Apple Developer certificate, macOS may block it on first launch:
* **Option 1 (System Settings):** Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
* **Option 2 (Terminal):** Remove the quarantine attribute by running:
  ```bash
  xattr -cr "/Applications/About This Mac.app"
  ```

---

## Building from Source

You can build the `.dmg` installers locally using the included build script.

### Prerequisites
* Xcode (with macOS 15 SDK)
* Python 3 and `dmgbuild`:
  ```bash
  pip3 install dmgbuild
  ```

### Build Instructions
Clone the repository and execute `build.sh`:

```bash
git clone https://github.com
cd About-This-Mac
chmod +x build.sh

# Build all targets (arm64, x86_64, universal)
./build.sh

# Or build a specific architecture only
./build.sh arm64
```

The compiled `.dmg` packages and `RELEASE_NOTES.md` will be generated inside the `build_output/` directory.

---

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

## Author

**Made by opusiT** **2026 iTGower**([@iTGower](https://github.com/iTGower)) & **2024 Perez987** ([@Perez987](https://github.com/perez987))
