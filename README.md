# ThermalGuard (Zero-Cost iOS Thermal & Battery Health Monitor)

ThermalGuard monitors your iPhone's thermal state (**Normal / Warm / Critical**) and charging status while gaming and charging, helping protect lithium-ion battery health.

## Key Features
- **Normal / Warm / Critical Alerts:** Maps Apple's `ProcessInfo.thermalState` (`Nominal`, `Fair`, `Serious`, `Critical`) into actionable local notifications with anti-spam cooldown and cooling-down debounce.
- **Charging & 80% Heat Guard:** Tailors warnings when plugged into a charger and alerts once per session if the phone is Warm/Critical past 80% charge.
- **Floating Gaming Overlay (PiP):** Uses `AVPictureInPictureController` + `AVSampleBufferDisplayLayer` (with `.mixWithOthers` audio so your game audio keeps playing) to float a live status pill over your game and keep background monitoring active.
- **Lock Screen & Dynamic Island Live Activity:** Shows real-time thermal tier and battery percentage via `ActivityKit` (`ThermalGuardWidget`).

> **Important iOS Platform Note:** Non-jailbroken iOS apps cannot read exact CPU or battery temperatures in °C/°F via public APIs. ThermalGuard uses Apple's official system thermal states instead.

---

## Zero-Cost (\$0) Build & Install Guide (Windows → iPhone)

You do **not** need a Mac or a \$99/year Apple Developer account.

### Step 1: Push This Folder to a Public GitHub Repository
*(Public repositories get unlimited free `macos-latest` GitHub Actions runner minutes.)*

1. Double-click **`gitupload.bat`** (or run `.\gitupload.ps1 "Initial commit"` in PowerShell).
2. On first run, it will:
   - Offer to install Git if not yet installed (`winget install --id Git.Git -e`).
   - Sign in to your GitHub account via GitHub CLI (`gh auth login`).
   - Create a public GitHub repository (default `ThermalGuard`) and push your code.
3. Anytime you edit files later, just double-click **`gitupload.bat`** again to commit, push, and trigger a fresh iOS build.
4. GitHub Actions will automatically run **Build iOS Unsigned IPA**:
   - Generates the Xcode project with `xcodegen`.
   - Runs all unit tests in `ThermalGuardTests` on an iOS Simulator.
   - Builds an unsigned `ThermalGuard.ipa`.

### Step 2: Download `ThermalGuard.ipa`
1. Open your GitHub repository → **Actions** tab → click the latest workflow run.
2. Scroll to **Artifacts** and download **`ThermalGuard-unsigned-ipa`**.
3. Extract `ThermalGuard.ipa` from the downloaded zip.

### Step 3: Sideload onto Your iPhone for Free (Windows)
Choose either free tool with your standard Apple ID (no \$99 developer account needed):

- **Option A — Sideloadly (Fastest first install over USB):**
  1. Install **iTunes** (non-Microsoft Store version) and **iCloud for Windows** (non-Store) if not already installed, plus **Sideloadly** on Windows.
  2. Connect your iPhone to your Windows PC via USB and tap **Trust This Computer** on your iPhone.
  3. Open Sideloadly, drag `ThermalGuard.ipa` into the IPA box, enter your Apple ID, and click **Start**.
- **Option B — SideStore (Best long-term: auto-refreshes over Wi-Fi without PC):**
  1. Follow SideStore's Windows setup once (`sidestore.io`) to install SideStore onto your iPhone.
  2. AirDrop/Files-copy `ThermalGuard.ipa` to your iPhone and open it in **SideStore** to install and auto-refresh every 7 days over Wi-Fi.

### Step 4: Trust & Enable on iPhone (One-Time iOS Setup)
1. **Trust Your Apple ID Profile:** On your iPhone, go to **Settings → General → VPN & Device Management**, tap your Apple ID email, and tap **Trust**.
2. **Enable Developer Mode (iOS 16+):** Go to **Settings → Privacy & Security → Developer Mode**, toggle it **ON**, and restart your iPhone when prompted. Confirm **Turn On** after reboot.

> **Free Apple ID Notes:**
> - Free personal Apple IDs expire sideloaded apps every **7 days** (SideStore/AltStore refresh automatically) and allow up to **3 sideloaded apps**.
> - When prompted about **App Extensions** during install:
>   - **Keep Extensions** to enable the Dynamic Island / Lock Screen Live Activity (uses 2 of your 10 weekly App IDs).
>   - **Remove Extensions** if you are low on App ID slots — the main app, floating PiP gaming overlay, and Normal/Warm/Critical notifications still work 100%.

---

## Quick Verification on Your iPhone
1. Open **ThermalGuard** and tap **Allow** on the notification banner.
2. Open **Settings** (gear icon) → tap **Send Test Notification** to confirm alerts arrive.
3. On the Dashboard, tap **Start Floating PiP Monitor** and switch to a game:
   - Confirm the floating pill stays visible over your game and game audio still plays.
   - Plug in a charger during a heavy game to observe Normal → Warm → Critical transitions and alerts.
