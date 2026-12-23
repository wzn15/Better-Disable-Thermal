#!/system/bin/sh
# Better Disable Thermal v2.0.0 - Root manager Action button (Magisk v27+ / KSU / APatch)

MODDIR="${0%/*}"
[ -f "$MODDIR/common/thermal_core.sh" ] || {
    echo "Error: thermal_core.sh not found!"
    exit 1
}
. "$MODDIR/common/thermal_core.sh"

bdt_load_config
if ! bdt_is_module_active "$MODDIR"; then
    echo "Better Disable Thermal is currently disabled."
    echo "Enable the module (or remove $MODDIR/disable) and set ENABLE_MODULE=1 in:"
    echo "  $BDT_CONFIG"
    exit 0
fi

echo "Applying Better Disable Thermal v2.0.0 (Android 13+ panic-safe)..."
BDT_QUIET=0
bdt_apply_all
echo ""
bdt_print_status
