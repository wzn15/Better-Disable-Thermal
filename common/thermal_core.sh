#!/system/bin/sh
# Better Disable Thermal v2.0.0 - Hardened POSIX sh library (Android 13+)
# Compatible with Magisk, KernelSU (and forks), and APatch (mksh / ash / toybox sh).
# Designed to neutralize thermal throttling while preventing kernel panics,
# PMIC UVLO brownouts, trip-ordering errors, and VINTF bootloops.

BDT_ID="better_disable_thermal"
BDT_DATA_DIR="/data/adb/better_disable_thermal"
BDT_CONFIG="$BDT_DATA_DIR/config.conf"
BDT_LOG="$BDT_DATA_DIR/bdt.log"
BDT_BOOT_COUNT="$BDT_DATA_DIR/.boot_count"
BDT_STOPPED_LIST="$BDT_DATA_DIR/stopped_services.list"
BDT_LOCKED_LIST="$BDT_DATA_DIR/locked_sysfs.list"
BDT_DISABLED_APPS="$BDT_DATA_DIR/disabled_apps.list"

# Defaults (overridden cleanly by config.conf)
ENABLE_MODULE=1
ENABLE_BOOT_GUARD=1
STOP_THERMAL_DAEMONS=1
STOP_THERMAL_HAL=1
STOP_OEM_DAEMONS=1
DISABLE_OEM_THERMAL_APPS=0
DISABLE_THERMAL_ZONES=1
RESET_COOLING_DEVICES=1
LOCK_SYSFS=1
RAISE_TRIP_POINTS=1
TRIP_TEMP_C=115
OVERRIDE_THERMAL_SERVICE=1
DISABLE_QCOM_THERMAL=1
DISABLE_BCL=0
DISABLE_MTK_THERMAL=1
DISABLE_XIAOMI_THERMAL=1
DISABLE_CHARGING_THERMAL=1
NEUTRALIZE_VENDOR_CONFIGS=1
NEUTRALIZE_JSON_CONFIGS=0
ENABLE_WATCHDOG=1
WATCHDOG_INTERVAL=45
ENABLE_LOGGING=1
BDT_QUIET=0

bdt_init_dirs() {
    mkdir -p "$BDT_DATA_DIR" 2>/dev/null || true
    chmod 0755 "$BDT_DATA_DIR" 2>/dev/null || true
}

bdt_load_config() {
    bdt_init_dirs
    if [ -f "$BDT_CONFIG" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            case "$line" in
                ''|\#*) continue ;;
                *=*)
                    key="${line%%=*}"
                    val="${line#*=}"
                    key="$(printf '%s' "$key" | tr -d ' \t\r')"
                    val="$(printf '%s' "$val" | tr -d ' \t\r')"
                    case "$val" in
                        [0-9]|[0-9][0-9]|[0-9][0-9][0-9])
                            case "$key" in
                                ENABLE_MODULE|ENABLE_BOOT_GUARD|STOP_THERMAL_DAEMONS|\
                                STOP_THERMAL_HAL|STOP_OEM_DAEMONS|DISABLE_OEM_THERMAL_APPS|\
                                DISABLE_THERMAL_ZONES|RESET_COOLING_DEVICES|LOCK_SYSFS|\
                                RAISE_TRIP_POINTS|TRIP_TEMP_C|OVERRIDE_THERMAL_SERVICE|\
                                DISABLE_QCOM_THERMAL|DISABLE_BCL|DISABLE_MTK_THERMAL|\
                                DISABLE_XIAOMI_THERMAL|DISABLE_CHARGING_THERMAL|\
                                NEUTRALIZE_VENDOR_CONFIGS|NEUTRALIZE_JSON_CONFIGS|\
                                ENABLE_WATCHDOG|WATCHDOG_INTERVAL|ENABLE_LOGGING)
                                    eval "$key=$val"
                                    ;;
                            esac
                            ;;
                    esac
                    ;;
            esac
        done < "$BDT_CONFIG"
    fi

    # Clamp TRIP_TEMP_C to sane thermal limits so bad config edits cannot panic drivers
    if [ "$TRIP_TEMP_C" -lt 60 ] 2>/dev/null; then TRIP_TEMP_C=60; fi
    if [ "$TRIP_TEMP_C" -gt 125 ] 2>/dev/null; then TRIP_TEMP_C=125; fi
    if [ "$WATCHDOG_INTERVAL" -lt 15 ] 2>/dev/null; then WATCHDOG_INTERVAL=15; fi
}

