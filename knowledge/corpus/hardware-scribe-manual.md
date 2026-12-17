# Kitebase Scribe Hardware Manual

This manual covers setup, stylus maintenance, firmware updates, battery care, and hardware troubleshooting for the Kitebase Scribe e-ink tablet line.

## Hardware Models and SKUs

Kitebase has released two generations of the Scribe tablet. Both run the same KitebaseOS firmware branch and sync handwritten notebooks into any Kitebase workspace over Wi-Fi.

| Model | SKU | Display | Storage | Weight | Frontlight | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Scribe Gen 1 | `KS-100` | 10.3-inch monochrome Carta 1200 (227 PPI) | 32 GB | 390 g | None | Discontinued (firmware supported through Dec 2028) |
| Scribe Gen 2 | `KS-200` | 10.3-inch monochrome Carta 1300 (300 PPI) | 64 GB | 365 g | Warm/cool adjustable LED | Current flagship ($349, includes Scribe Pen) |
| Scribe Folio Case | `KB-FOLIO-10` | Magnetic vegan-leather book cover | n/a | 145 g | n/a | Fits both `KS-100` and `KS-200` |
| Scribe Pen | `KB-PEN-2` | Passive EMR stylus, 4,096 pressure levels, 60-degree tilt, tail eraser | n/a | 18 g | n/a | Compatible with `KS-100` and `KS-200`; no charging required |
| Replacement Nib Pack | `KB-NIB-10` | 10 carbon-felt tips + metal extraction tweezers | n/a | n/a | n/a | Non-returnable once package seal is broken |

The serial number is laser-etched on the bottom edge beside the USB-C port and also appears under **Settings > Device > About**.

## Stylus Nib Replacement and Calibration

The Scribe Pen uses electromagnetic resonance (EMR) technology and never needs a battery or Bluetooth pairing. Because the e-ink glass has a textured paper-like coating, carbon-felt nibs wear down gradually with heavy daily writing—typically after 6 to 10 weeks.

### Signs a Nib Needs Replacing

- Visible mushrooming or flattening at the tip.
- Ink lines appearing slightly before the tip touches the glass (hover-writing / phantom strokes).
- Inconsistent stroke thickness or loss of pressure sensitivity when shading.

### How to Replace the Nib

1. Grip the worn nib gently with the metal tweezers from the `KB-NIB-10` pack and pull straight out without twisting.
2. Insert a fresh nib firmly until it seats flush with the collar (about 2 mm protruding).
3. Never use hard plastic or titanium third-party nibs, which scratch the anti-glare coating and void the display warranty.

### Recalibrating Stylus Pressure and Tilt

If strokes appear offset from the pen tip or tilt shading behaves erratically after a drop or magnetic case swap:

1. Remove any third-party magnetic sleeves or metal desk mats nearby—strong magnets interfere with the EMR digitizer grid under the screen.
2. Open **Settings > Stylus > Digitizer Calibration**.
3. Tap the nine crosshair targets with the pen held at your normal writing angle, then draw three diagonal lines at light, medium, and firm pressure.
4. Tap **Apply Offset**. If hover-writing persists after replacing the nib and calibrating, the internal pen pressure sensor is damaged; contact support with a 10-second video for a warranty replacement.

## Battery Care and Charging

Under typical reading and note-taking (2 hours per day with Wi-Fi syncing once daily and frontlight at 40% on `KS-200`), the 3,200 mAh battery lasts approximately **3 weeks**. Leaving continuous live sync on or keeping the frontlight at 100% reduces battery life to roughly 5–7 days.

- Charge via any USB-C Power Delivery or 5V/2A adapter; a full 0% to 100% charge takes about **2 hours**.
- Optimal operating temperature is 5°C to 35°C (41°F to 95°F). Charging pauses automatically if internal battery temperature exceeds 45°C or drops below 0°C.
- If the tablet is completely drained and unresponsive after months in storage, plug it into a 5V/2A charger for at least **45 minutes** before pressing the power button; e-ink screens freeze their last image when power is lost, so a static screen does not mean the device is on.
- For long-term storage (over 3 months), store the tablet at roughly 50% charge and power it completely off under **Settings > Power > Shut down**.

## Firmware Updates and Wi-Fi Diagnostics

Firmware updates download automatically over Wi-Fi when battery level is above 30% and install on the next reboot. You can trigger a manual check under **Settings > System > Software update**.

The Scribe supports 2.4 GHz and 5 GHz Wi-Fi (`802.11ac`) with WPA2-Personal, WPA3-Personal, and WPA2-Enterprise (`PEAP` / `EAP-TLS` with client certificates uploaded via USB). Captive portals (hotel or airport login screens) are supported via the minimal captive-portal browser introduced in firmware `v3.4`.

If a notebook refuses to sync and displays `SCR-302` (certificate verification error), verify that the device clock under **Settings > Date & Time** is within 5 minutes of UTC, or connect briefly to a non-corporate hotspot to refresh the root CA bundle.

## Soft Restart and Factory Reset

### Soft Restart (Keeps All Local Notes)

Hold the power button on the top-left edge for **12 seconds** until the screen flashes black twice, release, wait 3 seconds, and press the power button once to boot.

### Factory Reset (Erases Local Data)

Back up unsynced notebooks first by connecting to Wi-Fi and confirming the green checkmark in the status bar, or by copying `.kbn` backup files over USB-C Mass Storage mode.

1. Open **Settings > System > Reset > Erase all content and settings**.
2. Enter your 6-digit device PIN to confirm.
3. The tablet wipes local storage, unlinks from your Kitebase account, and reboots to the initial welcome screen.

Pages already synced to your Kitebase workspace are never deleted by a factory reset; signing back in downloads them again. If you forgot your device PIN and cannot unlock the screen, hold **Power + Page-Forward** for 15 seconds to enter Recovery Mode and choose **Wipe & Re-pair** (requires re-authenticating with your Kitebase workspace afterwards).
