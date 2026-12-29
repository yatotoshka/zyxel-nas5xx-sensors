#!/usr/bin/env bash
# Build the zyxel-nas5xx-sensors Debian package (armhf) for the prepared
# external kernel tree. See scripts/fetch-kernel.sh for getting the tree.
#
# Usage: scripts/build-deb.sh
#
# Environment overrides:
#   KERNEL_SRC     prepared kernel tree (default: .build/linux)
#   DIST_DIR       output directory for the .deb and SHA256SUMS
#                  (default: dist/; use e.g. dist/6.18.60 to keep artifacts
#                  for several kernel targets side by side)
#   DEB_VERSION    package version (default: 0.0.0+git<git-describe>, native)
#   DEB_MAINTAINER maintainer string (default: last git author of the repo)
#   DEB_ARCH       Debian architecture (default: armhf)
#   KERNEL_DESC    kernel source description shown in the package Description
#                  (default: petoknm/linux, branch ls1024a-7.3.y, ls1024a_defconfig)
#   ARCH / CROSS_COMPILE  kernel build variables (default: arm / arm-linux-gnueabihf-)
#
# The result is <DIST_DIR>/zyxel-nas5xx-sensors_<version>_armhf.deb plus a
# SHA256SUMS file. Both are gitignored.
#
# Package contents:
#   /lib/modules/<KERNELRELEASE>/extra/nas5xx_mcu_hwmon.ko
#   /etc/modules-load.d/nas5xx-mcu-hwmon.conf
#   /usr/local/sbin/nas5xx-sensors (+ compatibility symlink nas520-sensors)
#   /usr/share/cockpit/nas5xx/ (Cockpit page)
#   /usr/share/doc/zyxel-nas5xx-sensors/copyright
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

