# Zyxel NAS5xx sensors, hwmon module and Cockpit page

Open-source sensor support for Zyxel NAS5xx boards based on the Comcerto C2000
/ LS1024A SoC: **NAS520, NAS540 and NAS542**. Upstream Linux describes the
shared board hardware in `ls1024a-nas5xx.dtsi`: a Holtek HT66F30 MCU on I2C
bus 0 at address `0x0a` and the shared PWM4/PWM5 block.

- `nas5xx_mcu_hwmon/` — out-of-tree Linux hwmon module
  (`nas5xx_mcu_hwmon.ko`). It exposes board temperature (`temp1_input`) and the
  raw MCU tachometer byte as the custom read-only attribute `fan1_raw`. The
  raw byte is deliberately not exposed as hwmon `fan1_input` (RPM) because the
  RPM conversion is not documented.
  - On kernels with the upstream `zyxel,sensors` DT node (for example
    `petoknm/linux` 6.18/7.3) the module binds to that I2C device.
  - On older DTS files without the node it falls back to creating the I2C
    client on bus 0 address `0x0a`.
- `userspace/nas5xx-sensors` — Python 3 helper that prints JSON for the
  Cockpit page. It supports both new `nas5xx_mcu` and legacy `nas520_mcu`
  hwmon device names, prefers `fan1_raw` and falls back to `fan1_input` for
  the old module, or reads the MCU directly via I2C if the module is not
  loaded. PWM duty is read through `mmiotool` when available; the PWM-based
  RPM figure is an estimate, not a tachometer measurement.
- `cockpit/nas5xx/` — Cockpit web UI page (`NAS5xx Sensors`), English and
  Russian labels; the actual board model comes from
  `/proc/device-tree/model`.
- `modules-load.d/nas5xx-mcu-hwmon.conf` — module autoload configuration.

## Compatibility

The MCU and PWM definitions are shared by NAS520/NAS540/NAS542 in the upstream
`ls1024a-nas5xx.dtsi` / `zyxel-nas-pwms` support. The module builds against the
Linux 6.12.118 tree used by the legacy `kernel-6.12.118-trixie` image and is
intended to build against the maintained external kernel
[`petoknm/linux`](https://github.com/petoknm/linux) (branches `ls1024a-7.3.y`
and `ls1024a-6.18.y`). Build it against the exact running kernel
headers/modules tree; module vermagic must match. Runtime verification on each
NAS5xx model is recommended before relying on it in production.

The external kernel supplies the SoC, NAND, PFE Ethernet, PWM and platform
drivers. The PFE Ethernet firmware blobs remain proprietary vendor files from
the stock Zyxel firmware (not included here); see the
[`zyxel_nas520_debian`](https://github.com/yatotoshka/zyxel_nas520_debian)
guide for firmware and installation notes.

## Build and install

On the NAS (or cross-compiling with `KERNEL_SRC`, `ARCH=arm` and
`CROSS_COMPILE=arm-linux-gnueabihf-`):

```sh
make KERNEL_SRC=/path/to/linux
sudo make install KERNEL_SRC=/path/to/linux
sudo modprobe nas5xx_mcu_hwmon
/usr/local/sbin/nas5xx-sensors
```

`make install` also creates the compatibility symlink
`/usr/local/sbin/nas520-sensors` for existing scripts.

Requirements:

- kernel headers/modules tree matching the running kernel;
- Python 3 and `i2c-tools` (`i2cget`) for the fallback path;
- optional `mmiotool` at `/usr/sbin/mmiotool` for PWM duty/estimate;
- Cockpit and passwordless `sudo -n` for the web page (the helper is invoked
  as `/usr/bin/sudo -n /usr/local/sbin/nas5xx-sensors`).

After installing the module, `/sys/class/hwmon/hwmon0/` (or another hwmonN)
named `nas5xx_mcu` exposes `temp1_input` and `fan1_raw`. `sensors` shows the
temperature; read the raw tach byte with:

```sh
cat /sys/class/hwmon/hwmon0/fan1_raw
```

## Example output

```json
{"timestamp":"...","model":"Zyxel NAS520","sensor_source":"hwmon","temperature_c":38.0,"fan_tach_source":"fan1_raw","fan_tach_raw":51,"fan_tach_hex":"0x33","fan_pwm_raw":1500,"fan_pwm_hex":"0x5dc","fan_pwm_max":5000,"fan_duty_percent":30.0,"fan_rpm_estimate":1200,"load":[0.1,0.2,0.2],"uptime_s":12345}
```

## License

GPL-2.0; see `COPYING` and `NOTICE`.
