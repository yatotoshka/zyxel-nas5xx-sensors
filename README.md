# Zyxel NAS5xx sensors, hwmon module and Cockpit page

Open-source sensor support for Zyxel NAS5xx boards based on the Comcerto C2000
/ LS1024A SoC: **NAS520, NAS540 and NAS542**. Upstream Linux describes the
shared board hardware in `ls1024a-nas5xx.dtsi`: a Holtek HT66F30 MCU on I2C
bus 0 at address `0x0a` and the shared PWM4/PWM5 block.

![NAS5xx Sensors Cockpit page](images/nas5xx-sensors-cockpit.png)

*The `NAS5xx Sensors` Cockpit page, captured on a NAS520: board temperature
from the MCU (I2C `0x0a`), fan PWM duty, the raw MCU tachometer byte with the
PWM-based RPM estimate, and load average / uptime.*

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
- `images/` — screenshots of the Cockpit page.

## Compatibility

The MCU and PWM definitions are shared by NAS520/NAS540/NAS542 in the upstream
`ls1024a-nas5xx.dtsi` / `zyxel-nas-pwms` support. The module builds against the
Linux 6.12.118 tree used by the legacy `kernel-6.12.118-trixie` image and is
intended to build against the maintained external kernel
[`petoknm/linux`](https://github.com/petoknm/linux) (branches `ls1024a-7.3.y`
and `ls1024a-6.18.y`). Build it against the exact running kernel
headers/modules tree; module vermagic must match. Runtime verification on each
NAS5xx model is recommended before relying on it in production.

The prebuilt Debian packages (see below) target:

- Linux **7.3.7** from the `ls1024a-7.3.y` branch head
  (`736feb3313901d6fec75677655b94f17a4515231`, `ls1024a_defconfig`);
