# SysMonitor

A glass-style system monitor that lives in your Mac's menu bar.

- **Menu bar:** a live mini graph with download and upload speed.
- **CPU and memory:** animated rings plus a CPU history graph.
- **Network:** speed graph, local and public IP, Wi-Fi signal and link speed.
- **Temperature:** hottest sensor, heat status, and fan speed on Macs that have fans.
- **Top processes:** the top 5 apps by CPU or memory, with a button to quit each one.
- **Speed test:** measures your real internet speed with macOS's built-in `networkQuality` tool.
- **Heat alerts:** optional notification when your Mac runs hot.
- **Customize:** 5 themes (including Monochrome), compact mode, update interval, speed unit (MB/s by default, or Mb/s, KB/s), launch at login.

**Requires:** macOS 14 (Sonoma) or later. Works on Apple Silicon and Intel Macs.

## Install (download)

1. Go to the [**Releases**](../../releases/latest) page and download `SysMonitor.zip`.
2. Double-click the zip to unzip it, then drag `SysMonitor.app` into your **Applications** folder.
3. The app is not signed with a paid Apple Developer certificate, so macOS blocks it the first time. Open **Terminal** (press `⌘ Space`, type `Terminal`, press Enter) and run this once:

   ```bash
   xattr -dr com.apple.quarantine /Applications/SysMonitor.app
   ```

4. Open `SysMonitor` from Applications. A small graph with your network speed appears in the menu bar. Click it to open the panel.

> Prefer not to use Terminal? Right-click `SysMonitor.app`, choose **Open**, then click **Open** again. If macOS still refuses, go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

## Build from source (optional)

You need the Xcode Command Line Tools. If you don't have them, run:

```bash
xcode-select --install
```

Then:

```bash
git clone https://github.com/mebmrauf/SysMonitor.git
cd SysMonitor
./build.sh
open build/SysMonitor.app
```

`build.sh` creates a universal app (Apple Silicon and Intel) in the `build` folder. To keep it, copy it to Applications:

```bash
cp -R build/SysMonitor.app /Applications/
```

## Usage

- Click the menu bar item to open the panel. Click the gear to open settings.
- **Launch at login** is in settings. macOS may ask you to approve it in **System Settings → General → Login Items**.
- **Heat alerts** are off by default. Turn them on in settings and allow notifications when macOS asks.
- Quit the app from the panel.

## Notes and privacy

- **Public IP:** the app looks up your public IP address from `api.ipify.org` about every 10 minutes. Nothing else is sent anywhere.
- **Speed test:** uses Apple's servers through macOS's `networkQuality` tool, only when you press **Run test**.
- **Temperature:** read from macOS system sensors in an unofficial way, so it is best-effort and may stop working after a macOS update. Fan speed only shows on Macs with fans.
- **Wi-Fi name:** macOS hides it without location permission, so it may show as "Wi-Fi".
- **Quit button on processes:** sends a normal quit signal. Unsaved work in that app may be lost.

## Uninstall

Quit the app, then:

```bash
rm -rf /Applications/SysMonitor.app
defaults delete com.mebmrauf.sysmonitor
```

## Releasing (maintainers)

Pushing a version tag builds the app on GitHub and publishes it as a release:

```bash
git tag v1.0.0
git push origin v1.0.0
```

## License

MIT, see [LICENSE](LICENSE).
