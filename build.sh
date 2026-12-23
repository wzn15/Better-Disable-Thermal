#!/usr/bin/env sh
# Validate scripts and package Better Disable Thermal v2.0.0 as a flashable zip.
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
OUT_ZIP="${1:-$SCRIPT_DIR/../Better-Disable-Thermal-v2.0.0.zip}"

echo "Checking shell syntax (sh -n)..."
for f in \
    "$SCRIPT_DIR/META-INF/com/google/android/update-binary" \
    "$SCRIPT_DIR/customize.sh" \
    "$SCRIPT_DIR/post-fs-data.sh" \
    "$SCRIPT_DIR/service.sh" \
    "$SCRIPT_DIR/action.sh" \
    "$SCRIPT_DIR/uninstall.sh" \
    "$SCRIPT_DIR/common/thermal_core.sh" \
    "$SCRIPT_DIR/system/bin/better_thermal"; do
    sh -n "$f"
    echo "  OK: ${f#$SCRIPT_DIR/}"
done

chmod 0755 \
    "$SCRIPT_DIR/META-INF/com/google/android/update-binary" \
    "$SCRIPT_DIR/customize.sh" \
    "$SCRIPT_DIR/post-fs-data.sh" \
    "$SCRIPT_DIR/service.sh" \
    "$SCRIPT_DIR/action.sh" \
    "$SCRIPT_DIR/uninstall.sh" \
    "$SCRIPT_DIR/common/thermal_core.sh" \
    "$SCRIPT_DIR/system/bin/better_thermal" \
    "$SCRIPT_DIR/build.sh"

chmod 0644 \
    "$SCRIPT_DIR/META-INF/com/google/android/updater-script" \
    "$SCRIPT_DIR/module.prop" \
    "$SCRIPT_DIR/system.prop" \
    "$SCRIPT_DIR/common/config.default.conf" \
    "$SCRIPT_DIR/README.md"

rm -f "$OUT_ZIP"

cd "$SCRIPT_DIR"
zip -r9 "$OUT_ZIP" \
    META-INF \
    common \
    system \
    module.prop \
    customize.sh \
    system.prop \
    post-fs-data.sh \
    service.sh \
    action.sh \
    uninstall.sh \
    README.md \
    -x '*.DS_Store' '*.git*'

echo ""
echo "Built: $OUT_ZIP"
