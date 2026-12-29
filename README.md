# NAS520 sensors, hwmon module and Cockpit page

Open-source sensor support for the Zyxel NAS520 (Comcerto C2000 / LS1024A)
board MCU at I2C bus 0, address `0x0a`:

- `nas520_mcu_hwmon/` — out-of-tree Linux hwmon module (`nas520_mcu_hwmon.ko`);
  exposes board temperature (`temp1_input`) and the raw MCU tachometer byte as
  the custom read-only attribute `fan1_raw`. The raw byte is deliberately not
  exposed as hwmon `fan1_input` (RPM) because the RPM conversion is not
  documented.
- `userspace/nas520-sensors` — Python 3 helper that prints JSON for the
  Cockpit page. It prefers `fan1_raw` and falls back to `fan1_input` for the
  older module, or direct I2C reads if the module is not loaded. PWM duty is
  read through the vendor `mmiotool` register tool when available; the
  PWM-based RPM figure is an estimate, not a tachometer measurement.
- `cockpit/nas520/` — Cockpit web UI page (`NAS520 Sensors`), with English and
  Russian labels.
- `modules-load.d/nas520-mcu-hwmon.conf` — module autoload configuration.

## Compatibility

The module builds against the Linux 6.12.118 tree used by the legacy
`kernel-6.12.118-trixie` image and is intended to build against the
maintained external kernel [`petoknm/linux`](https://github.com/petoknm/linux)
(branches `ls1024a-7.3.y` / `ls1024a-6.18.y`). Build it against the exact
running kernel headers/modules tree; module vermagic must match.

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
sudo modprobe nas520_mcu_hwmon
/usr/local/sbin/nas520-sensors
```

Requirements:

- kernel headers/modules tree matching the running kernel;
- Python 3 and `i2c-tools` (`i2cget`) for the fallback path;
- optional `mmiotool` at `/usr/sbin/mmiotool` for PWM duty/estimate;
- Cockpit and passwordless `sudo -n` for the web page (the helper is invoked
  as `/usr/bin/sudo -n /usr/local/sbin/nas520-sensors`).

After installing the module, `/sys/class/hwmon/hwmon0/` (or another hwmonN)
named `nas520_mcu` exposes `temp1_input` and `fan1_raw`. `sensors` shows the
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