PKG="zyxel-nas5xx-sensors"
KERNEL_SRC="${KERNEL_SRC:-${REPO_ROOT}/.build/linux}"
DIST="${DIST_DIR:-${REPO_ROOT}/dist}"
case "${DIST}" in
	/*) ;;
	*) DIST="${REPO_ROOT}/${DIST}" ;;
esac
KERNEL_DESC="${KERNEL_DESC:-petoknm/linux, branch ls1024a-7.3.y, ls1024a_defconfig}"
STAGING="${DIST}/debroot"
ARCH="${ARCH:-arm}"
CROSS_COMPILE="${CROSS_COMPILE-arm-linux-gnueabihf-}"
DEB_ARCH="${DEB_ARCH:-armhf}"

die() { echo "error: $*" >&2; exit 1; }

[[ -f "${KERNEL_SRC}/Makefile" ]] || die "kernel tree not found: ${KERNEL_SRC} (run scripts/fetch-kernel.sh)"
[[ -f "${KERNEL_SRC}/include/config/auto.conf" ]] || die "kernel tree not prepared: ${KERNEL_SRC} (run scripts/fetch-kernel.sh)"
command -v dpkg-deb >/dev/null 2>&1 || die "dpkg-deb not found (install dpkg-dev or use a Debian container)"
command -v modinfo >/dev/null 2>&1 || die "modinfo not found (install kmod)"

kmake() {
	make -C "${KERNEL_SRC}" M="${REPO_ROOT}/nas5xx_mcu_hwmon" \
		ARCH="${ARCH}" ${CROSS_COMPILE:+CROSS_COMPILE="${CROSS_COMPILE}"} \
		-j"$(nproc)" "$@"
}

gitver="$(git -C "${REPO_ROOT}" describe --always --dirty 2>/dev/null || echo unknown)"
gitver="${gitver//-/+}"		# keep Debian version characters legal
DEB_VERSION="${DEB_VERSION:-0.0.0+git${gitver}}"
DEB_MAINTAINER="${DEB_MAINTAINER:-$(git -C "${REPO_ROOT}" log -1 --format='%an <%ae>')}"
DEBFILE="${PKG}_${DEB_VERSION}_${DEB_ARCH}.deb"

# ls1024a_defconfig does not enable CONFIG_MODVERSIONS, so the module does
# not need symbol CRCs, but the unmodified kernel source tree has no
# Module.symvers either, which makes modpost fail on every kernel symbol.
# KBUILD_MODPOST_WARN=1 turns those into warnings; the undefined symbols
# are resolved by the kernel at module load time (i2c core etc. are built
# in per the defconfig). Build the kernel fully if you want strict modpost.
echo "Building nas5xx_mcu_hwmon.ko (${ARCH}) ..."
KBUILD_MODPOST_WARN=1 kmake modules

KREL="$(kmake -s kernelrelease)"
echo "Target KERNELRELEASE: ${KREL}"

echo "Staging package tree ..."
rm -rf "${STAGING}"
trap 'rm -rf "${STAGING}"' EXIT

install -d -m755 \
	"${STAGING}/DEBIAN" \
	"${STAGING}/etc/modules-load.d" \
	"${STAGING}/usr/local/sbin" \
	"${STAGING}/usr/share/cockpit/nas5xx" \
	"${STAGING}/usr/share/doc/${PKG}" \
	"${STAGING}/lib/modules/${KREL}/extra"

install -m644 "nas5xx_mcu_hwmon/nas5xx_mcu_hwmon.ko" \
	"${STAGING}/lib/modules/${KREL}/extra/nas5xx_mcu_hwmon.ko"
install -m755 "userspace/nas5xx-sensors" "${STAGING}/usr/local/sbin/nas5xx-sensors"
ln -s "nas5xx-sensors" "${STAGING}/usr/local/sbin/nas520-sensors"
install -m644 "modules-load.d/nas5xx-mcu-hwmon.conf" \
	"${STAGING}/etc/modules-load.d/nas5xx-mcu-hwmon.conf"
install -m644 cockpit/nas5xx/* "${STAGING}/usr/share/cockpit/nas5xx/"

{
	cat COPYING
	printf '\n------------------------------------------------------------------------\n\n'
	cat NOTICE
} > "${STAGING}/usr/share/doc/${PKG}/copyright"

# Payload size (excluding DEBIAN) in KiB, as required by Installed-Size.
installed_size="$(du -sk --exclude=DEBIAN "${STAGING}" | cut -f1)"

cat > "${STAGING}/DEBIAN/control" <<CONTROL
Package: ${PKG}
Version: ${DEB_VERSION}
Architecture: ${DEB_ARCH}
Maintainer: ${DEB_MAINTAINER}
Installed-Size: ${installed_size}
Depends: python3
Recommends: i2c-tools, cockpit
Section: admin
Priority: optional
Homepage: https://github.com/yatotoshka/zyxel-nas5xx-sensors
Description: Zyxel NAS5xx MCU sensor stack (hwmon module, helper, Cockpit page)
 Kernel module nas5xx_mcu_hwmon for the Holtek HT66F30 board MCU on the
 Zyxel NAS520/NAS540/NAS542 (Comcerto C2000 / LS1024A) boards, a Python
 sensor helper and a Cockpit page. Exposes board temperature (temp1_input)
 and the raw MCU tachometer byte (fan1_raw).
 .
 The kernel module is prebuilt for Linux ${KREL} (${KERNEL_DESC}). It only
 loads on a running
 kernel with the exact matching release and vermagic; rebuild the package
 against your kernel tree for anything else.
CONTROL

cat > "${STAGING}/DEBIAN/conffiles" <<CONFFILES
/etc/modules-load.d/nas5xx-mcu-hwmon.conf
CONFFILES

cat > "${STAGING}/DEBIAN/postinst" <<'POSTINST'
#!/bin/sh
# Rebuild module dependencies for the targeted kernel after installation.
set -e

KREL="@KREL@"
case "$1" in
	configure)
		if [ -d "/lib/modules/$KREL" ] && command -v depmod >/dev/null 2>&1; then
			depmod -a "$KREL" 2>/dev/null || true
		fi
		;;
esac
exit 0
POSTINST

cat > "${STAGING}/DEBIAN/postrm" <<'POSTRM'
#!/bin/sh
# Refresh module dependencies for the targeted kernel after removal.
set -e

KREL="@KREL@"
case "$1" in
	remove|purge)
		if [ -d "/lib/modules/$KREL" ] && command -v depmod >/dev/null 2>&1; then
			depmod -a "$KREL" 2>/dev/null || true
		fi
		;;
esac
exit 0
POSTRM

sed -i "s/@KREL@/${KREL}/" "${STAGING}/DEBIAN/postinst" "${STAGING}/DEBIAN/postrm"
chmod 755 "${STAGING}/DEBIAN/postinst" "${STAGING}/DEBIAN/postrm"

echo "Building ${DEBFILE} ..."
mkdir -p "${DIST}"
dpkg-deb --root-owner-group --build "${STAGING}" "${DIST}/${DEBFILE}"

( cd "${DIST}" && sha256sum "${DEBFILE}" > SHA256SUMS )

kmake clean

out="${DIST}/${DEBFILE}"
case "${out}" in
	"${REPO_ROOT}"/*) out="${out#"${REPO_ROOT}"/}" ;;
esac

echo
echo "Package:  ${out}"
echo "KERNELRELEASE: ${KREL}"
modinfo "${STAGING}/lib/modules/${KREL}/extra/nas5xx_mcu_hwmon.ko" | grep -E '^(filename|vermagic|alias|license|description|srcversion):' || true
echo "SHA256: $(sha256sum "${DIST}/${DEBFILE}" | cut -d' ' -f1)"
