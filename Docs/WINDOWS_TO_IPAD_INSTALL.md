# Building & Installing `AtelierStudio.ipa` on Your iPad From Windows

Because native iPadOS apps (Swift, SwiftUI, UIKit, Metal) can only be compiled by Apple's Xcode on macOS, this repository includes a **free GitHub Actions workflow** (`.github/workflows/build-ipa.yml`) that compiles the app in the cloud and packages `AtelierStudio.ipa` for you.

---

## Step 1 — Push This Project to GitHub (From Windows)

Open PowerShell in `l:\PROCREATE REPLICA`:

```powershell
git init
git add .
git commit -m "AtelierStudio initial full iPadOS studio"
git branch -M main
git remote add origin https://github.com/<YOUR_USERNAME>/<YOUR_REPO>.git
git push -u origin main
```

---

## Step 2 — Download `AtelierStudio.ipa` From GitHub Actions

1. Open your GitHub repository in a browser and click the **Actions** tab.
2. Open the latest **Build AtelierStudio (.ipa) & XCTest** workflow run.
3. Once it finishes (green checkmark), scroll down to **Artifacts** and download **`AtelierStudio-iPadOS-IPA`**.
4. Unzip the downloaded archive to extract **`AtelierStudio.ipa`**.

---

## Step 3 — Install `AtelierStudio.ipa` onto Your iPad From Windows

Use **Sideloadly** (free, runs directly on Windows 10/11):

1. Install **iTunes** (non-Microsoft Store version from Apple) and **iCloud for Windows** (if requested by Sideloadly) so Windows recognizes your iPad over USB.
2. Download and open **Sideloadly** on Windows.
3. Connect your iPad to your Windows PC via USB-C/Lightning cable and tap **Trust This Computer** on the iPad.
4. Drag **`AtelierStudio.ipa`** into Sideloadly, enter your **Apple ID** (a standard free Apple ID works for personal 7-day sideloading), and click **Start**.
5. On your iPad, go to **Settings → General → VPN & Device Management**, tap your Apple ID under Developer App, and tap **Trust**.
6. Launch **AtelierStudio** on your iPad and test with your Apple Pencil!

> **Note on Apple Pencil Pro features:** Barrel roll (`rollAngle`) and Squeeze require iPadOS 17.5+ and an Apple Pencil Pro; all other features work on iPadOS 17.0+ with Apple Pencil (1st/2nd gen / USB-C) or touch.