bdt_log() {
    [ "${ENABLE_LOGGING:-1}" -eq 1 ] || return 0
    bdt_init_dirs
    if [ -f "$BDT_LOG" ]; then
        size="$(wc -c < "$BDT_LOG" 2>/dev/null || echo 0)"
        if [ "$size" -gt 262144 ] 2>/dev/null; then
            tail -n 250 "$BDT_LOG" > "$BDT_LOG.tmp" 2>/dev/null && mv "$BDT_LOG.tmp" "$BDT_LOG" 2>/dev/null || true
        fi
    fi
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'time')" "$*" >> "$BDT_LOG" 2>/dev/null || true
}

bdt_log_info() {
    [ "${BDT_QUIET:-0}" -eq 1 ] && return 0
    bdt_log "$*"
}

bdt_is_module_active() {
    moddir="$1"
    [ -n "$moddir" ] || moddir="/data/adb/modules/$BDT_ID"
    [ -f "$moddir/disable" ] && return 1
    [ -f "$moddir/remove" ] && return 1
    [ "${ENABLE_MODULE:-1}" -eq 1 ] || return 1
    return 0
}

bdt_boot_guard_check() {
    moddir="$1"
    [ "${ENABLE_BOOT_GUARD:-1}" -eq 1 ] || return 0
    bdt_init_dirs
    count=0
    if [ -f "$BDT_BOOT_COUNT" ]; then
        raw="$(cat "$BDT_BOOT_COUNT" 2>/dev/null | tr -d ' \t\r\n')"
        case "$raw" in
            [0-9]|[0-9][0-9]) count="$raw" ;;
        esac
    fi
    count=$((count + 1))
    printf '%s\n' "$count" > "$BDT_BOOT_COUNT" 2>/dev/null || true
    sync 2>/dev/null || true

    if [ "$count" -ge 2 ]; then
        touch "$moddir/disable" 2>/dev/null || true
        printf '0\n' > "$BDT_BOOT_COUNT" 2>/dev/null || true
        bdt_log "BOOT GUARD TRIPPED: $count consecutive incomplete boots detected. Auto-disabled module to prevent bootloop/panic!"
        return 1
    fi
    return 0
}

bdt_boot_guard_clear() {
    bdt_init_dirs
    printf '0\n' > "$BDT_BOOT_COUNT" 2>/dev/null || true
    sync 2>/dev/null || true
}

bdt_record_unique() {
    file="$1"
    entry="$2"
    [ -n "$entry" ] || return 0
    touch "$file" 2>/dev/null || return 0
    if ! grep -Fxq "$entry" "$file" 2>/dev/null; then
        printf '%s\n' "$entry" >> "$file" 2>/dev/null || true
    fi
}

bdt_to_lower() {
    printf '%s' "$1" | tr 'A-Z' 'a-z'
}

bdt_is_safe_sysfs_file() {
    path="$1"
    [ -f "$path" ] && [ ! -L "$path" ]
}

bdt_write_sysfs() {
    path="$1"
    value="$2"
    lock_after="${3:-$LOCK_SYSFS}"
    bdt_is_safe_sysfs_file "$path" || return 1

    # Only unlock if we know we locked it or it is writable root sysfs
    chmod 0644 "$path" 2>/dev/null || true
    [ -w "$path" ] || return 1

    cur="$(cat "$path" 2>/dev/null)"
    if [ "$cur" = "$value" ]; then
        if [ "$lock_after" -eq 1 ] 2>/dev/null; then
            chmod 0444 "$path" 2>/dev/null && bdt_record_unique "$BDT_LOCKED_LIST" "$path"
        fi
        return 0
    fi

    if printf '%s' "$value" > "$path" 2>/dev/null || printf '%s\n' "$value" > "$path" 2>/dev/null; then
        if [ "$lock_after" -eq 1 ] 2>/dev/null; then
            chmod 0444 "$path" 2>/dev/null && bdt_record_unique "$BDT_LOCKED_LIST" "$path"
        fi
        return 0
    fi
    return 1
}

bdt_find_resetprop() {
    if command -v resetprop >/dev/null 2>&1; then
        command -v resetprop
    elif [ -x /data/adb/magisk/magisk ]; then
        echo "/data/adb/magisk/magisk resetprop"
    elif [ -x /data/adb/ksu/bin/resetprop ]; then
        echo "/data/adb/ksu/bin/resetprop"
    elif [ -x /data/adb/ap/bin/resetprop ]; then
        echo "/data/adb/ap/bin/resetprop"
    else
        echo ""
    fi
}

bdt_copy_selinux_ctx() {
    orig="$1"
    target="$2"
    [ -e "$orig" ] && [ -e "$target" ] || return 0
    ctx=""
    if command -v stat >/dev/null 2>&1; then
        ctx="$(stat -c %C "$orig" 2>/dev/null)"
    fi
    if [ -z "$ctx" ] || [ "$ctx" = "?" ]; then
        ctx="$(ls -Zd "$orig" 2>/dev/null | sed 's/[[:space:]].*//')"
    fi
    case "$ctx" in
        u:object_r:*)
            chcon "$ctx" "$target" 2>/dev/null || true
            ;;
        *)
            chcon u:object_r:vendor_configs_file:s0 "$target" 2>/dev/null || true
            ;;
    esac
}

