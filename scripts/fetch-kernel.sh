#!/usr/bin/env bash
# Fetch and prepare the external LS1024A kernel tree used for the Debian
# package build. The tree (and its tarball) live in .build/ which is
# gitignored, so the repository stays clean.
#
# Usage: scripts/fetch-kernel.sh
#
# Environment overrides:
#   KERNEL_REF          branch or tag of petoknm/linux (default: ls1024a-7.3.y)
#   KERNEL_REPO         source repository URL (default: https://github.com/petoknm/linux)
#   KERNEL_TARBALL      use a local kernel tarball instead of downloading
#   KERNEL_DIR          where to place the prepared tree (default: .build/linux;
#                       point it at e.g. .build/linux-6.18.60+nas5xx to keep
#                       several prepared trees side by side)
#   KERNEL_CONFIG_FILE  copy this kernel .config instead of running DEFCONFIG
#                       (e.g. the config-<release> shipped in a petoknm
#                       debian-nas-build kernel image zip, which carries the
#                       exact CONFIG_LOCALVERSION of the released kernel)
#   KERNEL_BUNDLE_ZIP   URL or local path of a debian-nas-build
#                       linux-image-*.zip release bundle; its linux-image-*.deb
#                       contains boot/config-<release>, which is used like
#                       KERNEL_CONFIG_FILE (ignored when KERNEL_CONFIG_FILE is
#                       set explicitly)
#   DEFCONFIG           kernel defconfig target (default: ls1024a_defconfig)
#   ARCH                kernel architecture (default: arm)
#   CROSS_COMPILE       cross toolchain prefix (default: arm-linux-gnueabihf-;
#                       set to an empty string for a native armhf build)
#
# Space/time: tarball ~270 MB, extracted tree ~2.7 GB, prepared tree
# (~2.9 GB with generated files). 'make modules_prepare' takes a few
# minutes depending on the machine and host compiler.
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${REPO_ROOT}/.build"
KERNEL_DIR="${KERNEL_DIR:-${BUILD_DIR}/linux}"
KERNEL_REF="${KERNEL_REF:-ls1024a-7.3.y}"
KERNEL_REPO="${KERNEL_REPO:-https://github.com/petoknm/linux}"
KERNEL_TARBALL="${KERNEL_TARBALL:-${BUILD_DIR}/linux-${KERNEL_REF}.tar.gz}"
KERNEL_BUNDLE_ZIP="${KERNEL_BUNDLE_ZIP:-}"
DEFCONFIG="${DEFCONFIG:-ls1024a_defconfig}"
ARCH="${ARCH:-arm}"
CROSS_COMPILE="${CROSS_COMPILE-arm-linux-gnueabihf-}"

mkdir -p "${BUILD_DIR}"

kmake() {
	make -C "${KERNEL_DIR}" ARCH="${ARCH}" \
		${CROSS_COMPILE:+CROSS_COMPILE="${CROSS_COMPILE}"} \
		-j"$(nproc)" "$@"
}

# Extract boot/config-<release> from a debian-nas-build kernel image bundle
# (zip with a linux-image-*.deb inside) and copy it into .build/. Prints the
# path of the copied config file.
bundle_config() {
	local src="$1" tmp deb cfg rel
	for tool in unzip ar tar; do
		command -v "${tool}" >/dev/null 2>&1 || die "bundle config needs '${tool}'"
	done
	tmp="$(mktemp -d "${BUILD_DIR}/bundle.XXXXXX")"
	if [[ -f "${src}" ]]; then
		# Local bundle; copy so the original is never touched.
		cp "${src}" "${tmp}/bundle.zip"
	else
		echo "Downloading kernel bundle ${src} ..."
		curl -fL --retry 3 -o "${tmp}/bundle.zip" "${src}"
	fi
	unzip -o -q "${tmp}/bundle.zip" 'linux-image-*.deb' -d "${tmp}"
	deb="$(find "${tmp}" -maxdepth 1 -name 'linux-image-*.deb' -print -quit)"
	[[ -n "${deb}" ]] || die "no linux-image-*.deb inside the bundle zip"
	trap 'rm -rf "${tmp}"' RETURN
	( cd "${tmp}" && ar x "$(basename "${deb}")" )
	# ar members are debian-binary, control.tar.* and data.tar.*;
	# GNU tar autodetects the data.tar.* compression.
	tar -xf "${tmp}"/data.tar.* -C "${tmp}"
	cfg="$(find "${tmp}" -type f -path '*/boot/config-*' -print -quit)"
	[[ -n "${cfg}" ]] || die "no boot/config-* inside ${deb}"
	rel="$(basename "${cfg}")"
	cp "${cfg}" "${BUILD_DIR}/${rel}"
	echo "${BUILD_DIR}/${rel}"
}

if [[ ! -f "${KERNEL_DIR}/Makefile" ]]; then
	if [[ ! -f "${KERNEL_TARBALL}" ]]; then
		# Branches and tags use different codeload paths; try both.
		url="https://codeload.github.com/${KERNEL_REPO#https://github.com/}/tar.gz/refs/heads/${KERNEL_REF}"
		echo "Downloading ${KERNEL_REPO} (${KERNEL_REF}) ..."
		if ! curl -fL --retry 3 -o "${KERNEL_TARBALL}" "${url}"; then
			url="https://codeload.github.com/${KERNEL_REPO#https://github.com/}/tar.gz/refs/tags/${KERNEL_REF}"
			curl -fL --retry 3 -o "${KERNEL_TARBALL}" "${url}"
		fi
	fi
	echo "Extracting ${KERNEL_TARBALL} ..."
	# awk consumes the whole listing (avoid SIGPIPE from head under pipefail).
	topdir="$(tar -tzf "${KERNEL_TARBALL}" | awk -F/ 'NR == 1 { print $1 }')"
	tar -xzf "${KERNEL_TARBALL}" -C "${BUILD_DIR}"
	rm -rf "${KERNEL_DIR}"
	mv "${BUILD_DIR}/${topdir}" "${KERNEL_DIR}"
else
	echo "Kernel source already present: ${KERNEL_DIR}"
fi

if [[ ! -f "${KERNEL_DIR}/.config" ]]; then
	if [[ -z "${KERNEL_CONFIG_FILE:-}" && -n "${KERNEL_BUNDLE_ZIP}" ]]; then
		KERNEL_CONFIG_FILE="$(bundle_config "${KERNEL_BUNDLE_ZIP}")"
	fi
	if [[ -n "${KERNEL_CONFIG_FILE:-}" ]]; then
		[[ -f "${KERNEL_CONFIG_FILE}" ]] || die "KERNEL_CONFIG_FILE not found: ${KERNEL_CONFIG_FILE}"
		echo "Configuring kernel from ${KERNEL_CONFIG_FILE} ..."
		cp "${KERNEL_CONFIG_FILE}" "${KERNEL_DIR}/.config"
		# Refresh .config so symbols missing from the copied file are settled.
		kmake olddefconfig
	else
		echo "Configuring kernel (${DEFCONFIG}) ..."
		kmake "${DEFCONFIG}"
	fi
fi

if [[ ! -f "${KERNEL_DIR}/include/generated/asm-offsets.h" || ! -f "${KERNEL_DIR}/include/config/auto.conf" ]]; then
	echo "Preparing kernel (modules_prepare) ..."
	kmake modules_prepare
fi

KREL="$(kmake -s kernelrelease)"
echo "Kernel tree ready: ${KERNEL_DIR}"
echo "KERNELRELEASE: ${KREL}"
