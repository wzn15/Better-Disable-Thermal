#!/system/bin/sh
# Better Disable Thermal v2.0.0 - Early boot (post-fs-data) stage
# Safe for Android 13+ VINTF: does NOT stop AIDL/HIDL HALs before boot_completed.

MODDIR="${0%/*}"
[ -f "$MODDIR/common/thermal_core.sh" ] || exit 0
. "$MODDIR/common/thermal_core.sh"

bdt_load_config
bdt_is_module_active "$MODDIR" || exit 0

# Anti-bootloop / anti-panic guard: auto-disable if previous boot crashed/panicked
bdt_boot_guard_check "$MODDIR" || exit 0

bdt_log "=== post-fs-data starting (Android $(getprop ro.build.version.release 2>/dev/null), kernel $(uname -r 2>/dev/null)) ==="

# Apply early thermal-disable properties before vendor daemons initialize
bdt_apply_props

# Bind-mount neutralized configs for non-/system partitions (/odm, /product, /system_ext, /my_product)
BIND_LIST="$MODDIR/bind_overlay/mounts.list"
if [ -f "$BIND_LIST" ] && [ "${NEUTRALIZE_VENDOR_CONFIGS:-1}" -eq 1 ]; then
    while IFS='|' read -r src dst || [ -n "$src" ]; do
        [ -f "$src" ] && [ -f "$dst" ] || continue
        bdt_copy_selinux_ctx "$dst" "$src"
        mount -o bind "$src" "$dst" 2>/dev/null && bdt_log "Bind-mounted $dst"
    done < "$BIND_LIST"
fi

# Fallback bind-mount if a KernelSU/APatch variant did not overlay system/vendor onto /vendor
if [ -d "$MODDIR/system/vendor/etc" ] && [ "${NEUTRALIZE_VENDOR_CONFIGS:-1}" -eq 1 ]; then
    old_ifs="$IFS"
    IFS='
'
    for src in $(find "$MODDIR/system/vendor/etc" -type f 2>/dev/null); do
        IFS="$old_ifs"
        rel="${src#$MODDIR/system}"
        dst="$rel"
        [ -f "$dst" ] || continue
        first_line="$(head -n 1 "$dst" 2>/dev/null)"
        case "$first_line" in
            *"Better Disable Thermal"*|*'{"Sensors":[]'*)
                ;; # Already overlaid by root manager
            *)
                bdt_copy_selinux_ctx "$dst" "$src"
                mount -o bind "$src" "$dst" 2>/dev/null && bdt_log "Fallback bind-mount $dst"
                ;;
        esac
    done
    IFS="$old_ifs"
fi

bdt_log "=== post-fs-data finished (HAL/daemon stops deferred until boot_completed) ==="
exit 0