bdt_is_protected_zone() {
    ztype="$(bdt_to_lower "$1")"
    [ -n "$ztype" ] || return 1
    case "$ztype" in
        *critical*|*shutdown*|*emergency*|*watchdog*|*uvlo*|*ocp*|*ovp*)
            return 0
            ;;
        *bcl*)
            [ "${DISABLE_BCL:-0}" -eq 1 ] && return 1
            return 0
            ;;
    esac
    return 1
}

bdt_is_protected_cooling_device() {
    ctype="$(bdt_to_lower "$1")"
    [ -n "$ctype" ] || return 1
    case "$ctype" in
        # Never turn off physical active cooling fans (RedMagic / ROG / active coolers)
        *fan*|*critical*|*shutdown*|*emergency*|*watchdog*|*uvlo*|*ocp*|*ovp*)
            return 0
            ;;
        *bcl*)
            [ "${DISABLE_BCL:-0}" -eq 1 ] && return 1
            return 0
            ;;
    esac
    return 1
}

bdt_zone_supports_policy() {
    zone="$1"
    want="$2"
    avail_file="$zone/available_policies"
    bdt_is_safe_sysfs_file "$avail_file" || return 1
    avail="$(cat "$avail_file" 2>/dev/null)"
    case " $avail " in
        *" $want "*) return 0 ;;
    esac
    return 1
}

bdt_is_safe_to_stop() {
    svc="$1"
    [ -n "$svc" ] || return 1
    # Core Android / VINTF / boot services that must NEVER be stopped
    case "$svc" in
        init|ueventd|logd|vold|servicemanager|hwservicemanager|vndservicemanager|\
        zygote|zygote64|surfaceflinger|system_server|netd|keystore|keystore2|\
        statsd|adbd|apexd|bootanim|installd|audioserver|cameraserver|media|\
        mediaserver|drm|gatekeeperd|rild|bluetooth*|wpa_supplicant|nfc*|\
        vendor.power_off_alarm|power_off_alarm|vendor.thermal-symlinks|\
        vendor.thermal-symlinks-*|thermal-symlinks|tombstoned|lmkd|watchdog*)
            return 1
            ;;
    esac
    # Respect Android 13+ AIDL/HIDL HAL toggle
    case "$svc" in
        *thermal-hal*|*thermal_hal*|*hardware.thermal*|*thermal-service*|*limits-hal*|*limits_hal*|*limits-service*)
            [ "${STOP_THERMAL_HAL:-1}" -eq 1 ] || return 1
            ;;
        *horae*|*oplus_thermal*|*vivo_thermal*|*sec-thermal*|*sec_thermal*|*argosd*)
            [ "${STOP_OEM_DAEMONS:-1}" -eq 1 ] || return 1
            ;;
    esac
    return 0
}

bdt_stop_service() {
    svc="$1"
    bdt_is_safe_to_stop "$svc" || return 1
    state="$(getprop "init.svc.$svc" 2>/dev/null)"
    [ -n "$state" ] || return 1
    if [ "$state" != "stopped" ]; then
        setprop ctl.stop "$svc" 2>/dev/null || true
        stop "$svc" 2>/dev/null || true
        bdt_record_unique "$BDT_STOPPED_LIST" "$svc"
        bdt_log "Stopped service: $svc (was $state)"
        return 0
    fi
    return 1
}

