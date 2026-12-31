# Deepin Debloat (`deepin-debloat.sh`)

A modular, idempotent, safety-first debloat and privacy script for **Deepin 25 / 27+**. It removes AI features, telemetry, unused preinstalled apps, redundant Linglong packages, extra fonts/dictionaries, leftover `rc` package configs, and unnecessary background services — while protecting core desktop packages and letting you customize what stays.

> **Version:** `1.0.0`  
> **Script location:** `~/Downloads/deepin-debloat.sh`

---

## Quick Start

```bash
# Make executable (if copied to another machine)
chmod +x deepin-debloat.sh

# 1. Read-only system audit (no changes made)
./deepin-debloat.sh --audit

# 2. Preview what --all would do (safe dry-run)
./deepin-debloat.sh --dry-run --all

# 3. Interactive menu (pick modules manually)
./deepin-debloat.sh

# 4. Run all recommended debloat modules
sudo ./deepin-debloat.sh --all
```

---

## Requirements

* Deepin 25 / 27+ (Debian/APT-based, `systemd`)
* `bash` (4+)
* `sudo` / root privileges for `apt-get`, `dpkg`, `systemctl`, and `journalctl` changes (not required for `--audit`, `--dry-run`, or user-only actions)
* Optional: `ll-cli` (Linglong/Linyaps CLI) for the `--linglong` module, and `deepin-immutable-ctl` for immutable-mode detection

---

## Modes & Presets

| Flag | Description |
| :--- | :--- |
| *(no flags)* / `-i`, `--interactive` | Opens an interactive menu to choose modules (`1`–`11`), run all (`A`), audit (`S`), restore (`R`), or quit (`Q`). |
| `--all` | Enables all recommended modules: `--ai`, `--telemetry`, `--bloat-apps`, `--vmware`, `--dicts`, `--fonts`, `--rc-cleanup`, `--services`, `--linglong`, `--user-cleanup`, `--cache`. **Excludes** `--cjk-fonts`. |
| `--audit` | Read-only system scan: OS/kernel, virtualization, immutable mode, target user, RAM, disk, active audio server, AI/ML footprint, bloat candidates, extra dictionary count, leftover `rc` count, service states, and Linglong usage. |
| `--restore` | Unmasks and re-enables services/timers touched by the script and removes its `Hidden=true` overrides in `~/.config/autostart/`. |
| `-n`, `--dry-run` | Simulates all actions and runs `apt-get -s purge` without modifying the system or writing a log file. |
| `-y`, `--yes` | Skips confirmation prompts (useful for unattended runs). |
| `-h`, `--help` | Shows usage help and examples. |

---

## Modules

| Flag | What It Does |
| :--- | :--- |
| `--ai` | Purges `uos-ai`, stops running `uos-ai-assistant` / `uos-ai-clipboard-watcher` processes, deletes `~/.uos-ai`, hides `uos-ai-assistant.autostart.desktop`, and masks `deepin-face.service`. |
| `--telemetry` | Purges `deepin-home`, hides `deepin-login-reminder.desktop`, and masks `coredump-reporter.timer`, `uos-ste-eventd.service`, `uos-ste-eventd-monthly.timer`, `deepin-appstore-checkappupgrade.timer`, `lastore-auto-download.timer`, and `lastore-abort-auto-download.timer`. |
| `--bloat-apps` | Purges `deepin-pc-manager`, `dde-introduction`, `dde-manual-content`, `com.deepin.gomoku`, `com.deepin.lianliankan`, `dde-cooperation`, `deepin-sync-daemon`, `deepin-deepinid-client`, `deepin-home-appstore-daemon`, `deepin-app-store`, plus `dde-printer` and `simple-scan` (unless `--keep-printing` is set). |
| `--vmware` | Purges `open-vm-tools`, `open-vm-tools-desktop`, and `xserver-xorg-video-vmware`, and hides `vmware-user.desktop`. **Auto-skipped if virtualization is detected** (`systemd-detect-virt != none`), unless `--force-vmware` is passed. |
| `--dicts` | Purges installed `myspell-*` and `hunspell-*` spellcheck dictionaries except those listed in `--keep-lang` (default: `en-us`). |
| `--fonts` | Purges extra GB18030 Chinese font packages (`fonts-gb`, `fonts-gb-fs`, `fonts-gb-ht`, `fonts-gb-kt`, `fonts-gb-st`, `fonts-gb-st-super`, `fonts-gb-xbs`). Keeps `fonts-adobe-source-han-cjk` and standard Noto/DejaVu/Liberation fonts. |
| `--cjk-fonts` | Implies `--fonts` and **also** purges `fonts-adobe-source-han-cjk` (~195 MB). Opt-in only — removing this will cause missing-glyph boxes ("tofu") on Chinese/Japanese/Korean text. |
| `--rc-cleanup` | Purges leftover `rc` (removed, config-files-only) APT packages via `dpkg --purge`. |
| `--services` | Masks `xfs_scrub_all.timer`, `deepin-anything-daemon.service`, `deepin-login-sound.service`, `deepin-shutdown-sound.service`, and disables/stops `ModemManager.service`, `tpm2-abrmd.service`, `cups.service`/`.socket`/`.path`, `avahi-daemon.service`/`.socket`, `bluetooth.service`, plus user units `obex.service` and `cn.org.linyaps.preloader.service` (respecting `--keep-*` flags). |
| `--linglong` | Uninstalls `org.deepin.voice.note`, `org.deepin.manual`, `org.deepin.movie`, `org.deepin.reader`, and `org.deepin.album`. Also removes `org.deepin.browser` **only if** another browser (Chrome, Firefox, Chromium, Brave, Vivaldi) is installed or set as default. Runs `ll-cli prune` afterward to remove unused bases/runtimes. |
| `--user-cleanup` | Writes `Hidden=true` overrides in `~/.config/autostart/` (`uos-ai-assistant.autostart.desktop`, `deepin-login-reminder.desktop`, and `vmware-user.desktop` on bare metal) and masks user services `obex.service` and `cn.org.linyaps.preloader.service` (unless `--keep-bluetooth` is set). |
| `--cache` | Runs `apt-get clean`, vacuums systemd journal logs older than 7 days (`journalctl --vacuum-time=7d`), and prints a **read-only** `apt-get -s autoremove` preview. |

