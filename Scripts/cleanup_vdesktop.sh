#!/usr/bin/env bash
# Cleanly tear down the isolated `safaritest` virtual macOS desktop, delete the
# hidden test user & ephemeral credentials, and restore macOS Screen Sharing to
# its exact prior state (disabled / unloaded).
#
# SAFETY: Strictly targets `safaritest` only; NEVER touches `milo` (uid 501).

set -euo pipefail

VUSER="safaritest"
MILO_UID="501"

echo "==> [1/6] Checking target user '${VUSER}'..."
if id -u "${VUSER}" >/dev/null 2>&1; then
    VUID="$(id -u "${VUSER}")"
    if [[ "${VUID}" == "${MILO_UID}" || "${VUID}" -lt 502 ]]; then
        echo "FATAL SAFETY GUARD: refusing to touch uid=${VUID}." >&2
        exit 1
    fi

    echo "==> [2/6] Booting out isolated GUI session gui/${VUID}..."
    sudo -n launchctl bootout "gui/${VUID}" 2>/dev/null || true
    sleep 1
    sudo -n pkill -9 -u "${VUSER}" 2>/dev/null || true
    sleep 1

    echo "==> [3/6] Removing '${VUSER}' from com.apple.access_screensharing..."
    sudo -n dseditgroup -o edit -d "${VUSER}" -t user com.apple.access_screensharing 2>/dev/null || true

    echo "==> [4/6] Deleting hidden user '${VUSER}' and home directory..."
    sudo -n sysadminctl -deleteUser "${VUSER}" 2>&1 || true
    if [[ -d "/Users/${VUSER}" ]]; then
        sudo -n rm -rf "/Users/${VUSER}"
    fi
else
    echo "User '${VUSER}' already absent."
fi

echo "==> [5/6] Restoring com.apple.screensharing to disabled/unloaded state..."
sudo -n launchctl bootout system/com.apple.screensharing 2>/dev/null || true
sudo -n launchctl disable system/com.apple.screensharing 2>/dev/null || true

echo "==> [6/6] Stopping local QA HTTP servers & removing ephemeral files..."
for pf in /tmp/vdesktop_http_*.pid; do
    [[ -f "$pf" ]] || continue
    kill "$(cat "$pf")" 2>/dev/null || true
done
rm -f /tmp/safaritest_creds /tmp/vdesktop_ax_helper /tmp/vdesktop_ax_helper.swift /tmp/vdesktop_ax_helper.sha /tmp/vdesktop_http_*
sudo -n rm -f /tmp/vdesktop_*.png 2>/dev/null || true

echo "=== VERIFICATION ==="
echo "Port 5900 listeners: $(sudo -n lsof -nP -iTCP:5900 -sTCP:LISTEN 2>/dev/null | wc -l | tr -d ' ')"
echo "Remaining users: $(dscl . list /Users | grep -v '^_' | tr '\n' ' ')"
echo "DONE: Isolated virtual desktop cleanly removed and Screen Sharing restored."