bdt_stop_thermal_services() {
    [ "${STOP_THERMAL_DAEMONS:-1}" -eq 1 ] || return 0
    stopped_count=0

    # Android 13+ AIDL + HIDL + legacy vendor thermal daemons
    known_services="
        thermal
        thermald
        thermal-engine
        thermal-engine-v2
        vendor.thermal-engine
        vendor.thermal-engine-v2
        thermal-manager
        thermal_manager
        thermalloadalgod
        thermal_core
        mtk_thermal
        qti_thermal
        ss_thermal
        mi_thermald
        vendor.mi_thermald
        sec-thermal
        sec_thermal
        pixel-thermal
        vendor.pixel.thermal
        vendor.thermal.pixel
        vendor.thermal-service
        vendor.thermal-hal
        vendor.thermal-hal-1-0
        vendor.thermal-hal-2-0
        vendor.thermal-hal-2-0.mtk
        vendor.thermal-hal-2-0.qti
        vendor.thermal-hal-2-0.mock
        vendor.thermal_hal
        vendor.hw.thermal
        vendor.thermal.manager
        vendor.thermal_core
        vendor.qti.hardware.thermal
        vendor.qti.hardware.limits
        vendor.qti.hardware.limits-service
        vendor.mediatek.hardware.thermal
        vendor.samsung.hardware.thermal
        vendor.oplus.hardware.thermal
        vendor.vivo.thermal
        vendor.asus.thermal
        oplus_thermal
        vivo_thermal
        nubia_thermal
        horae
        vendor.horae
        android.hardware.thermal-service.qti
        android.hardware.thermal-service.pixel
        android.hardware.thermal-service.mediatek
        android.hardware.thermal-service.samsung
        android.hardware.thermal-service.example
    "

    for svc in $known_services; do
        bdt_stop_service "$svc" && stopped_count=$((stopped_count + 1))
    done

    # Dynamically discover every init.svc.* matching thermal patterns
    discovered="$(getprop 2>/dev/null | grep '^\[init\.svc\.' | sed -n 's/^\[init\.svc\.\([^]]*\)\]:.*/\1/p' | grep -iE 'thermal|horae|thermalload|mi_thermal|mtk_thermal|sec_thermal|ss_thermal|pixel[-_.]?thermal|limits[-_.]?(hal|service)')"
    for svc in $discovered; do
        bdt_stop_service "$svc" && stopped_count=$((stopped_count + 1))
    done

    # Only SIGTERM exact known standalone daemon binaries if still running after ctl.stop
    # (never SIGSTOP/kill HALs directly to avoid Binder death-recipient soft reboots)
    for bin in thermal-engine thermal-engine-v2 mi_thermald thermald thermalloadalgod thermal_manager thermal_core; do
        if command -v pidof >/dev/null 2>&1; then
            for pid in $(pidof "$bin" 2>/dev/null); do
                kill -TERM "$pid" 2>/dev/null || true
                bdt_log "Sent SIGTERM to standalone daemon: $bin (pid $pid)"
            done
        fi
    done

    if [ "$stopped_count" -gt 0 ]; then
        bdt_log "Thermal service stop pass: stopped $stopped_count service(s)"
    else
        bdt_log_info "Thermal service stop pass: all target services already stopped"
    fi
}

bdt_disable_thermal_zones() {
    [ "${DISABLE_THERMAL_ZONES:-1}" -eq 1 ] || return 0
    zone_count=0
    zone_skipped=0
    trip_count=0

    for zone in /sys/class/thermal/thermal_zone*; do
        [ -d "$zone" ] || continue

        ztype=""
        [ -f "$zone/type" ] && ztype="$(cat "$zone/type" 2>/dev/null)"

        # Skip hardware-critical/brownout/watchdog zones to prevent kernel panic
        if bdt_is_protected_zone "$ztype"; then
            zone_skipped=$((zone_skipped + 1))
            continue
        fi

        # Switch governor policy to user_space ONLY if kernel explicitly supports it
        if bdt_is_safe_sysfs_file "$zone/policy" && bdt_zone_supports_policy "$zone" "user_space"; then
            bdt_write_sysfs "$zone/policy" "user_space" "$LOCK_SYSFS" >/dev/null 2>&1 || true
        fi

        # Disable the thermal zone (never write to symlinks)
        if bdt_is_safe_sysfs_file "$zone/mode"; then
            if bdt_write_sysfs "$zone/mode" "disabled" "$LOCK_SYSFS"; then
                zone_count=$((zone_count + 1))
            fi
        fi

        # Raise non-critical trip points safely BELOW the zone's critical trip
        # (prevents kernel thermal_sys EINVAL / trip-order bugs / instant poweroff!)
        if [ "${RAISE_TRIP_POINTS:-1}" -eq 1 ]; then
            # Find lowest critical trip temp in this zone (in millidegrees if >=1000)
            crit_val=""
            crit_is_mc=1
            for tp_temp in "$zone"/trip_point_*_temp; do
                bdt_is_safe_sysfs_file "$tp_temp" || continue
                tp_base="${tp_temp%_temp}"
                [ -f "${tp_base}_type" ] || continue
                tp_type="$(bdt_to_lower "$(cat "${tp_base}_type" 2>/dev/null)")"
                [ "$tp_type" = "critical" ] || continue
                cv="$(cat "$tp_temp" 2>/dev/null)"
                case "$cv" in
                    ''|*[!0-9]*) continue ;;
                esac
                if [ -z "$crit_val" ] || [ "$cv" -lt "$crit_val" ] 2>/dev/null; then
                    crit_val="$cv"
                    if [ "$cv" -lt 1000 ] 2>/dev/null; then
                        crit_is_mc=0
                    else
                        crit_is_mc=1
                    fi
                fi
            done

            for tp_temp in "$zone"/trip_point_*_temp; do
                bdt_is_safe_sysfs_file "$tp_temp" || continue
                tp_base="${tp_temp%_temp}"
                tp_type=""
                [ -f "${tp_base}_type" ] && tp_type="$(bdt_to_lower "$(cat "${tp_base}_type" 2>/dev/null)")"

                # NEVER modify critical trips (prevents thermal runaway & kernel_power_off panic)
                case "$tp_type" in
                    critical|'') continue ;;
                esac

                cur_val="$(cat "$tp_temp" 2>/dev/null)"
                case "$cur_val" in
                    ''|*[!0-9]*) continue ;;
                esac
                # Skip bogus 0 values
                [ "$cur_val" -gt 0 ] 2>/dev/null || continue

                if [ "$cur_val" -ge 1000 ] 2>/dev/null; then
                    target_val=$((TRIP_TEMP_C * 1000))
                    if [ -n "$crit_val" ] && [ "$crit_is_mc" -eq 1 ]; then
                        max_safe=$((crit_val - 3000))
                        [ "$target_val" -gt "$max_safe" ] 2>/dev/null && target_val="$max_safe"
                    fi
                else
                    target_val="$TRIP_TEMP_C"
                    if [ -n "$crit_val" ] && [ "$crit_is_mc" -eq 0 ]; then
                        max_safe=$((crit_val - 3))
                        [ "$target_val" -gt "$max_safe" ] 2>/dev/null && target_val="$max_safe"
                    fi
                fi

                # Only raise strictly above current trip point; NEVER lock trip_point_* nodes
                if [ "$target_val" -gt "$cur_val" ] 2>/dev/null; then
                    bdt_write_sysfs "$tp_temp" "$target_val" 0 && trip_count=$((trip_count + 1))
                fi
            done
        fi
    done

    bdt_log_info "Zones disabled: $zone_count, protected/skipped: $zone_skipped, trips raised: $trip_count"
}