---

## Customization Options

| Flag | Default | Effect |
| :--- | :--- | :--- |
| `--keep-lang LIST` | `en-us` | Comma-separated dictionary language codes to keep when running `--dicts` (e.g., `--keep-lang en-us,de,fr`). |
| `--keep-printing` | off | Keeps `dde-printer`, `simple-scan`, and `cups.service`/`.socket`/`.path`. |
| `--keep-bluetooth` | off | Keeps `bluetooth.service` and user `obex.service`. |
| `--keep-avahi` | off | Keeps `avahi-daemon.service`/`.socket` (mDNS / `.local` hostnames and network printer discovery). |
| `--keep-indexing` | off | Keeps `deepin-anything-daemon.service` (background file indexing for File Manager / Grand Search). |
| `--keep-sound-chimes` | off | Keeps `deepin-login-sound.service` and `deepin-shutdown-sound.service`. |
| `--force-vmware` | off | Removes VMware tools even when running inside a VM. |
| `--log FILE` | auto | Custom log path. Defaults to `/var/log/deepin-debloat.log` (as root) or `~/deepin-debloat.log` (as user). |
| `--no-log` | off | Disables writing a log file. |

---

## Usage Examples

```bash
# Inspect the system without changing anything
./deepin-debloat.sh --audit

# Full recommended debloat, keeping printing, Bluetooth, and English + German dicts
sudo ./deepin-debloat.sh --all --keep-printing --keep-bluetooth --keep-lang en-us,de

# Only kill AI, telemetry, and leftover rc configs without prompts
sudo ./deepin-debloat.sh --ai --telemetry --rc-cleanup -y

# Also remove CJK fonts (only if you never view CJK text)
sudo ./deepin-debloat.sh --cjk-fonts

# Preview Linglong cleanup without touching anything
./deepin-debloat.sh --dry-run --linglong

# Write a log to a custom path
sudo ./deepin-debloat.sh --all --log /tmp/my-debloat.log

# Revert masked/disabled services and autostart overrides
sudo ./deepin-debloat.sh --restore
```

---

## What the Script Intentionally Keeps Safe

Even with `--all`, the script **will not purge** these packages because removing them either breaks core desktop components or triggers unsafe dependency cascades:

* **Desktop & theme integrity:** `deepin-desktop-theme`, `deepin-theme-*`, `deepin-wallpapers`, `deepin-livewallpaper-default`, `deepin-default-settings`, `deepin-default-settings-tuning`, `deepin-screensaver`, `xscreensaver-*`
* **Hard-dependency services (masked instead of purged):**
  * `deepin-face` (required by `deepin-authenticate` for login/unlock — `deepin-face.service` is masked instead)
  * `deepin-anything-server` (required by `dde-file-manager` — `deepin-anything-daemon.service` is masked instead)
  * `deepin-ocr` (required by `deepin-screen-recorder` and `libimageeditor6`)
