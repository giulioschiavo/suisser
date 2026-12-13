# Suisser

<img src="assets/Preview.png" width="112" height="112" alt="Suisser icon">

**English** · [Italiano](README.it.md)

**[Download Suisser 2.2.1 for Apple Silicon and Intel](https://github.com/giulioschiavo/suisser/releases/download/v2.2.1/Suisser-2.2.1-macOS-universal.zip)** · [Releases](https://github.com/giulioschiavo/suisser/releases)

Suisser is an independent macOS companion for SwissTransfer, created and maintained as a personal project by Giulio Schiavo. This is the first public release. Suisser is not an official Infomaniak product and is not affiliated with or endorsed by Infomaniak or SwissTransfer.

> SwissTransfer is a third-party service. Its website, endpoints, limits, authentication, and availability may change. Read [DISCLAIMER.md](DISCLAIMER.md), [PRIVACY.md](PRIVACY.md), and [SECURITY.md](SECURITY.md) before use.

## Features

- Send one file, one folder, or multiple Finder selections as one ZIP archive.
- Create links using the service limits presented by the app: 15 days and up to 250 downloads.
- Upload large files in multipart chunks, with up to three parts transferred in parallel.
- Download supported SwissTransfer `/d/` and `/dl/` links.
- Save downloads in a selectable folder (the default is `~/Downloads/Suisser`) without moving existing files or overwriting them.
- Keep and search a local CSV transfer history.
- Use Finder selections, the menu bar, a native download window, and a native About window showing the installed version and build.
- Configure the sender email from **Suisser → Sender email…**. The first upload asks for it when it has not been configured.
- Optionally connect supported SwissTransfer links in Chrome through a manually loaded unpacked extension.

The app does not include SwissTransfer account login. SwissTransfer may request a sender email code. The provider may also require an Altcha SHA-256 proof-of-work challenge; Suisser computes it locally without visual puzzles. These steps are controlled by the remote service and may not occur on every transfer.

Suisser uses its own HTTPS web adapter for uploads. It is not an upload wrapper around the separate Swissfer/`swisstransfer` package. A final link is recorded locally only after the remote service confirms the transfer.

![Upload window](docs/screenshots/upload.png)

![Download window](docs/screenshots/download.png)

![Local history](docs/screenshots/history.png)

### Settings and About

<img src="docs/screenshots/settings.png" width="580" alt="Suisser settings">

<img src="docs/screenshots/about.png" width="284" alt="Suisser About panel">

## Requirements and release status

- macOS 13 Ventura or later.
- Python 3.9 or later installed separately. Suisser checks `/opt/homebrew/bin/python3`, `/usr/local/bin/python3`, then `/usr/bin/python3`; no pip packages are required.
- Internet access and, for uploads, a sender email when requested.

The prebuilt app is Universal (`arm64` + `x86_64`) and compiled for macOS 13+. Upload and download behavior has been exercised on Apple Silicon. The Intel slice has been compiled, signed, and inspected, but has not been run on a physical Intel Mac.

This release is ad-hoc signed, not Developer ID signed or notarized, and distributed outside the Mac App Store. macOS may show a first-launch warning. Download from a source you trust and follow [Apple’s official guidance](https://support.apple.com/102445). Do not disable Gatekeeper or remove quarantine attributes as a blanket workaround.

## Install and use

1. Download the Universal ZIP from the link above.
2. Extract `Suisser.app`, move it to `/Applications`, and open it.
3. Choose or drag files and folders. Set your email when prompted, or use **Suisser → Sender email…**.
4. Enter a SwissTransfer email code only when the service asks for one.
5. After a successful upload, the link is copied to the clipboard and written to local history.

Paste a `/d/` or `/dl/` link into the download window. Modern password-protected links may request their password. Legacy password-protected links should be opened on the SwissTransfer website.

## Settings, updates, and Chrome

Settings lets you choose the download folder. Changing it affects future downloads; existing files are not moved.

Update checks are opt-in and off by default. When enabled, Suisser checks the public GitHub latest release once at startup and then every 24 hours while the app is running. It marks the update command in the app menu when a newer release is found; it never downloads or installs an update automatically. The check adds a network request to GitHub when enabled.

The optional Chrome setup guides you through `chrome://extensions`: enable **Developer mode**, choose **Load unpacked**, and select the folder prepared by Suisser. The extension accepts only HTTPS SwissTransfer `/d/` and `/dl/` URLs and opens them in the app. Remove it from Chrome whenever you no longer want the integration.

## Build from source

Install Apple Command Line Tools and Python 3.9+, then run:

```sh
git clone https://github.com/giulioschiavo/suisser.git
cd suisser
python3 scripts/build.py --arch universal
python3 tests/test_upload.py
```

The build produces `build/Suisser.app` and uses ad-hoc signing. See [LICENSE](LICENSE), [DISCLAIMER.md](DISCLAIMER.md), [PRIVACY.md](PRIVACY.md), and [SECURITY.md](SECURITY.md) for the project’s terms and boundaries.