bdt_reset_cooling_devices() {
    [ "${RESET_COOLING_DEVICES:-1}" -eq 1 ] || return 0
    cool_count=0
    cool_skipped=0

    for cdev in /sys/class/thermal/cooling_device*; do
        [ -d "$cdev" ] || continue
        ctype=""
        [ -f "$cdev/type" ] && ctype="$(cat "$cdev/type" 2>/dev/null)"

        # Skip physical fans & critical/watchdog/brownout cooling devices
        if bdt_is_protected_cooling_device "$ctype"; then
            cool_skipped=$((cool_skipped + 1))
            continue
        fi

        # Skip read-only/dummy cooling devices with max_state=0
        if [ -f "$cdev/max_state" ]; then
            max_st="$(cat "$cdev/max_state" 2>/dev/null)"
            case "$max_st" in
                ''|0|*[!0-9]*)
                    cool_skipped=$((cool_skipped + 1))
                    continue
                    ;;
            esac
        fi

        if bdt_is_safe_sysfs_file "$cdev/cur_state"; then
            bdt_write_sysfs "$cdev/cur_state" "0" "$LOCK_SYSFS" && cool_count=$((cool_count + 1))
        fi
    done

    bdt_log_info "Cooling devices reset: $cool_count (protected/skipped: $cool_skipped)"
}

bdt_disable_qcom_thermal() {
    [ "${DISABLE_QCOM_THERMAL:-1}" -eq 1 ] || return 0

    # Qualcomm msm_thermal module (legacy + vendor trees)
    bdt_write_sysfs /sys/module/msm_thermal/parameters/enabled "N" "$LOCK_SYSFS" || true
    bdt_write_sysfs /sys/module/msm_thermal/core_control/enabled "0" "$LOCK_SYSFS" || true
    bdt_write_sysfs /sys/module/msm_thermal/vdd_restriction/enabled "0" "$LOCK_SYSFS" || true
    bdt_write_sysfs /sys/module/msm_thermal/parameters/temp_threshold "$TRIP_TEMP_C" 0 || true
    bdt_write_sysfs /sys/module/msm_thermal/parameters/core_limit_temp_degC "$TRIP_TEMP_C" 0 || true

    # Adreno GPU thermal throttling flags (never touch force_clk_on or max_gpuclk!)
    for gpu_throt in \
        /sys/class/kgsl/kgsl-3d0/throttling \
        /sys/class/kgsl/kgsl-3d0/thermal_pwrlevel \
        /sys/kernel/gpu/gpu_thermal_throttle; do
        bdt_write_sysfs "$gpu_throt" "0" "$LOCK_SYSFS" || true
    done
    for gpu_path in /sys/devices/platform/soc/*.qcom,kgsl-3d0/kgsl/kgsl-3d0; do
        [ -d "$gpu_path" ] || continue
        bdt_write_sysfs "$gpu_path/throttling" "0" "$LOCK_SYSFS" || true
        bdt_write_sysfs "$gpu_path/thermal_pwrlevel" "0" "$LOCK_SYSFS" || true
    done

    # BCL brownout protection: only disable when user explicitly opts in (DISABLE_BCL=1)
    if [ "${DISABLE_BCL:-0}" -eq 1 ]; then
        for bcl_en in /sys/devices/platform/soc/*bcl*/enable; do
            bdt_write_sysfs "$bcl_en" "0" 0 || true
        done
        bdt_log_info "BCL disabled (DISABLE_BCL=1)"
    fi
}

