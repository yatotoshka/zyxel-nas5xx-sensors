#!/usr/bin/env bash
# Fetch and prepare the external LS1024A kernel tree used for the Debian
# package build. The tree (and its tarball) live in .build/ which is
# gitignored, so the repository stays clean.
#
# Usage: scripts/fetch-kernel.sh
#
# Environment overrides:
#   KERNEL_REF     branch or tag of petoknm/linux (default: ls1024a-7.3.y)
#   KERNEL_REPO    source repository URL (default: https://github.com/petoknm/linux)
#   KERNEL_TARBALL use a local kernel tarball instead of downloading
#   DEFCONFIG      kernel defconfig target (default: ls1024a_defconfig)
#   ARCH           kernel architecture (default: arm)
#   CROSS_COMPILE  cross toolchain prefix (default: arm-linux-gnueabihf-;
#                  set to an empty string for a native armhf build)
#
# Space/time: tarball ~270 MB, extracted tree ~2.7 GB, prepared tree
# (~2.9 GB with generated files). 'make modules_prepare' takes a few
# minutes depending on the machine and host compiler.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${REPO_ROOT}/.build"
KERNEL_DIR="${BUILD_DIR}/linux"
KERNEL_REF="${KERNEL_REF:-ls1024a-7.3.y}"
KERNEL_REPO="${KERNEL_REPO:-https://github.com/petoknm/linux}"
KERNEL_TARBALL="${KERNEL_TARBALL:-${BUILD_DIR}/linux-${KERNEL_REF}.tar.gz}"
DEFCONFIG="${DEFCONFIG:-ls1024a_defconfig}"
ARCH="${ARCH:-arm}"
CROSS_COMPILE="${CROSS_COMPILE-arm-linux-gnueabihf-}"

mkdir -p "${BUILD_DIR}"

kmake() {
	make -C "${KERNEL_DIR}" ARCH="${ARCH}" \
		${CROSS_COMPILE:+CROSS_COMPILE="${CROSS_COMPILE}"} \
		-j"$(nproc)" "$@"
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
	echo "Configuring kernel (${DEFCONFIG}) ..."
	kmake "${DEFCONFIG}"
fi

if [[ ! -f "${KERNEL_DIR}/include/generated/asm-offsets.h" || ! -f "${KERNEL_DIR}/include/config/auto.conf" ]]; then
	echo "Preparing kernel (modules_prepare) ..."
	kmake modules_prepare
fi

KREL="$(kmake -s kernelrelease)"
echo "Kernel tree ready: ${KERNEL_DIR}"
echo "KERNELRELEASE: ${KREL}"
