# About This Mac

**English** | [Русский](README.ru.md)

![macOS](https://img.shields.io/badge/macOS-15.0%2B-blue)
![Architecture](https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-lightgrey)
![Swift](https://img.shields.io/badge/Swift-6-orange)
[![License: MIT](https://img.shields.io/badge/License-MIT-green)](LICENSE)
[![Build Status](https://github.com/iTGower/AboutThisMac/actions/workflows/build.yml/badge.svg)](https://github.com/iTGower/AboutThisMac/actions/workflows/build.yml)
![Downloads](https://img.shields.io/github/downloads/ITGower/AboutThisMac/total?style=flat&label=Downloads)

**Your Mac. At a glance.**
A native macOS utility styled after the classic "About This Mac" window, expanded with real-time hardware sensors, live SSD/NVMe SMART temperature telemetry, custom fan curve controls, and deep audio, display, network, and storage diagnostics.

---

## Overview

Get an instant summary of your Mac hardware and software: macOS release & build number, exact model identifier, CPU core count, unified/system memory, GPU with Metal version, connected displays, startup disk, bootloader (`Apple iBoot` / `OpenCore`), and one-click serial number privacy toggle.

<p align="center">
  <img src="screenshots/overview.png" alt="System Overview" width="760">
</p>

---

## Displays

Inspect all connected monitors with native & scaled UI resolutions, refresh rates (60 Hz up to 240 Hz+), physical dimensions, PPI, HDR/EDR headroom, and transport interfaces (`DisplayPort`, `HDMI`, `USB-C`, `Thunderbolt`).

<table>
  <tr>
    <td width="50%"><img src="screenshots/displays-1.png" alt="Primary Display"></td>
    <td width="50%"><img src="screenshots/displays-2.png" alt="High Refresh Rate Display"></td>
  </tr>
</table>

### Display Details Popover

Click any display card to open a detailed specification popover with native resolution, color profile, pixel density, HDR headroom, and Vendor/Model IDs.

<table>
  <tr>
    <td width="50%"><img src="screenshots/displays-popover-1.png" alt="LG 5K Display Details"></td>
    <td width="50%"><img src="screenshots/displays-popover-2.png" alt="240Hz HDR Display Details"></td>
  </tr>
</table>

---

## Storage

Get a clear picture of your connected disks — including installed macOS versions, available space, usage bar, live **SSD/NVMe SMART temperature (`°C`)** badges, **Thunderbolt / USB4 buses**, and mounted disk images.

<table>
  <tr>
    <td width="50%"><img src="screenshots/storage-1.png" alt="Startup Disk"></td>
    <td width="50%"><img src="screenshots/storage-2.png" alt="Internal Apple Fabric SSD"></td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/storage-3.png" alt="External USB Storage"></td>
    <td width="50%"><img src="screenshots/storage-4.png" alt="Secondary macOS Volume"></td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/storage-tb.png" alt="Thunderbolt / USB4 Bus"></td>
    <td width="50%"><img src="screenshots/storage-dmg.png" alt="Mounted Disk Image"></td>
  </tr>
</table>

### Drive Details & SMART Popover

Click any volume to inspect its mount point, file system, bus protocol & speed, BSD identifier, hardware model, firmware revision, serial number, live **NVMe SMART telemetry**, and one-click **Mount/Unmount EFI** controls.

<table>
  <tr>
    <td width="50%"><img src="screenshots/storage-popover-usb.png" alt="USB Drive Details Popover"></td>
    <td width="50%"><img src="screenshots/storage-popover-nvme.png" alt="Apple NVMe SMART Details Popover"></td>
  </tr>
</table>

---

## Audio

Switch output and input devices (`Built-in`, `USB`, `DisplayPort`, `HDMI`, `Bluetooth`), select multi-source hardware inputs (`Line In` / `Mic-In`), adjust volume and stereo balance, change sample rates, and monitor a calibrated `-46...0 dB` live microphone input level meter.

<table>
  <tr>
    <td width="50%"><img src="screenshots/audio-output-1.png" alt="USB Audio Output"></td>
    <td width="50%"><img src="screenshots/audio-output-2.png" alt="USB-C Audio & Sample Rate"></td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/audio-output-3.png" alt="Built-in Mac mini Speakers"></td>
    <td width="50%"><img src="screenshots/audio-output-list.png" alt="Output Device Selector"></td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/audio-input.png" alt="Microphone Live Input Level"></td>
    <td width="50%"><img src="screenshots/audio-input-list.png" alt="Input Device Selector"></td>
  </tr>
</table>

---

## Sensors & Cooling Control

Monitor real-time temperatures across CPU, GPU, Apple SSD, RAM, and Wi-Fi modules alongside live CPU/GPU/Total wattage, temperature history graphs, and custom **4-point fan curve** controls via `FanHelper`.

<table>
  <tr>
    <td width="50%"><img src="screenshots/sensors.png" alt="Thermal Sensors"></td>
    <td width="50%"><img src="screenshots/sensors-power.png" alt="Power & Temperature History"></td>
  </tr>
</table>

<p align="center">
  <img src="screenshots/fan-control.png" alt="Custom 4-Point Fan Curve" width="760">
</p>

---

## Network & Diagnostics

Inspect active Ethernet and Wi-Fi interfaces with human-readable controller chipsets (e.g. `Apple / Broadcom BCM4388 Wi-Fi 6E`), real-time download/upload throughput, live gateway & `1.1.1.1` **Ping / Jitter / Packet Loss** diagnostics, quick DNS switcher, and AirDrop/AWDL status.

<table>
  <tr>
    <td width="50%"><img src="screenshots/network-1.png" alt="Network Throughput & Ping"></td>
    <td width="50%"><img src="screenshots/network-2.png" alt="Ethernet Controller & Quick DNS"></td>
  </tr>
</table>

---

## Bluetooth, USB & Support

View local Bluetooth controller chipset, firmware, MAC address, and paired device battery/RSSI levels, inspect USB host controllers, ACPI ports, and connected USB devices with one-click safe eject, plus export full hardware diagnostic reports (`⌘⇧E`) and check for GitHub updates in the Support tab.

<table>
  <tr>
    <td width="33.3%"><img src="screenshots/bluetooth.png" alt="Bluetooth Controller & Devices"></td>
    <td width="33.3%"><img src="screenshots/usb.png" alt="USB Host Controllers & Devices"></td>
    <td width="33.3%"><img src="screenshots/support.png" alt="Support & System Report Export"></td>
  </tr>
</table>

---

## System Requirements

* **OS:** macOS 15.6 (Sequoia) or later
* **Architecture:** Apple Silicon (M1 / M2 / M3 / M4 and newer) or Intel processors (including OpenCore Hackintosh)

## Installation

1. Go to the **[Releases](../../releases)** page and download the appropriate `.dmg` installer:
   * `About This Mac-vX.X.X-arm64.dmg` — for **Apple Silicon** Macs
   * `About This Mac-vX.X.X-x86_64.dmg` — for **Intel-based** Macs
   * `About This Mac-vX.X.X-universal.dmg` — **Universal** build (compatible with all Macs)
2. Open the downloaded `.dmg` file and drag **About This Mac** into your **Applications** folder.

<p align="center">
  <img src="screenshots/dmg-installer.png" alt="DMG Installer" width="640">
</p>

### First Launch (Gatekeeper)

Because this app is not notarized with a paid Apple Developer certificate, macOS may block it on first launch:
* **Option 1 (System Settings):** Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
* **Option 2 (Terminal):** Remove the quarantine attribute by running:
  ```bash
  xattr -cr "/Applications/About This Mac.app"
  ```

### Microphone Input Level Meter on Hackintosh (AMFI Disabled)

On Hackintosh setups booting with `amfi_get_out_of_my_way=1`, macOS suppresses the microphone permission prompt for ad-hoc signed apps. To grant microphone access manually in Terminal and relaunch the app:

```bash
sqlite3 ~/Library/Application\ Support/com.apple.TCC/TCC.db "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags) VALUES ('kTCCServiceMicrophone', 'com.opusit.About-This-Mac', 0, 2, 4, 1, 0);"
```

## Building from Source

```bash
git clone https://github.com
cd AboutThisMac
chmod +x build.sh
./build.sh
```

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

## Author

**Made by opusiT**
**2026 iTGower** ([@iTGower](https://github.com)) & **2024 Perez987** ([@Perez987](https://github.com))