bdt_disable_mtk_thermal() {
    [ "${DISABLE_MTK_THERMAL:-1}" -eq 1 ] || return 0

    # Dynamically parse MediaTek /proc/ppm/policy_status (never hardcode indices,
    # never touch speculative /proc/driver/thermal/tz* nodes that can panic MTK kernels!)
    if [ -f /proc/ppm/policy_status ] && [ -w /proc/ppm/policy_status ]; then
        while IFS= read -r line; do
            case "$line" in
                *THERMAL*|*thermal*)
                    idx="$(printf '%s' "$line" | sed -n 's/.*\[\([0-9][0-9]*\)\].*/\1/p')"
                    if [ -n "$idx" ]; then
                        printf '%s 0\n' "$idx" > /proc/ppm/policy_status 2>/dev/null && \
                            bdt_log "Disabled MTK PPM thermal policy index $idx"
                    fi
                    ;;
            esac
        done < /proc/ppm/policy_status
    fi

    # Safe explicit MTK thermal mode/disable nodes (only if present and writable)
    if bdt_is_safe_sysfs_file /sys/devices/platform/thermal/mode; then
        bdt_write_sysfs /sys/devices/platform/thermal/mode "disabled" 0 || true
    fi
    if [ -f /proc/driver/thermal/ta_fg_disable ] && [ -w /proc/driver/thermal/ta_fg_disable ]; then
        printf '1\n' > /proc/driver/thermal/ta_fg_disable 2>/dev/null || true
    fi
}

bdt_disable_xiaomi_thermal() {
    [ "${DISABLE_XIAOMI_THERMAL:-1}" -eq 1 ] || return 0
    xm_dir="/sys/class/thermal/thermal_message"
    [ -d "$xm_dir" ] || return 0

    for node in temp_state market_download_limit balance_mode boost board_sensor_temp_comp flash_state charger_temp sconfig; do
        bdt_is_safe_sysfs_file "$xm_dir/$node" || continue
        if [ "$node" = "sconfig" ]; then
            # 10 = evaluation / nolimits mode on MIUI/HyperOS, fallback 0 if rejected
            bdt_write_sysfs "$xm_dir/$node" "10" "$LOCK_SYSFS" || \
                bdt_write_sysfs "$xm_dir/$node" "0" "$LOCK_SYSFS" || true
        else
            bdt_write_sysfs "$xm_dir/$node" "0" "$LOCK_SYSFS" || true
        fi
    done
    # Lock cpu_limits read-only without writing arbitrary text (safer on HyperOS!)
    if bdt_is_safe_sysfs_file "$xm_dir/cpu_limits" && [ "${LOCK_SYSFS:-1}" -eq 1 ]; then
        chmod 0444 "$xm_dir/cpu_limits" 2>/dev/null && bdt_record_unique "$BDT_LOCKED_LIST" "$xm_dir/cpu_limits" || true
    fi
    bdt_log_info "Applied Xiaomi thermal_message overrides"
}

bdt_disable_charging_thermal() {
    [ "${DISABLE_CHARGING_THERMAL:-1}" -eq 1 ] || return 0

    # Zero ONLY thermal throttle level/flag nodes.
    # NEVER lock power_supply nodes (lock_after=0) and NEVER touch max_current,
    # voltage_max, input_suspend, or batoc hardware protection!
    for node in \
        /sys/class/power_supply/battery/charge_control_limit \
        /sys/class/power_supply/battery/input_current_limited \
        /sys/class/power_supply/battery/system_temp_level \
        /sys/class/power_supply/battery/temp_level \
        /sys/class/power_supply/usb/input_current_limited \
        /sys/class/oplus_chg/battery/cool_down \
        /sys/class/qcom-battery/restrict_chg; do
        bdt_write_sysfs "$node" "0" 0 || true
    done
}

bdt_override_thermalservice() {
    [ "${OVERRIDE_THERMAL_SERVICE:-1}" -eq 1 ] || return 0
    if command -v cmd >/dev/null 2>&1; then
        cmd thermalservice override-status 0 >/dev/null 2>&1 && \
            bdt_log_info "Overrode Android thermalservice status to 0 (NONE)"
    fi
}