* **Shared media/audio ML libraries:** `libonnxruntime1.21` (used by `libspa-0.2-modules`), `libflite1` and `libpocketsphinx3` (used by `libavfilter9` / `gstreamer1.0-plugins-bad`)
* **Default fonts & English dictionary:** `fonts-adobe-source-han-cjk` (unless `--cjk-fonts`), Noto/DejaVu/Liberation fonts, and `hunspell-en-us` (or whatever you pass to `--keep-lang`)

---

## Important Cautions

1. **Deepin metapackages & `apt autoremove`:**  
   Removing packages like `uos-ai`, `deepin-app-store`, `deepin-pc-manager`, `dde-cooperation`, or `deepin-sync-daemon` will also remove the `deepin-desktop-environment-core` and/or `deepin-desktop-environment-extras` metapackages. This script intentionally **never runs `apt autoremove` automatically** — it only prints a preview. Always review `apt-get -s autoremove` carefully before removing orphaned packages so you don't accidentally strip needed desktop libraries.

2. **Deepin immutable mode (`OSTree`):**  
   If `deepin-immutable-ctl --immutable-status` reports `true`, the script prints a warning and asks for confirmation. Direct `apt`/`dpkg` modifications may not persist across immutable rollbacks/upgrades unless applied via Deepin's immutable tooling (`deepin-immutable-ctl admin exec`) or after disabling immutable mode. User-level overrides (`~/.config/autostart`, `systemctl --user`) and Linglong removals (`ll-cli`) still apply normally.

3. **Run `--dry-run` first on a new machine:**  
   Always test with `--dry-run` (or inspect `--audit`) before running `--all` on a different Deepin version or hardware configuration.

4. **Using `sudo` and target user detection:**  
   When launched with `sudo`, the script automatically detects `SUDO_USER` so per-user changes (`~/.config/autostart/`, `~/.uos-ai`, `systemctl --user`) apply to your desktop user instead of `/root`. If no user D-Bus session is active (e.g., running from a TTY before graphical login), masking user units may print a warning — rerun `--user-cleanup` from inside your desktop session.

5. **What `--restore` can and cannot undo:**  
   `--restore` unmasks and re-enables system/user services and deletes the script's `Hidden=true` autostart override files. It **cannot** automatically reinstall purged APT or Linglong packages — reinstall those manually with `apt install <pkg>` or `ll-cli install <app-id>` if you change your mind.

6. **App Store & system updates:**  
   Removing `deepin-app-store` and masking `lastore-auto-download.timer` disables the GUI store and automatic background downloads. You can still update your system normally via `sudo apt update && sudo apt upgrade` or `ll-cli upgrade`.

7. **Reboot after running:**  
   Some already-running background helpers (such as `deepin-sync-helper`) may remain in memory until the next reboot or logout.

---

## Logs & Idempotency

* The script is **safe to re-run** — it checks what is currently installed before passing anything to `apt-get purge`, `dpkg --purge`, or `ll-cli uninstall`.
* Logs are appended with timestamps to:
  * `/var/log/deepin-debloat.log` (when run with `sudo` / as `root`)
  * `~/deepin-debloat.log` (when run as a regular user)
  * Or any path passed with `--log FILE` (disabled with `--no-log`, `--dry-run`, or `--audit`).
* Every run prints a **before/after RAM and disk usage summary**.

---

## Troubleshooting

* **`Permission denied` or `requires root privileges`:** Re-run with `sudo ./deepin-debloat.sh ...`.
* **`org.deepin.base` duplicate layers still present after `--linglong`:** A remaining Linglong app may still pin that base version. Run `ll-cli list` to see what's left, then `ll-cli prune`.
* **Printing, Bluetooth, or `.local` discovery stopped working:** Run `sudo ./deepin-debloat.sh --restore`, or re-enable only what you need (e.g., `sudo systemctl enable --now bluetooth.service` and `systemctl --user unmask --now obex.service`).
* **Missing glyphs in CJK websites/documents:** If you ran `--cjk-fonts`, reinstall with `sudo apt install fonts-adobe-source-han-cjk`.
* **Audio check:** `--audit` prints the active audio server (`PulseAudio (on PipeWire ...)` is normal on Deepin 27 even if a `pulseaudio` symlink exists).

