#!/system/bin/sh
# Better Disable Thermal v2.0.0 - late_start service stage (Android 13+)

MODDIR="${0%/*}"
[ -f "$MODDIR/common/thermal_core.sh" ] || exit 0
. "$MODDIR/common/thermal_core.sh"

bdt_load_config
bdt_is_module_active "$MODDIR" || exit 0

bdt_log "=== service.sh starting ==="

# Wait for full Android boot completion (timeout 180s) so VINTF AIDL HALs register cleanly
WAIT_COUNT=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$WAIT_COUNT" -lt 90 ]; do
    sleep 2
    WAIT_COUNT=$((WAIT_COUNT + 1))
done

# Give vendor init scripts a moment to settle
sleep 6

bdt_is_module_active "$MODDIR" || exit 0
BDT_QUIET=0
bdt_apply_all

# Second delayed pass for late-starting OEM daemons (mi_thermald / horae / thermal-hal)
sleep 15
bdt_is_module_active "$MODDIR" || exit 0
BDT_QUIET=0
bdt_apply_all

# Clear boot guard counter only after boot completed + both passes survived cleanly
bdt_boot_guard_clear
bdt_log "Boot guard cleared (boot verified clean)"

# Lightweight quiet background watchdog
if [ "${ENABLE_WATCHDOG:-1}" -eq 1 ]; then
    (
        while true; do
            bdt_load_config
            if ! bdt_is_module_active "$MODDIR" || [ "${ENABLE_WATCHDOG:-1}" -ne 1 ]; then
                bdt_log "Watchdog exiting (module/watchdog disabled)"
                exit 0
            fi

            sleep "${WATCHDOG_INTERVAL:-45}"
            bdt_is_module_active "$MODDIR" || exit 0

            BDT_QUIET=1
            bdt_stop_thermal_services
            bdt_disable_thermal_zones
            bdt_reset_cooling_devices
            bdt_disable_xiaomi_thermal
            bdt_disable_charging_thermal
            bdt_override_thermalservice
        done
    ) >/dev/null 2>&1 &
    bdt_log "Watchdog started (interval=${WATCHDOG_INTERVAL:-45}s, pid=$!)"
fi

exit 0
