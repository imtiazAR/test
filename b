#!/usr/bin/env bash

set -euo pipefail

if (( EUID != 0 )); then
    SUDO="sudo"
else
    SUDO=""
fi

echo "=================================="
echo " Fedora Post Install"
echo "=================================="

# --------------------------------------------------
# Set Battery Limit
# --------------------------------------------------

echo "=========================================================="
echo " Configuring battery charge limits. "
echo "=========================================================="

HWDB_FILE="/etc/udev/hwdb.d/61-battery-local.hwdb"
BATTERY=$(find /sys/class/power_supply -maxdepth 1 -type l -name 'BAT*' -printf '%f\n' -quit)

if [[ -z "$BATTERY" ]]; then
    echo "No battery found. Skipping battery setup."
    echo
else
    echo "Battery detected: $BATTERY"
    echo "Setting charge limit to 40%-50%..."
    echo
    $SUDO mkdir -p /etc/udev/hwdb.d
    $SUDO tee "$HWDB_FILE" >/dev/null <<'EOF'
# Fedora's default UPower battery HWDB rules:
# /usr/lib/udev/hwdb.d/60-upower-battery.hwdb
#
# Local overrides should be placed in:
# /etc/udev/hwdb.d/61-battery-local.hwdb
#
# and add your rules there. To load the new rules execute (as root):
# systemd-hwdb update
# udevadm trigger -v /sys/class/power_supply/BAT
# where BAT is the battery in question.
#
# CHARGE_LIMIT is in tuple format and each of the variables can be disabled by "_" character.
# For example:
# CHARGE_LIMIT=60,80 (charge_control_start_threshold is 60 and charge_control_end_threshold is 80.)
# CHARGE_LIMIT=_,80 (charge_control_start_threshold will be skipped and charge_control_end_threshold is 80.)

battery:*:*:dmi:*
 CHARGE_LIMIT=40,50
EOF

    if $SUDO systemd-hwdb update; then
        echo "systemd-hwdb updated."
        if $SUDO udevadm trigger -v "/sys/class/power_supply/$BATTERY"; then
            echo "udevadm triggered successfully."
            echo "Battery charge limit setup completed."
            echo
        else
            echo "Warning: udevadm trigger failed. Continuing..."
        fi
    else
        echo "Warning: systemd-hwdb update failed. Skipping battery setup."
    fi       
    echo
    echo "HWDB Configuration:"

    if [[ -f "$HWDB_FILE" ]]; then
        cat "$HWDB_FILE"
    fi

    echo
    echo
    echo "Battery Information:"
    if command -v upower &>/dev/null; then
        if upower -b; then
            echo "Battery information retrieved."
            echo
        else
            echo "Warning: Could not retrieve battery information."
        fi

        BATTERY_DEVICE=$(upower -e | grep -m1 '/battery_' || true)

        if [[ -n "$BATTERY_DEVICE" ]] && command -v busctl &>/dev/null; then
            echo
            echo "Working on Preserve Battery Health..."
            if BATTERY_INFO=$(upower -b); then
                if grep -q 'charge-threshold-supported:    yes' <<< "$BATTERY_INFO"; then
                    if grep -q 'charge-threshold-enabled:      yes' <<< "$BATTERY_INFO"; then
                        echo "Charge Threshold is already enabled."
                    else
                        echo "Activating Preserve Battery Health..."
                         if busctl call --system \
                             org.freedesktop.UPower \
                             "$BATTERY_DEVICE" \
                            org.freedesktop.UPower.Device \
                            EnableChargeThreshold b true; then
                            echo "Preserve Battery Health activated."
                        else
                            echo "Warning: Could not activate charge threshold."
                        fi
                    fi
                else
                    echo "Charge Threshold is not supported. Skipping."
                fi
            else
                echo "Warning: Could not retrieve battery information."
            fi
        else
            echo "Warning: Battery device or busctl unavailable."
        fi
    else
        echo "UPower is not installed."
    fi
fi

# --------------------------------------------------
# Configure Fedora mirrors (Limda)
# --------------------------------------------------

echo "Configuring Limda mirror..."

$SUDO mkdir -p /etc/dnf/repos.override.d

$SUDO tee /etc/dnf/repos.override.d/90-limda.repo >/dev/null <<'EOF'
[fedora]
baseurl=https://mirror.limda.net/fedora/linux/releases/$releasever/Everything/$basearch/os/
metalink=

[updates]
baseurl=https://mirror.limda.net/fedora/linux/updates/$releasever/Everything/$basearch/
metalink=
EOF

echo "Limda mirror configured."
echo
