#!/system/bin/sh
# Better Disable Thermal v2.0.0 - Magisk / KernelSU / APatch installer (Android 13+)

SKIPUNZIP=0

BDT_DATA_DIR="/data/adb/better_disable_thermal"
BDT_CONFIG="$BDT_DATA_DIR/config.conf"
BIND_LIST="$MODPATH/bind_overlay/mounts.list"

print_banner() {
    ui_print "========================================"
    ui_print "     Better Disable Thermal v2.0.0      "
    ui_print "       Android 13+ Panic-Safe           "
    ui_print "========================================"
    ui_print " Software throttling is disabled while  "
    ui_print " critical trips, active fans, BCL, and  "
    ui_print " boot-guard remain protected.           "
    ui_print "========================================"
}

detect_env() {
    if [ -n "$KSU" ] && [ "$KSU" = "true" ]; then
        ROOT_ENV="KernelSU (v${KSU_VER:-unknown}, code ${KSU_VER_CODE:-0})"
    elif [ -n "$APATCH" ] && [ "$APATCH" = "true" ]; then
        ROOT_ENV="APatch (v${APATCH_VER:-unknown}, code ${APATCH_VER_CODE:-0})"
    elif [ -n "$MAGISK_VER_CODE" ]; then
        ROOT_ENV="Magisk (v${MAGISK_VER:-unknown}, code ${MAGISK_VER_CODE})"
    else
        ROOT_ENV="Unknown root manager"
    fi

    SOC_PLAT="$(getprop ro.board.platform 2>/dev/null)"
    SOC_MFG="$(getprop ro.soc.manufacturer 2>/dev/null)"
    SOC_MOD="$(getprop ro.soc.model 2>/dev/null)"
    DEV_MOD="$(getprop ro.product.model 2>/dev/null)"
    ANDROID_VER="$(getprop ro.build.version.release 2>/dev/null)"
    ANDROID_SDK="$(getprop ro.build.version.sdk 2>/dev/null)"
    KERNEL_VER="$(uname -r 2>/dev/null)"

    ui_print "- Environment : $ROOT_ENV"
    ui_print "- Device      : ${DEV_MOD:-unknown} (Android ${ANDROID_VER:-?}, API ${ANDROID_SDK:-?})"
    ui_print "- Kernel      : ${KERNEL_VER:-unknown}"
    ui_print "- SoC         : ${SOC_MFG:-} ${SOC_MOD:-} [${SOC_PLAT:-unknown}]"

    case "${ANDROID_SDK:-0}" in
        [0-9]|[0-9][0-9])
            if [ "${ANDROID_SDK:-0}" -gt 0 ] && [ "${ANDROID_SDK:-0}" -lt 33 ]; then
                ui_print "! Notice: Tuned for Android 13+ (API 33+). Older Android detected; proceeding carefully."
            fi
            ;;
    esac
}

is_plaintext_file() {
    file="$1"
    [ -f "$file" ] || return 1
    bad="$(head -c 1024 "$file" 2>/dev/null | LC_ALL=C tr -d '\011\012\015\040-\176' | wc -c 2>/dev/null)"
    [ "${bad:-1}" -eq 0 ] && return 0
    return 1
}

is_thermal_config_name() {
    name="$1"
    # Skip MTK built-in "off" config, symlinks helper configs, and backups
    case "$name" in
        *thermal*.off*|*.off.conf|*.bak|*.orig|*symlink*) return 1 ;;
        thermal-engine*.conf|thermal-map*.conf|thermald*.conf|\
        thermal.conf|thermal_policy*.conf|thermal-*.conf|thermal_*.conf|\
        thermal-engine*.cfg|thermal*.ini)
            return 0
            ;;
        thermal_info_config*.json)
            [ "${NEUTRALIZE_JSON_CONFIGS:-0}" -eq 1 ] && return 0
            return 1
            ;;
        *)
            return 1
            ;;
    esac
}

