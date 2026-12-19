#!/bin/sh
# Battery setup for the Prism laptop (run as your user; it asks for sudo).
#   power-profiles-daemon   CPU energy preference and platform profile, used by
#                           the Prism battery saver; on battery "balanced" already
#                           leans to power saving. Panel ABM stays off (it shifts
#                           colors and has flickered on this panel).
#   inotify-tools           lets Prism notice camera use without polling
#   sysctl                  no NMI watchdog, fewer disk writeback wakeups
#   Wi-Fi power saving      through NetworkManager (applies on the next connect)
#   background services     remote desktop and VPN daemons no longer start at
#                           boot; start them by hand when needed
# Undo with: power-setup.sh --revert
set -eu

SERVICES="anydesk teamviewerd warp-svc proton.VPN"
PPD_DROPIN=/etc/systemd/system/power-profiles-daemon.service.d/prism.conf
SYSCTL=/etc/sysctl.d/99-prism-power.conf
WIFI=/etc/NetworkManager/conf.d/prism-wifi-powersave.conf

if [ "${1:-}" = "--revert" ]; then
    sudo rm -f "$PPD_DROPIN" "$SYSCTL" "$WIFI"
    sudo systemctl daemon-reload
    sudo sysctl -q kernel.nmi_watchdog=1 vm.dirty_writeback_centisecs=500
    for s in $SERVICES; do sudo systemctl enable "$s" 2>/dev/null || true; done
    echo "Reverted. power-profiles-daemon and inotify-tools stay installed (pacman -Rs to remove)."
    exit 0
fi

sudo pacman -S --needed --noconfirm power-profiles-daemon inotify-tools

# Keep amdgpu panel power saving (ABM) out of the profiles, if this ppd can
exec_line=$(grep -m1 '^ExecStart=' /usr/lib/systemd/system/power-profiles-daemon.service | cut -d= -f2-)
if "${exec_line%% *}" --help-all 2>&1 | grep -q -- --block-action; then
    sudo mkdir -p "$(dirname "$PPD_DROPIN")"
    printf '[Service]\nExecStart=\nExecStart=%s --block-action=amdgpu_panel_power\n' "$exec_line" | sudo tee "$PPD_DROPIN" >/dev/null
fi
sudo systemctl daemon-reload
sudo systemctl enable --now power-profiles-daemon
sudo systemctl restart power-profiles-daemon

printf 'kernel.nmi_watchdog = 0\nvm.dirty_writeback_centisecs = 1500\n' | sudo tee "$SYSCTL" >/dev/null
sudo sysctl -q -p "$SYSCTL"

printf '[connection]\nwifi.powersave = 3\n' | sudo tee "$WIFI" >/dev/null

for s in $SERVICES; do sudo systemctl disable --now "$s" 2>/dev/null || true; done

echo
powerprofilesctl
echo "EPP now: $(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference)"
echo "Done."
