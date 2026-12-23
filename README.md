# Better Disable Thermal (v2.0.0 — Android 13+)

Hardened, systemless **Magisk / KernelSU / APatch** module that disables Android framework, kernel, and vendor thermal throttling on **Android 13, 14, 15, and 16** (GKI 5.10 / 5.15 / 6.1 / 6.6+) with strict **anti-kernel-panic** and **anti-bootloop** safeguards.

> **WARNING**
> Removing software thermal throttling raises peak temperatures and accelerates battery wear under sustained heavy load. Hardware/PMIC silicon thermal shutdowns remain in firmware and cannot be disabled from Android userspace.

## Anti-Kernel-Panic & Anti-Bootloop Protections (v2.0.0)

- **Boot Guard (auto-recovery):** Counts incomplete boots in `post-fs-data.sh`. If 2 consecutive boots fail to finish `service.sh`, the module automatically creates `$MODDIR/disable` and boots cleanly to stock.
- **Deferred AIDL/HIDL HAL stopping:** Never stops `android.hardware.thermal-service.*` or vendor HALs during `post-fs-data` — prevents Android 13+ VINTF boot hangs and soft-reboots. Only stops them cleanly via `ctl.stop` after `sys.boot_completed=1`. Never sends `SIGKILL`/`SIGSTOP` to Binder HALs.
- **Protected zones & active cooling fans:** Automatically skips `critical`, `shutdown`, `emergency`, `watchdog`, `uvlo`, `ocp`, `ovp`, and (by default) `bcl` zones/cooling devices to avoid PMIC brownout reboots and driver panics. Skips `*fan*` cooling devices so active gaming-phone fans stay spinning.
- **Policy validation:** Checks `available_policies` before writing `user_space` so kernels built without `CONFIG_THERMAL_GOV_USER_SPACE` never receive an invalid policy write.
- **Trip-ordering guard:** Never touches `critical` trips and caps raised `passive`/`active`/`hot` trips at `min(TRIP_TEMP_C, critical - 3°C)` so kernel `thermal_sys` trip ordering stays valid.
- **No risky blind procfs/sysfs writes:** Removed speculative `/proc/driver/thermal/tz*` writes that panic MediaTek kernels; verifies regular files (`! -L`) and writability before writing; clamps `TRIP_TEMP_C` to `60..125°C`; never locks `/sys/class/power_supply/*`, `trip_point_*`, or `procfs`; never touches `max_current`, `voltage_max`, `input_suspend`, `batoc`, or `force_clk_on`.
- **Safe config neutralization:** Replaces only verified ASCII plaintext thermal configs (skipping encrypted/binary MIUI/HyperOS configs and MediaTek `thermal.off.conf`) and preserves SELinux contexts when bind-mounting.

## Compatibility

- **Root managers:** Magisk (v20.4+, Action button on v27+), KernelSU (and forks), APatch
- **Android versions:** Tuned for Android 13–16 (API 33–36), backwards-compatible
- **SoCs & vendors:** Qualcomm Snapdragon (`thermal-engine`, `thermal-engine-v2`, `limits-hal`, `msm_thermal`, Adreno `kgsl-3d0`), MediaTek Dimensity/Helio (`thermal_manager`, `thermalloadalgod`, `thermal_core`, dynamic `/proc/ppm/policy_status`), Xiaomi/HyperOS (`mi_thermald`, `thermal_message`, optional `com.xiaomi.joyose`), OPPO/OnePlus/Realme (`horae`, `oplus_chg/battery/cool_down`), Samsung (`sec-thermal`, `ss_thermal`), Google Pixel/Tensor (`pixel-thermal`, optional JSON neutralization), and generic AOSP AIDL/HIDL thermal HALs.

## Installation & Usage

1. Flash `Better-Disable-Thermal-v2.0.0.zip` in **Magisk**, **KernelSU**, or **APatch**, then reboot.
2. Check status or re-apply using the **Action** button or Termux/ADB:
   ```sh
   su -c better_thermal status
   su -c better_thermal apply
   su -c better_thermal restore
   su -c better_thermal reset-guard
   su -c better_thermal config
   su -c better_thermal log 100
   ```
3. Customize options in `/data/adb/better_disable_thermal/config.conf` (preserved across upgrades).
4. If a strict Android 14/15+ ROM soft-reboots when the AIDL thermal HAL is stopped, set `STOP_THERMAL_HAL=0` — `cmd thermalservice override-status 0`, daemon stopping, and thermal zone disabling remain active.

## Building

```sh
./build.sh
```