bdt_disable_oem_apps() {
    [ "${DISABLE_OEM_THERMAL_APPS:-0}" -eq 1 ] || return 0
    command -v pm >/dev/null 2>&1 || return 0
    for pkg in com.xiaomi.joyose; do
        if pm path "$pkg" >/dev/null 2>&1; then
            pm disable-user --user 0 "$pkg" >/dev/null 2>&1 && {
                bdt_record_unique "$BDT_DISABLED_APPS" "$pkg"
                bdt_log "Disabled OEM thermal app: $pkg"
            }
        fi
    done
}

bdt_apply_props() {
    rp="$(bdt_find_resetprop)"
    [ -n "$rp" ] || return 0
    $rp -n persist.sys.thermal.enable 0 2>/dev/null || true
    $rp -n persist.vendor.thermal.enable 0 2>/dev/null || true
    $rp -n vendor.thermal.enable 0 2>/dev/null || true
    $rp -n debug.thermal.throttle.support no 2>/dev/null || true
    $rp -n persist.vendor.disable.thermal.control 1 2>/dev/null || true
    $rp -n persist.sys.disable.thermal 1 2>/dev/null || true
    $rp -n persist.vendor.qti.thermal.config 0 2>/dev/null || true
    $rp -n persist.vendor.mtk.thermal.enable 0 2>/dev/null || true
    $rp -n vendor.powerhal.thermal.disable 1 2>/dev/null || true
}

bdt_apply_all() {
    bdt_load_config
    if [ "${ENABLE_MODULE:-1}" -ne 1 ]; then
        bdt_log_info "Module disabled in config.conf (ENABLE_MODULE=0); skipping."
        return 0
    fi
    bdt_log_info "=== Starting Better Disable Thermal v2.0.0 apply pass ==="
    bdt_apply_props
    bdt_stop_thermal_services
    bdt_disable_qcom_thermal
    bdt_disable_mtk_thermal
    bdt_disable_xiaomi_thermal
    bdt_disable_thermal_zones
    bdt_reset_cooling_devices
    bdt_disable_charging_thermal
    bdt_override_thermalservice
    bdt_disable_oem_apps
    bdt_log_info "=== Apply pass finished ==="
}

bdt_restore() {
    bdt_load_config
    BDT_QUIET=0
    bdt_log "=== Restoring thermal controls (best effort) ==="

    if [ -f "$BDT_LOCKED_LIST" ]; then
        while IFS= read -r path || [ -n "$path" ]; do
            [ -e "$path" ] && chmod 0644 "$path" 2>/dev/null || true
        done < "$BDT_LOCKED_LIST"
        rm -f "$BDT_LOCKED_LIST" 2>/dev/null || true
    fi

    for zone in /sys/class/thermal/thermal_zone*; do
        [ -d "$zone" ] || continue
        if bdt_is_safe_sysfs_file "$zone/mode"; then
            chmod 0644 "$zone/mode" 2>/dev/null || true
            printf 'enabled' > "$zone/mode" 2>/dev/null || true
        fi
    done

    for cdev in /sys/class/thermal/cooling_device*; do
        [ -f "$cdev/cur_state" ] && chmod 0644 "$cdev/cur_state" 2>/dev/null || true
    done

    if command -v cmd >/dev/null 2>&1; then
        cmd thermalservice reset >/dev/null 2>&1 || true
    fi

    if [ -f "$BDT_DISABLED_APPS" ] && command -v pm >/dev/null 2>&1; then
        while IFS= read -r pkg || [ -n "$pkg" ]; do
            [ -n "$pkg" ] && pm enable "$pkg" >/dev/null 2>&1 || true
        done < "$BDT_DISABLED_APPS"
        rm -f "$BDT_DISABLED_APPS" 2>/dev/null || true
    fi

    if [ -f "$BDT_STOPPED_LIST" ]; then
        while IFS= read -r svc || [ -n "$svc" ]; do
            [ -n "$svc" ] || continue
            setprop ctl.start "$svc" 2>/dev/null || true
            start "$svc" 2>/dev/null || true
        done < "$BDT_STOPPED_LIST"
        rm -f "$BDT_STOPPED_LIST" 2>/dev/null || true
    fi

    bdt_boot_guard_clear
    bdt_log "=== Restore finished (reboot for 100% stock configs/props) ==="
}

