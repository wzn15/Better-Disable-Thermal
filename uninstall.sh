#!/system/bin/sh
# Better Disable Thermal v2.0.0 - Cleanup script executed on module uninstall

BDT_DATA_DIR="/data/adb/better_disable_thermal"
LOCKED_LIST="$BDT_DATA_DIR/locked_sysfs.list"
DISABLED_APPS="$BDT_DATA_DIR/disabled_apps.list"

if [ -f "$LOCKED_LIST" ]; then
    while IFS= read -r path || [ -n "$path" ]; do
        [ -e "$path" ] && chmod 0644 "$path" 2>/dev/null || true
    done < "$LOCKED_LIST"
fi

if [ -f "$DISABLED_APPS" ] && command -v pm >/dev/null 2>&1; then
    while IFS= read -r pkg || [ -n "$pkg" ]; do
        [ -n "$pkg" ] && pm enable "$pkg" >/dev/null 2>&1 || true
    done < "$DISABLED_APPS"
fi

command -v cmd >/dev/null 2>&1 && cmd thermalservice reset >/dev/null 2>&1 || true
rm -rf "$BDT_DATA_DIR" 2>/dev/null || true
