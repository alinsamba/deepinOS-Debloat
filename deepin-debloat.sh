#!/usr/bin/env bash
# =============================================================================
# deepin-debloat.sh — Reusable, modular Deepin (25/27+) debloat & privacy tool
# =============================================================================
# Features:
#   - Modular flags (run only what you want, or --all, or interactive menu)
#   - Idempotent: only targets packages/apps/units actually installed or present
#   - Safe by default: never removes desktop themes/wallpapers/default-settings
#     or blindly runs `apt autoremove`
#   - Dry-run mode (--dry-run), read-only audit (--audit), and --restore
#   - Bare-metal detection before removing VMware guest tools
#   - Handles SUDO_USER cleanly for per-user autostart/systemd/Linglong actions
#   - Before/after disk & RAM summary + optional log file
# =============================================================================
set -euo pipefail

VERSION="1.0.0"

# --- Defaults & state ---
DRY_RUN=0
ASSUME_YES=0
DO_AUDIT=0
DO_RESTORE=0
FORCE_VMWARE=0
REMOVE_CJK_FONTS=0
NO_LOG=0
LOG_FILE=""
KEEP_LANGS="en-us"

# Opt-out flags for hardware/desktop services
KEEP_PRINTING=0
KEEP_BLUETOOTH=0
KEEP_AVAHI=0
KEEP_INDEXING=0
KEEP_SOUND_CHIMES=0

# Module toggles
MOD_AI=0
MOD_TELEMETRY=0
MOD_BLOAT_APPS=0
MOD_VMWARE=0
MOD_DICTS=0
MOD_FONTS=0
MOD_RC=0
MOD_SERVICES=0
MOD_LINGLONG=0
MOD_USER=0
MOD_CACHE=0
ANY_MOD=0

# --- Colors (disabled when piped) ---
if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_RED=$'\033[31m'
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_BLUE=$'\033[34m'
  C_CYAN=$'\033[36m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_CYAN=""
fi

# --- Target user detection (works whether run directly or via sudo) ---
TARGET_USER="${SUDO_USER:-$(id -un)}"
TARGET_UID="$(id -u "$TARGET_USER" 2>/dev/null || id -u)"
TARGET_HOME="$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6)"
if [[ -z "$TARGET_HOME" ]]; then
  TARGET_HOME="$HOME"
fi

# --- Package & unit definitions ---
AI_PKGS=(uos-ai)
TELEMETRY_PKGS=(deepin-home)
BLOAT_APP_PKGS=(
  deepin-pc-manager
  dde-introduction
  dde-manual-content
  com.deepin.gomoku
  com.deepin.lianliankan
  dde-cooperation
  deepin-sync-daemon
  deepin-deepinid-client
  deepin-home-appstore-daemon
  deepin-app-store
)
PRINTER_PKGS=(dde-printer simple-scan)
VMWARE_PKGS=(open-vm-tools open-vm-tools-desktop xserver-xorg-video-vmware)
GB_FONT_PKGS=(fonts-gb fonts-gb-fs fonts-gb-ht fonts-gb-kt fonts-gb-st fonts-gb-st-super fonts-gb-xbs)
CJK_FONT_PKGS=(fonts-adobe-source-han-cjk)

LINGLONG_APPS=(
  org.deepin.voice.note
  org.deepin.manual
  org.deepin.movie
  org.deepin.reader
  org.deepin.album
)

USER_AUTOSTART_HIDE=(
  "uos-ai-assistant.autostart.desktop:uos-ai-clipboard-watcher"
  "deepin-login-reminder.desktop:Deepin Login Reminder"
  "vmware-user.desktop:VMware User Agent"
)

USER_MASK_UNITS=(obex.service cn.org.linyaps.preloader.service)

TELEMETRY_MASK_UNITS=(
  coredump-reporter.timer
  uos-ste-eventd.service
  uos-ste-eventd-monthly.timer
  deepin-appstore-checkappupgrade.timer
  lastore-auto-download.timer
  lastore-abort-auto-download.timer
)

AI_MASK_UNITS=(deepin-face.service)

EXTRA_MASK_UNITS=(xfs_scrub_all.timer)
INDEXING_MASK_UNITS=(deepin-anything-daemon.service)
CHIME_MASK_UNITS=(deepin-login-sound.service deepin-shutdown-sound.service)

BASE_DISABLE_UNITS=(ModemManager.service tpm2-abrmd.service)
PRINTING_DISABLE_UNITS=(cups.service cups.socket cups.path)
AVAHI_DISABLE_UNITS=(avahi-daemon.service avahi-daemon.socket)
BLUETOOTH_DISABLE_UNITS=(bluetooth.service)