bdt_print_status() {
    bdt_load_config
    echo "========================================"
    echo "  Better Disable Thermal v2.0.0 Status"
    echo "========================================"
    echo "Android        : $(getprop ro.build.version.release 2>/dev/null || echo '?') (API $(getprop ro.build.version.sdk 2>/dev/null || echo '?'))"
    echo "Kernel         : $(uname -r 2>/dev/null || echo unknown)"
    echo "SoC / Platform : $(getprop ro.board.platform 2>/dev/null || echo unknown) ($(getprop ro.soc.model 2>/dev/null || getprop ro.hardware 2>/dev/null || echo unknown))"
    echo "Module Enabled : ${ENABLE_MODULE:-1} (Boot Guard: ${ENABLE_BOOT_GUARD:-1})"
    echo "Watchdog       : ${ENABLE_WATCHDOG:-1} (interval: ${WATCHDOG_INTERVAL:-45}s)"
    echo "Trip Cap       : ${TRIP_TEMP_C:-115} C (critical trips always protected)"

    running="$(getprop 2>/dev/null | grep '^\[init\.svc\.' | grep '\[running\]' | sed -n 's/^\[init\.svc\.\([^]]*\)\]:.*/\1/p' | grep -iE 'thermal|horae|thermalload|mi_thermal|mtk_thermal|sec_thermal|ss_thermal|pixel[-_.]?thermal|limits[-_.]?(hal|service)')"
    if [ -z "$running" ]; then
        echo "Thermal Daemons: NONE running (all stopped)"
    else
        echo "Thermal Daemons: ACTIVE"
        for s in $running; do
            echo "  - $s"
        done
    fi

    z_total=0
    z_disabled=0
    z_enabled=0
    z_prot=0
    for zone in /sys/class/thermal/thermal_zone*; do
        [ -d "$zone" ] || continue
        z_total=$((z_total + 1))
        ztype=""
        [ -f "$zone/type" ] && ztype="$(cat "$zone/type" 2>/dev/null)"
        if bdt_is_protected_zone "$ztype"; then
            z_prot=$((z_prot + 1))
            continue
        fi
        if [ -f "$zone/mode" ]; then
            m="$(cat "$zone/mode" 2>/dev/null)"
            case "$m" in
                disabled) z_disabled=$((z_disabled + 1)) ;;
                enabled) z_enabled=$((z_enabled + 1)) ;;
            esac
        fi
    done
    echo "Thermal Zones  : $z_disabled disabled / $z_enabled enabled / $z_prot protected ($z_total total)"

    c_total=0
    c_active=0
    c_prot=0
    for cdev in /sys/class/thermal/cooling_device*; do
        [ -d "$cdev" ] || continue
        c_total=$((c_total + 1))
        ctype=""
        [ -f "$cdev/type" ] && ctype="$(cat "$cdev/type" 2>/dev/null)"
        if bdt_is_protected_cooling_device "$ctype"; then
            c_prot=$((c_prot + 1))
            continue
        fi
        [ -f "$cdev/cur_state" ] || continue
        st="$(cat "$cdev/cur_state" 2>/dev/null)"
        case "$st" in
            ''|0) ;;
            *) c_active=$((c_active + 1)) ;;
        esac
    done
    echo "Cooling Devices: $c_active active / $c_prot protected ($c_total total)"

    if command -v dumpsys >/dev/null 2>&1; then
        ts_line="$(dumpsys thermalservice 2>/dev/null | grep -iE 'Thermal Status:' | head -n 2)"
        if [ -n "$ts_line" ]; then
            echo "ThermalService :"
            printf '%s\n' "$ts_line" | sed 's/^/  /'
        fi
    fi

    if [ -f /sys/class/power_supply/battery/temp ]; then
        bt="$(cat /sys/class/power_supply/battery/temp 2>/dev/null)"
        case "$bt" in
            ''|*[!0-9-]*) ;;
            *)
                b_int=$((bt / 10))
                b_dec=$((bt % 10))
                [ "$b_dec" -lt 0 ] && b_dec=$((-b_dec))
                echo "Battery Temp   : ${b_int}.${b_dec} C"
                ;;
        esac
    fi

    max_mc=0
    max_name=""
    for zone in /sys/class/thermal/thermal_zone*; do
        [ -f "$zone/temp" ] || continue
        t="$(cat "$zone/temp" 2>/dev/null)"
        case "$t" in
            ''|*[!0-9-]*) continue ;;
        esac
        if [ "$t" -gt 0 ] && [ "$t" -lt 200 ] 2>/dev/null; then
            t=$((t * 1000))
        fi
        if [ "$t" -gt "$max_mc" ] && [ "$t" -lt 180000 ] 2>/dev/null; then
            max_mc="$t"
            max_name="$(cat "$zone/type" 2>/dev/null || basename "$zone")"
        fi
    done
    [ "$max_mc" -gt 0 ] && echo "Hottest Sensor : $((max_mc / 1000)) C ($max_name)"

    [ -f /sys/module/msm_thermal/parameters/enabled ] && \
        echo "msm_thermal    : $(cat /sys/module/msm_thermal/parameters/enabled 2>/dev/null)"
    [ -f /sys/class/kgsl/kgsl-3d0/throttling ] && \
        echo "GPU throttling : $(cat /sys/class/kgsl/kgsl-3d0/throttling 2>/dev/null)"

    echo "Config         : $BDT_CONFIG"
    echo "Log            : $BDT_LOG"
    echo "========================================"
}