- Linux **6.18.60+nas5xx** from the
  [`petoknm/debian-nas-build`](https://github.com/petoknm/debian-nas-build)
  release `debian-nas-20261030` (`KERNEL_VER=6.18.60-20261030`): built from the
  `ls1024a-6.18.60` branch source with the exact `config-6.18.60+nas5xx`
  shipped inside the release's `linux-image-6.18.60-20261030-nas5xx-armhf.zip`
  (its `CONFIG_LOCALVERSION="+nas5xx"` is what makes the release string match
  the shipped kernel).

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

## Debian package

`scripts/build-deb.sh` builds a ready-to-install Debian package (`armhf`)
with the module, helper, Cockpit page and autoload config.

```sh
scripts/fetch-kernel.sh   # download petoknm/linux ls1024a-7.3.y + prepare it
scripts/build-deb.sh      # cross-build the module and assemble the .deb
```

`fetch-kernel.sh` keeps the kernel tarball and prepared tree in the
gitignored `.build/` directory (tarball ~260 MB, tree ~1.8 GB after
`modules_prepare`); both scripts accept `ARCH`, `CROSS_COMPILE`, `KERNEL_SRC`
and other overrides documented in their headers (`KERNEL_DIR` and
`KERNEL_CONFIG_FILE`/`KERNEL_BUNDLE_ZIP` allow keeping several prepared
kernel trees side by side; `DIST_DIR` chooses the artifact directory).

Artifacts (gitignored), one directory per kernel target:

- `dist/7.3.7/zyxel-nas5xx-sensors_<version>_armhf.deb` + `SHA256SUMS`
- `dist/6.18.60/zyxel-nas5xx-sensors_<version>_armhf.deb` + `SHA256SUMS`

Targeted kernel: Linux **7.3.7** from
[`petoknm/linux`](https://github.com/petoknm/linux) branch `ls1024a-7.3.y`
(head `736feb3313901d6fec75677655b94f17a4515231`), configured with
`ls1024a_defconfig` (`CONFIG_LOCALVERSION` empty, `CONFIG_MODVERSIONS` off).
The packaged module is built from the kernel *tarball*, so its
`KERNELRELEASE`/vermagic is `7.3.7` (plus `SMP mod_unload ARMv7 thumb2`
flags; see `modinfo` output of the build). A tree built from a git checkout
appends a git-describe suffix and produces a different vermagic.

The **6.18.60+nas5xx** package targets
[`petoknm/linux`](https://github.com/petoknm/linux) branch `ls1024a-6.18.60`
configured from the `config-6.18.60+nas5xx` shipped in the
`debian-nas-20261030` kernel bundle (`CONFIG_LOCALVERSION="+nas5xx"`,
`CONFIG_MODVERSIONS` off). Build it with:

```sh
KERNEL_REF=ls1024a-6.18.60 \
KERNEL_DIR="$PWD/.build/linux-6.18.60+nas5xx" \
KERNEL_BUNDLE_ZIP="https://github.com/petoknm/debian-nas-build/releases/download/debian-nas-20261030/linux-image-6.18.60-20261030-nas5xx-armhf.zip" \
CROSS_COMPILE=arm-linux-gnueabihf- \
scripts/fetch-kernel.sh

KERNEL_SRC="$PWD/.build/linux-6.18.60+nas5xx" \
CROSS_COMPILE=arm-linux-gnueabihf- \
DEB_VERSION="0.0.0+git$(git rev-parse --short HEAD)+k6.18.60+nas5xx" \
KERNEL_DESC="petoknm/linux branch ls1024a-6.18.60, config from the debian-nas-20261030 bundle" \
DIST_DIR=dist/6.18.60 \
scripts/build-deb.sh
```

`KERNEL_BUNDLE_ZIP` (URL or local path) pulls `boot/config-6.18.60+nas5xx`
out of the bundle's `linux-image-*.deb`, so the source tree is configured
exactly like the released kernel; the plain 7.3 flow (defconfig, shared
`.build/linux` tree, artifacts in `dist/`) stays the default.

**Warning:** the package contains a kernel module built for one exact kernel
release and configuration. It only loads on a running kernel whose `uname -r`
matches the packaged vermagic; other releases, git-built kernels or a
different config will not match. Rebuild the package against your own kernel
tree (`KERNEL_SRC=/path/to/linux scripts/build-deb.sh`) for anything else.

Package contents:

- `/lib/modules/<KERNELRELEASE>/extra/nas5xx_mcu_hwmon.ko`;
- `/etc/modules-load.d/nas5xx-mcu-hwmon.conf` (conffile);
- `/usr/local/sbin/nas5xx-sensors` and compatibility symlink
  `/usr/local/sbin/nas520-sensors`;
- `/usr/share/cockpit/nas5xx/` (Cockpit page);
- `/usr/share/doc/zyxel-nas5xx-sensors/copyright`.

The `postinst` script runs `depmod -a <KERNELRELEASE>`, so the module can be
loaded immediately after installation:

```sh
sudo apt install ./dist/zyxel-nas5xx-sensors_<version>_armhf.deb
# or: sudo dpkg -i dist/zyxel-nas5xx-sensors_<version>_armhf.deb
sudo modprobe nas5xx_mcu_hwmon
/usr/local/sbin/nas5xx-sensors
```

Implementation notes: the package is assembled with `dpkg-deb --build` from a
staging tree (no `debhelper`/DKMS machinery — the module is tied to one
kernel release, so rebuilding the package is the upgrade path). Because the
unmodified kernel source tree carries no `Module.symvers` and the defconfig
does not enable `CONFIG_MODVERSIONS`, the module is built with
`KBUILD_MODPOST_WARN=1`; the unresolved kernel symbols (`i2c_*`, `sysfs_emit`,
…) are resolved by the kernel itself at load time.

GitHub Actions (`.github/workflows/build-deb.yml`) builds the same package on
pushes to `main`, pull requests, `v*` tags and manual dispatch and uploads it
as a workflow artifact; releases are not published automatically.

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