# --- Logging helpers ---
setup_log() {
  if (( NO_LOG )) || (( DRY_RUN )) || (( DO_AUDIT )); then
    LOG_FILE=""
    return
  fi
  if [[ -z "$LOG_FILE" ]]; then
    if [[ $EUID -eq 0 ]]; then
      LOG_FILE="/var/log/deepin-debloat.log"
    else
      LOG_FILE="$TARGET_HOME/deepin-debloat.log"
    fi
  fi
  touch "$LOG_FILE" 2>/dev/null || LOG_FILE=""
  if [[ -n "$LOG_FILE" ]]; then
    printf '\n=== deepin-debloat v%s started at %s (user=%s, args=%s) ===\n' \
      "$VERSION" "$(date -Is)" "$TARGET_USER" "${ORIG_ARGS[*]:-interactive}" >> "$LOG_FILE"
  fi
}

log_raw() {
  if [[ -n "$LOG_FILE" ]]; then
    printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" >> "$LOG_FILE"
  fi
}

info()    { printf '%s[INFO]%s %s\n' "$C_BLUE" "$C_RESET" "$*"; log_raw "INFO: $*"; }
ok()      { printf '%s[OK]%s   %s\n' "$C_GREEN" "$C_RESET" "$*"; log_raw "OK: $*"; }
warn()    { printf '%s[WARN]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; log_raw "WARN: $*"; }
err()     { printf '%s[ERR]%s  %s\n' "$C_RED" "$C_RESET" "$*" >&2; log_raw "ERR: $*"; }
section() { printf '\n%s%s=== %s ===%s\n' "$C_BOLD" "$C_CYAN" "$*" "$C_RESET"; log_raw "=== $* ==="; }

usage() {
  cat <<EOF
${C_BOLD}deepin-debloat.sh${C_RESET} v${VERSION} — Modular debloat & anti-AI script for Deepin (25/27+)

${C_BOLD}USAGE:${C_RESET}
  ./deepin-debloat.sh [OPTIONS]
  sudo ./deepin-debloat.sh --all
  ./deepin-debloat.sh                 (launches interactive menu)

${C_BOLD}PRESETS & MODES:${C_RESET}
  --all                 Run all recommended modules (excludes --cjk-fonts)
  -i, --interactive     Open interactive module selector menu
  --audit               Read-only scan (disk, RAM, AI, telemetry, Linglong, rc)
  --restore             Re-enable/unmask services & remove autostart overrides
  -n, --dry-run         Simulate changes without modifying anything
  -y, --yes             Skip confirmation prompts

${C_BOLD}MODULES:${C_RESET}
  --ai                  Remove uos-ai, stop AI processes, mask deepin-face, hide AI autostart
  --telemetry           Mask telemetry/crash/update timers & purge deepin-home
  --bloat-apps          Purge PC manager, intro, manuals, games, sync, store, printer, scanner
  --vmware              Purge VMware guest tools (auto-skipped inside a VM unless --force-vmware)
  --dicts               Purge unused myspell/hunspell dicts (keeps --keep-lang)
  --fonts               Purge extra GB18030 fonts (fonts-gb*)
  --cjk-fonts           Also purge fonts-adobe-source-han-cjk (opt-in, ~195 MB)
  --rc-cleanup          Purge leftover 'rc' (removed config-only) apt packages
  --services            Mask/disable unused daemons (ModemManager, CUPS, Avahi, BT, TPM2, etc.)
  --linglong            Uninstall redundant Linglong apps + run ll-cli prune
  --user-cleanup        Apply ~/.config/autostart overrides & mask obex/linyaps preloader
  --cache               Run apt-get clean & vacuum systemd journal (7 days)

${C_BOLD}CUSTOMIZATION:${C_RESET}
  --keep-lang LIST      Comma-separated hunspell/myspell codes to keep (default: en-us)
  --keep-printing       Keep CUPS services and dde-printer / simple-scan
  --keep-bluetooth      Keep bluetooth.service and user obex.service
  --keep-avahi          Keep avahi-daemon (mDNS / .local discovery)
  --keep-indexing       Keep deepin-anything-daemon (background file indexer)
  --keep-sound-chimes   Keep login/shutdown sound services
  --force-vmware        Remove VMware tools even if virtualization is detected
  --log FILE            Custom log file path
  --no-log              Disable writing a log file
  -h, --help            Show this help message

${C_BOLD}EXAMPLES:${C_RESET}
  ./deepin-debloat.sh --audit
  ./deepin-debloat.sh --dry-run --all
  sudo ./deepin-debloat.sh --all --keep-printing --keep-bluetooth --keep-lang en-us,de
  sudo ./deepin-debloat.sh --ai --telemetry --rc-cleanup -y
  sudo ./deepin-debloat.sh --restore
EOF
}

# --- Execution helpers ---
run_cmd() {
  if (( DRY_RUN )); then
    printf '%s[DRY-RUN]%s %s\n' "$C_DIM" "$C_RESET" "$*"
    return 0
  fi
  log_raw "EXEC: $*"
  "$@"
}

run_as_target_user() {
  local cmd_env=()
  local rt_dir="/run/user/$TARGET_UID"
  if [[ -d "$rt_dir" ]]; then
    cmd_env+=("XDG_RUNTIME_DIR=$rt_dir")
  fi
  if [[ -S "$rt_dir/bus" ]]; then
    cmd_env+=("DBUS_SESSION_BUS_ADDRESS=unix:path=$rt_dir/bus")
  fi
  if (( DRY_RUN )); then
    printf '%s[DRY-RUN as %s]%s %s\n' "$C_DIM" "$TARGET_USER" "$C_RESET" "$*"
    return 0
  fi
  if [[ $EUID -eq 0 && "$TARGET_USER" != "root" ]]; then
    runuser -u "$TARGET_USER" -- env "${cmd_env[@]}" "$@"
  else
    env "${cmd_env[@]}" "$@"
  fi
}

need_root() {
  local action="$1"
  if [[ $EUID -ne 0 && $DRY_RUN -eq 0 ]]; then
    err "$action requires root privileges. Re-run with: sudo bash $0 ${ORIG_ARGS[*]}"
    return 1
  fi
  return 0
}

confirm() {
  local prompt="$1"
  if (( ASSUME_YES )) || (( DRY_RUN )); then
    return 0
  fi
  read -r -p "$prompt [y/N] " reply
  [[ "$reply" =~ ^[Yy]([Ee][Ss])?$ ]]
}

check_immutable() {
  if command -v deepin-immutable-ctl >/dev/null 2>&1; then
    local status
    status="$(deepin-immutable-ctl --immutable-status 2>/dev/null || true)"
    if [[ "$status" == *"true"* ]]; then
      warn "Deepin immutable mode is ENABLED ($status)."
      warn "apt/dpkg changes will not persist directly; use 'deepin-immutable-ctl admin exec' or disable immutable mode first."
      if (( ! DRY_RUN && ! DO_AUDIT )); then
        confirm "Continue anyway (user/Linglong/audit steps may still work)?" || exit 1
      fi
    fi
  fi
}

is_installed() {
  local pkg="$1"
  local st
  st="$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null || true)"
  [[ "$st" == "install ok installed" ]]
}

filter_installed() {
  local p
  for p in "$@"; do
    if is_installed "$p"; then
      printf '%s\n' "$p"
    fi
  done
}

collect_unused_dicts() {
  local keep_csv="$1"
  local -a keep_arr=()
  local lang pkg code
  IFS=',' read -r -a keep_arr <<< "${keep_csv,,}"

  while IFS=$'\t' read -r status pkg; do
    [[ "$status" == "install ok installed" ]] || continue
    code="${pkg#hunspell-}"
    code="${code#myspell-}"
    local keep=0
    for lang in "${keep_arr[@]}"; do
      lang="${lang// /}"
      [[ -z "$lang" ]] && continue
      if [[ "$code" == "$lang" ]]; then
        keep=1
        break
      fi
    done
    (( keep )) || printf '%s\n' "$pkg"
  done < <(dpkg-query -W -f='${Status}\t${Package}\n' 'myspell-*' 'hunspell-*' 2>/dev/null | sort -u)
}

has_other_browser() {
  local def_browser=""
  if command -v xdg-settings >/dev/null 2>&1; then
    def_browser="$(run_as_target_user xdg-settings get default-web-browser 2>/dev/null || true)"
    if [[ -n "$def_browser" && "$def_browser" != *"deepin-browser"* && "$def_browser" != *"org.deepin.browser"* ]]; then
      return 0
    fi
  fi
  command -v google-chrome >/dev/null 2>&1 || \
  command -v google-chrome-stable >/dev/null 2>&1 || \
  command -v firefox >/dev/null 2>&1 || \
  command -v chromium >/dev/null 2>&1 || \
  command -v brave-browser >/dev/null 2>&1 || \
  command -v vivaldi >/dev/null 2>&1
}

unit_exists() {
  local unit="$1"
  [[ -e "/etc/systemd/system/$unit" || -e "/usr/lib/systemd/system/$unit" || -e "/lib/systemd/system/$unit" ]]
}

# --- Snapshots for before/after ---
DISK_BEFORE=""
MEM_BEFORE=""
snapshot_metrics() {
  DISK_BEFORE="$(df -h / /var 2>/dev/null || df -h)"
  MEM_BEFORE="$(free -h | awk '/^Mem:/ {print $3 " used / " $2 " total (" $7 " available)"}')"
}

print_summary() {
  section "Summary"
  printf '%sRAM before:%s %s\n' "$C_BOLD" "$C_RESET" "$MEM_BEFORE"
  printf '%sRAM after :%s %s\n' "$C_BOLD" "$C_RESET" \
    "$(free -h | awk '/^Mem:/ {print $3 " used / " $2 " total (" $7 " available)"}')"
  printf '\n%sDisk after:%s\n' "$C_BOLD" "$C_RESET"
  df -h / /var 2>/dev/null || df -h
  if [[ -n "$LOG_FILE" ]]; then
    info "Log written to: $LOG_FILE"
  fi
  if (( ! DRY_RUN && ! DO_AUDIT )); then
    printf '\n%sTip:%s Reboot to clear any remaining background daemons.\n' "$C_YELLOW" "$C_RESET"
  fi
}

# --- Read-only audit ---
do_audit() {
  section "System Audit (Read-Only)"
  grep -E 'PRETTY_NAME=' /etc/os-release 2>/dev/null || true
  printf 'Kernel        : %s\n' "$(uname -r)"
  printf 'Virtualization: %s\n' "$(systemd-detect-virt 2>/dev/null || true)"
  if command -v deepin-immutable-ctl >/dev/null 2>&1; then
    local imm_st
    imm_st="$(deepin-immutable-ctl --immutable-status 2>/dev/null || true)"
    printf 'Immutable     : %s\n' "${imm_st:-unknown}"
  fi
  printf 'Target user   : %s (%s)\n' "$TARGET_USER" "$TARGET_HOME"
  printf 'Memory        : %s\n' "$(free -h | awk '/^Mem:/ {print $3 " used / " $2 " total (" $7 " available)"}')"
  printf 'Audio server  : %s\n' "$(run_as_target_user pactl info 2>/dev/null | awk -F': ' '/Server Name/ {print $2}' || echo unknown)"
  printf '\nDisk usage:\n'
  df -h / /var 2>/dev/null || df -h

  section "AI & ML Footprint"
  local -a ai_found=()
  mapfile -t ai_found < <(filter_installed "${AI_PKGS[@]}" deepin-face deepin-ocr seetaface-models libdtk6ocr libncnn libdnnl3.6 libonnxruntime1.21)
  printf 'Installed AI/ML pkgs (%d): %s\n' "${#ai_found[@]}" "${ai_found[*]:-none}"
  printf 'Running AI processes:\n'
  ps aux | grep -iE 'uos-ai|copilot|iflytek|deepin-face' | grep -v grep || printf '  (none)\n'
  [[ -d "$TARGET_HOME/.uos-ai" ]] && du -sh "$TARGET_HOME/.uos-ai" 2>/dev/null || printf '~/.uos-ai: absent\n'

  section "Candidate Bloat Packages"
  local -a cand=()
  mapfile -t cand < <(filter_installed "${TELEMETRY_PKGS[@]}" "${BLOAT_APP_PKGS[@]}" "${PRINTER_PKGS[@]}" "${VMWARE_PKGS[@]}" "${GB_FONT_PKGS[@]}")
  printf 'Installed candidates (%d): %s\n' "${#cand[@]}" "${cand[*]:-none}"
  printf 'Extra dictionaries (excluding %s): %d\n' "$KEEP_LANGS" "$(collect_unused_dicts "$KEEP_LANGS" | wc -l)"
  printf 'Leftover rc packages: %d\n' "$(dpkg -l | awk '/^rc/ {c++} END {print c+0}')"

  section "Service States"
  local u st
  for u in "${TELEMETRY_MASK_UNITS[@]}" "${AI_MASK_UNITS[@]}" "${INDEXING_MASK_UNITS[@]}" \
           "${EXTRA_MASK_UNITS[@]}" "${BASE_DISABLE_UNITS[@]}" "${PRINTING_DISABLE_UNITS[@]}" \
           "${AVAHI_DISABLE_UNITS[@]}" "${BLUETOOTH_DISABLE_UNITS[@]}"; do
    unit_exists "$u" || continue
    st="$(systemctl is-enabled "$u" 2>/dev/null || true)"
    [[ -z "$st" ]] && st="unknown"
    printf '  %-40s %s\n' "$u" "$st"
  done

  section "Linglong Usage"
  if command -v ll-cli >/dev/null 2>&1; then
    du -sh /var/lib/linglong 2>/dev/null || true
    ll-cli list 2>/dev/null || true
  else
    printf 'll-cli not installed.\n'
  fi
}

# --- Restore mode ---
do_restore() {
  section "Restoring Masked/Disabled Services & User Autostart Overrides"
  local need_sys=1
  if ! need_root "System service restore"; then
    need_sys=0
  fi

  if (( need_sys )); then
    local -a unmask_list=("${TELEMETRY_MASK_UNITS[@]}" "${AI_MASK_UNITS[@]}" "${INDEXING_MASK_UNITS[@]}" "${CHIME_MASK_UNITS[@]}" "${EXTRA_MASK_UNITS[@]}")
    local u
    for u in "${unmask_list[@]}"; do
      unit_exists "$u" || continue
      run_cmd systemctl unmask "$u" || true
      run_cmd systemctl enable --now "$u" 2>/dev/null || true
    done
    for u in "${BASE_DISABLE_UNITS[@]}" "${PRINTING_DISABLE_UNITS[@]}" "${AVAHI_DISABLE_UNITS[@]}" "${BLUETOOTH_DISABLE_UNITS[@]}"; do
      unit_exists "$u" || continue
      run_cmd systemctl enable --now "$u" 2>/dev/null || true
    done
    ok "System services restored (unmasked/re-enabled where present)."
  fi

  local entry fname
  for entry in "${USER_AUTOSTART_HIDE[@]}"; do
    fname="${entry%%:*}"
    if [[ -f "$TARGET_HOME/.config/autostart/$fname" ]] && grep -q '^Hidden=true$' "$TARGET_HOME/.config/autostart/$fname"; then
      run_cmd rm -f "$TARGET_HOME/.config/autostart/$fname"
      ok "Removed autostart override: $fname"
    fi
  done

  local uu
  for uu in "${USER_MASK_UNITS[@]}"; do
    run_as_target_user systemctl --user unmask "$uu" 2>/dev/null || true
    run_as_target_user systemctl --user enable --now "$uu" 2>/dev/null || true
  done
  ok "User services unmasked. Note: purged apt/Linglong packages must be reinstalled manually if needed."
}

# --- Execution modules ---
apply_apt_purges() {
  local -a pkgs=()
  local -a tmp=()

  if (( MOD_AI )); then
    mapfile -t tmp < <(filter_installed "${AI_PKGS[@]}")
    pkgs+=("${tmp[@]}")
  fi
  if (( MOD_TELEMETRY )); then
    mapfile -t tmp < <(filter_installed "${TELEMETRY_PKGS[@]}")
    pkgs+=("${tmp[@]}")
  fi
  if (( MOD_BLOAT_APPS )); then
    mapfile -t tmp < <(filter_installed "${BLOAT_APP_PKGS[@]}")
    pkgs+=("${tmp[@]}")
    if (( ! KEEP_PRINTING )); then
      mapfile -t tmp < <(filter_installed "${PRINTER_PKGS[@]}")
      pkgs+=("${tmp[@]}")
    else
      info "Keeping printer/scanner packages (--keep-printing)."
    fi
  fi
  if (( MOD_VMWARE )); then
    local virt
    virt="$(systemd-detect-virt 2>/dev/null || true)"
    [[ -z "$virt" ]] && virt="unknown"
    if [[ "$virt" == "none" || $FORCE_VMWARE -eq 1 ]]; then
      mapfile -t tmp < <(filter_installed "${VMWARE_PKGS[@]}")
      pkgs+=("${tmp[@]}")
    else
      info "Virtualization detected ($virt); skipping VMware tools (use --force-vmware to override)."
    fi
  fi
  if (( MOD_FONTS )); then
    mapfile -t tmp < <(filter_installed "${GB_FONT_PKGS[@]}")
    pkgs+=("${tmp[@]}")
    if (( REMOVE_CJK_FONTS )); then
      mapfile -t tmp < <(filter_installed "${CJK_FONT_PKGS[@]}")
      pkgs+=("${tmp[@]}")
    fi
  fi
  if (( MOD_DICTS )); then
    mapfile -t tmp < <(collect_unused_dicts "$KEEP_LANGS")
    pkgs+=("${tmp[@]}")
  fi

  # Deduplicate
  if (( ${#pkgs[@]} > 0 )); then
    mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | sort -u)
  fi

  if (( ${#pkgs[@]} == 0 )); then
    ok "No matching installed apt packages to purge."
    return
  fi

  section "APT Package Purges (${#pkgs[@]} packages)"
  info "Packages: ${pkgs[*]}"
  info "Safety note: keeps deepin-desktop-theme, deepin-wallpapers, deepin-default-settings, deepin-screensaver, deepin-face, deepin-ocr, deepin-anything-server."

  if (( DRY_RUN )); then
    apt-get -s purge "${pkgs[@]}"
    return
  fi

  need_root "apt-get purge" || return 1
  if confirm "Purge these ${#pkgs[@]} packages now?"; then
    run_cmd apt-get purge -y "${pkgs[@]}"
    ok "APT purge complete."
  else
    warn "Skipped APT purges."
  fi
}

apply_rc_cleanup() {
  section "Leftover 'rc' Package Config Cleanup"
  local -a rc_pkgs=()
  mapfile -t rc_pkgs < <(dpkg -l | awk '/^rc/ {print $2}')
  if (( ${#rc_pkgs[@]} == 0 )); then
    ok "No leftover 'rc' packages found."
    return
  fi
  info "Found ${#rc_pkgs[@]} leftover config-only packages."
  if (( DRY_RUN )); then
    printf '%s[DRY-RUN]%s dpkg --purge %s\n' "$C_DIM" "$C_RESET" "${rc_pkgs[*]}"
    return
  fi
  need_root "dpkg --purge" || return 1
  if confirm "Purge ${#rc_pkgs[@]} leftover 'rc' package configs?"; then
    run_cmd dpkg --purge "${rc_pkgs[@]}"
    ok "Leftover 'rc' configs purged."
  else
    warn "Skipped 'rc' cleanup."
  fi
}

apply_system_services() {
  section "System Services & Timers"
  local -a mask_units=()
  local -a disable_units=()

  if (( MOD_TELEMETRY )); then
    mask_units+=("${TELEMETRY_MASK_UNITS[@]}")
  fi
  if (( MOD_AI )); then
    mask_units+=("${AI_MASK_UNITS[@]}")
  fi
  if (( MOD_SERVICES )); then
    mask_units+=("${EXTRA_MASK_UNITS[@]}")
    (( KEEP_INDEXING )) || mask_units+=("${INDEXING_MASK_UNITS[@]}")
    (( KEEP_SOUND_CHIMES )) || mask_units+=("${CHIME_MASK_UNITS[@]}")
    disable_units+=("${BASE_DISABLE_UNITS[@]}")
    (( KEEP_PRINTING )) || disable_units+=("${PRINTING_DISABLE_UNITS[@]}")
    (( KEEP_AVAHI )) || disable_units+=("${AVAHI_DISABLE_UNITS[@]}")
    (( KEEP_BLUETOOTH )) || disable_units+=("${BLUETOOTH_DISABLE_UNITS[@]}")
  fi

  if (( ${#mask_units[@]} == 0 && ${#disable_units[@]} == 0 )); then
    return
  fi

  if (( ! DRY_RUN )); then
    need_root "systemctl mask/disable" || return 1
  fi

  local u
  for u in "${mask_units[@]}"; do
    unit_exists "$u" || continue
    run_cmd systemctl stop "$u" 2>/dev/null || true
    run_cmd systemctl mask "$u" 2>/dev/null || true
    ok "Masked: $u"
  done
  for u in "${disable_units[@]}"; do
    unit_exists "$u" || continue
    run_cmd systemctl disable --now "$u" 2>/dev/null || true
    ok "Disabled: $u"
  done
}

apply_user_cleanup() {
  section "User-Level Cleanup ($TARGET_USER)"

  if (( MOD_AI )); then
    info "Stopping any running uos-ai processes for $TARGET_USER..."
    if (( DRY_RUN )); then
      printf '%s[DRY-RUN]%s kill running uos-ai-assistant / uos-ai-clipboard-watcher & rm -rf %s/.uos-ai\n' \
        "$C_DIM" "$C_RESET" "$TARGET_HOME"
    else
      pkill -u "$TARGET_USER" -x uos-ai-assistant 2>/dev/null || true
      pkill -u "$TARGET_USER" -x uos-ai-clipboard-watcher 2>/dev/null || true
      if [[ -d "$TARGET_HOME/.uos-ai" ]]; then
        rm -rf "$TARGET_HOME/.uos-ai"
        ok "Removed $TARGET_HOME/.uos-ai"
      fi
    fi
  fi

  local virt
  virt="$(systemd-detect-virt 2>/dev/null || true)"
  [[ -z "$virt" ]] && virt="unknown"
  local autostart_dir="$TARGET_HOME/.config/autostart"
  if (( ! DRY_RUN )); then
    run_as_target_user mkdir -p "$autostart_dir"
  fi

  local entry fname dname
  for entry in "${USER_AUTOSTART_HIDE[@]}"; do
    fname="${entry%%:*}"
    dname="${entry#*:}"
    if [[ "$fname" == "uos-ai-assistant.autostart.desktop" ]] && (( ! MOD_AI && ! MOD_USER )); then
      continue
    fi
    if [[ "$fname" == "deepin-login-reminder.desktop" ]] && (( ! MOD_TELEMETRY && ! MOD_USER )); then
      continue
    fi
    if [[ "$fname" == "vmware-user.desktop" ]]; then
      if (( ! MOD_VMWARE && ! MOD_USER )); then
        continue
      fi
      if [[ "$virt" != "none" && $FORCE_VMWARE -eq 0 ]]; then
        continue
      fi
    fi
    if (( DRY_RUN )); then
      printf '%s[DRY-RUN]%s Write Hidden=true override: %s/%s\n' "$C_DIM" "$C_RESET" "$autostart_dir" "$fname"
    else
      cat > "$autostart_dir/$fname" <<EOF
[Desktop Entry]
Type=Application
Name=$dname
Hidden=true
EOF
      chown "$TARGET_USER:$TARGET_USER" "$autostart_dir/$fname" 2>/dev/null || true
      ok "Hidden autostart: $fname"
    fi
  done

  if (( MOD_USER || MOD_SERVICES )); then
    local uu
    for uu in "${USER_MASK_UNITS[@]}"; do
      if [[ "$uu" == "obex.service" ]] && (( KEEP_BLUETOOTH )); then
        info "Keeping user obex.service (--keep-bluetooth)."
        continue
      fi
      run_as_target_user systemctl --user mask --now "$uu" 2>/dev/null || \
        warn "Could not mask user unit $uu (no active user D-Bus session?)."
      ok "Masked user unit: $uu"
    done
  fi
}

apply_linglong() {
  section "Linglong Cleanup"
  if ! command -v ll-cli >/dev/null 2>&1; then
    info "ll-cli not installed; skipping."
    return
  fi

  local installed_ll
  installed_ll="$(ll-cli list 2>/dev/null || true)"
  local -a to_remove=()
  local app

  for app in "${LINGLONG_APPS[@]}"; do
    if grep -q "$app" <<< "$installed_ll"; then
      to_remove+=("$app")
    fi
  done

  if grep -q "org.deepin.browser" <<< "$installed_ll"; then
    if has_other_browser; then
      to_remove+=("org.deepin.browser")
    else
      warn "Keeping org.deepin.browser (no alternative browser detected)."
    fi
  fi

  if (( ${#to_remove[@]} == 0 )); then
    ok "No candidate Linglong bloat apps currently installed."
  else
    info "Linglong apps to uninstall: ${to_remove[*]}"
    if confirm "Uninstall ${#to_remove[@]} Linglong apps and prune unused bases/runtimes?"; then
      for app in "${to_remove[@]}"; do
        run_cmd ll-cli uninstall "$app" || warn "Failed to uninstall $app"
      done
    else
      warn "Skipped Linglong uninstalls."
    fi
  fi
  run_cmd ll-cli prune || true
  ok "Linglong prune done."
}

apply_cache_clean() {
  section "Cache & Journal Cleanup"
  if (( ! DRY_RUN )); then
    need_root "apt-get clean / journalctl vacuum" || return 1
  fi
  run_cmd apt-get clean
  if command -v journalctl >/dev/null 2>&1; then
    run_cmd journalctl --vacuum-time=7d
  fi
  info "Review-only autoremove preview (NOT executed automatically):"
  apt-get -s autoremove 2>/dev/null | sed -n '/no longer required:/,/Use .apt autoremove./p' || true
  ok "Cache cleanup complete."
}

# --- Interactive menu ---
interactive_menu() {
  cat <<EOF
${C_BOLD}${C_CYAN}Deepin Debloat v${VERSION} — Interactive Menu${C_RESET}
Select actions (space-separated numbers, e.g. '1 2 3', or 'a' for all recommended):

  1) Remove AI (uos-ai, clipboard watcher, ~/.uos-ai, mask deepin-face)
  2) Telemetry & crash/update timers + deepin-home
  3) Bloat desktop apps (PC manager, intro, manuals, games, sync, store, print/scan)
  4) VMware guest tools (auto-skipped inside a VM)
  5) Unused spellcheck dicts (keeps: $KEEP_LANGS)
  6) Extra Chinese GB18030 fonts (fonts-gb*)
  7) Leftover 'rc' apt config cleanup
  8) Disable/mask unused system services (ModemManager, CUPS, Avahi, BT, TPM2, indexer, chimes)
  9) Linglong bloat apps + ll-cli prune
 10) User autostart overrides + mask obex/linyaps preloader
 11) Clean apt cache & vacuum journal (7d)
  A) Run ALL recommended (1-11)
  S) Read-only Audit only
  R) Restore masked/disabled services & autostart overrides
  Q) Quit
EOF
  read -r -p "Selection: " choice
  case "${choice,,}" in
    q|"") exit 0 ;;
    s) DO_AUDIT=1; return ;;
    r) DO_RESTORE=1; return ;;
    a) enable_all; return ;;
  esac
  local tok
  for tok in $choice; do
    case "$tok" in
      1) MOD_AI=1; ANY_MOD=1 ;;
      2) MOD_TELEMETRY=1; ANY_MOD=1 ;;
      3) MOD_BLOAT_APPS=1; ANY_MOD=1 ;;
      4) MOD_VMWARE=1; ANY_MOD=1 ;;
      5) MOD_DICTS=1; ANY_MOD=1 ;;
      6) MOD_FONTS=1; ANY_MOD=1 ;;
      7) MOD_RC=1; ANY_MOD=1 ;;
      8) MOD_SERVICES=1; ANY_MOD=1 ;;
      9) MOD_LINGLONG=1; ANY_MOD=1 ;;
      10) MOD_USER=1; ANY_MOD=1 ;;
      11) MOD_CACHE=1; ANY_MOD=1 ;;
      *) warn "Ignoring unknown option: $tok" ;;
    esac
  done
  if (( ! ANY_MOD )); then
    err "No valid selections made."
    exit 1
  fi
}