neutralize_configs_in_dir() {
    search_dir="$1"
    mount_mode="$2" # "system_vendor", "system", or "bind"
    [ -d "$search_dir" ] || return 0

    old_ifs="$IFS"
    IFS='
'
    for cfg in $(find "$search_dir" -maxdepth 4 -type f 2>/dev/null); do
        IFS="$old_ifs"
        [ -f "$cfg" ] && [ ! -L "$cfg" ] || continue
        base="$(basename "$cfg")"
        is_thermal_config_name "$base" || continue

        case "$base" in
            *.json)
                dest_content='{"Sensors":[],"CoolingDevices":[],"PowerRails":[],"Stats":{}}'
                ;;
            *)
                if ! is_plaintext_file "$cfg"; then
                    ui_print "  [skip binary/encrypted] $cfg"
                    SKIPPED_BIN=$((SKIPPED_BIN + 1))
                    continue
                fi
                dest_content='# Disabled by Better Disable Thermal v2.0.0'
                ;;
        esac

        case "$mount_mode" in
            system_vendor)
                rel="${cfg#/vendor/}"
                target="$MODPATH/system/vendor/$rel"
                ;;
            system)
                rel="${cfg#/system/}"
                target="$MODPATH/system/$rel"
                ;;
            bind)
                target="$MODPATH/bind_overlay/files$cfg"
                ;;
        esac

        mkdir -p "$(dirname "$target")" 2>/dev/null || continue
        printf '%s\n' "$dest_content" > "$target" 2>/dev/null || continue
        chmod 0644 "$target" 2>/dev/null || true

        if [ "$mount_mode" = "bind" ]; then
            mkdir -p "$(dirname "$BIND_LIST")" 2>/dev/null || continue
            printf '%s|%s\n' "$target" "$cfg" >> "$BIND_LIST"
        fi

        ui_print "  [neutralized] $cfg"
        NEUTRALIZED_COUNT=$((NEUTRALIZED_COUNT + 1))
    done
    IFS="$old_ifs"
}

# --- Main Install Flow ---
print_banner
detect_env

mkdir -p "$BDT_DATA_DIR" 2>/dev/null || true
if [ ! -f "$BDT_CONFIG" ]; then
    cp -f "$MODPATH/common/config.default.conf" "$BDT_CONFIG"
    ui_print "- Installed default config at $BDT_CONFIG"
else
    cp -f "$MODPATH/common/config.default.conf" "$BDT_DATA_DIR/config.default.v2.conf"
    ui_print "- Preserved existing config at $BDT_CONFIG"
    ui_print "  (reference copy saved as config.default.v2.conf)"
fi

# Reset boot guard counter on fresh install / upgrade
printf '0\n' > "$BDT_DATA_DIR/.boot_count" 2>/dev/null || true

. "$MODPATH/common/thermal_core.sh"
bdt_load_config

NEUTRALIZED_COUNT=0
SKIPPED_BIN=0

if [ "${NEUTRALIZE_VENDOR_CONFIGS:-1}" -eq 1 ]; then
    ui_print "- Scanning vendor & system thermal configs..."
    neutralize_configs_in_dir "/vendor/etc" "system_vendor"
    neutralize_configs_in_dir "/system/etc" "system"
    neutralize_configs_in_dir "/odm/etc" "bind"
    neutralize_configs_in_dir "/product/etc" "bind"
    neutralize_configs_in_dir "/system_ext/etc" "bind"
    neutralize_configs_in_dir "/my_product/etc" "bind"
    ui_print "- Neutralized $NEUTRALIZED_COUNT plaintext config(s), skipped $SKIPPED_BIN binary/encrypted"
else
    ui_print "- Config neutralization skipped (NEUTRALIZE_VENDOR_CONFIGS=0)"
fi

ui_print "- Setting module permissions..."
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/common/thermal_core.sh" 0 0 0755
[ -f "$MODPATH/system/bin/better_thermal" ] && set_perm "$MODPATH/system/bin/better_thermal" 0 2000 0755

ui_print "========================================"
ui_print " Installation complete!                 "
ui_print " Reboot to apply. Check status with     "
ui_print " Action button or:                      "
ui_print "   su -c better_thermal status          "
ui_print "========================================"