enable_all() {
  MOD_AI=1
  MOD_TELEMETRY=1
  MOD_BLOAT_APPS=1
  MOD_VMWARE=1
  MOD_DICTS=1
  MOD_FONTS=1
  MOD_RC=1
  MOD_SERVICES=1
  MOD_LINGLONG=1
  MOD_USER=1
  MOD_CACHE=1
  ANY_MOD=1
}

# --- Argument parsing ---
ORIG_ARGS=("$@")
LAUNCH_MENU=0
if [[ $# -eq 0 ]]; then
  LAUNCH_MENU=1
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --all)              enable_all ;;
    -i|--interactive)   LAUNCH_MENU=1 ;;
    --audit)            DO_AUDIT=1 ;;
    --restore)          DO_RESTORE=1 ;;
    -n|--dry-run)       DRY_RUN=1 ;;
    -y|--yes)           ASSUME_YES=1 ;;
    --ai)               MOD_AI=1; ANY_MOD=1 ;;
    --telemetry)        MOD_TELEMETRY=1; ANY_MOD=1 ;;
    --bloat-apps)       MOD_BLOAT_APPS=1; ANY_MOD=1 ;;
    --vmware)           MOD_VMWARE=1; ANY_MOD=1 ;;
    --dicts)            MOD_DICTS=1; ANY_MOD=1 ;;
    --fonts)            MOD_FONTS=1; ANY_MOD=1 ;;
    --cjk-fonts)        MOD_FONTS=1; REMOVE_CJK_FONTS=1; ANY_MOD=1 ;;
    --rc-cleanup)       MOD_RC=1; ANY_MOD=1 ;;
    --services)         MOD_SERVICES=1; ANY_MOD=1 ;;
    --linglong)         MOD_LINGLONG=1; ANY_MOD=1 ;;
    --user-cleanup)     MOD_USER=1; ANY_MOD=1 ;;
    --cache)            MOD_CACHE=1; ANY_MOD=1 ;;
    --keep-lang)
      shift
      [[ $# -gt 0 ]] || { err "--keep-lang requires a value (e.g. en-us,de)"; exit 1; }
      KEEP_LANGS="$1"
      ;;
    --keep-printing)    KEEP_PRINTING=1 ;;
    --keep-bluetooth)   KEEP_BLUETOOTH=1 ;;
    --keep-avahi)       KEEP_AVAHI=1 ;;
    --keep-indexing)    KEEP_INDEXING=1 ;;
    --keep-sound-chimes) KEEP_SOUND_CHIMES=1 ;;
    --force-vmware)     FORCE_VMWARE=1 ;;
    --log)
      shift
      [[ $# -gt 0 ]] || { err "--log requires a file path"; exit 1; }
      LOG_FILE="$1"
      ;;
    --no-log)           NO_LOG=1 ;;
    -h|--help)          usage; exit 0 ;;
    *)                  err "Unknown option: $1"; usage; exit 1 ;;
  esac
  shift
done

if (( LAUNCH_MENU && ! DO_AUDIT && ! DO_RESTORE && ! ANY_MOD )); then
  interactive_menu
fi

setup_log
snapshot_metrics

if (( DO_AUDIT )); then
  do_audit
  exit 0
fi

if (( DO_RESTORE )); then
  do_restore
  exit 0
fi

check_immutable

if (( DRY_RUN )); then
  info "Running in DRY-RUN mode — no system or user changes will be made."
fi

# Run selected modules
if (( MOD_AI || MOD_TELEMETRY || MOD_BLOAT_APPS || MOD_VMWARE || MOD_FONTS || MOD_DICTS )); then
  apply_apt_purges
fi
(( MOD_RC ))       && apply_rc_cleanup
if (( MOD_TELEMETRY || MOD_AI || MOD_SERVICES )); then
  apply_system_services
fi
if (( MOD_AI || MOD_TELEMETRY || MOD_VMWARE || MOD_USER || MOD_SERVICES )); then
  apply_user_cleanup
fi
(( MOD_LINGLONG )) && apply_linglong
(( MOD_CACHE ))    && apply_cache_clean

print_summary
