KERNEL_SRC ?= /lib/modules/$(shell uname -r)/build
DESTDIR ?=
ARCH ?=
CROSS_COMPILE ?=

KERNEL_MAKE = $(MAKE) -C $(KERNEL_SRC) M=$(CURDIR)/nas5xx_mcu_hwmon \
	$(if $(ARCH),ARCH=$(ARCH)) $(if $(CROSS_COMPILE),CROSS_COMPILE=$(CROSS_COMPILE))

.PHONY: all module install clean deb fetch-kernel

all: module

module:
	$(KERNEL_MAKE) modules

install: module
	install -Dm755 userspace/nas5xx-sensors $(DESTDIR)/usr/local/sbin/nas5xx-sensors
	ln -sf nas5xx-sensors $(DESTDIR)/usr/local/sbin/nas520-sensors
	install -Dm644 modules-load.d/nas5xx-mcu-hwmon.conf \
		$(DESTDIR)/etc/modules-load.d/nas5xx-mcu-hwmon.conf
	install -d $(DESTDIR)/usr/share/cockpit/nas5xx
	install -m644 cockpit/nas5xx/* $(DESTDIR)/usr/share/cockpit/nas5xx/
	$(KERNEL_MAKE) INSTALL_MOD_PATH=$(DESTDIR) modules_install
	@echo "Installed NAS5xx sensors. Load with: sudo modprobe nas5xx_mcu_hwmon"

clean:
	$(KERNEL_MAKE) clean
	rm -rf userspace/__pycache__

# Debian package build; see README.md ("Debian package") and the scripts.
fetch-kernel:
	scripts/fetch-kernel.sh

deb:
	scripts/build-deb.sh
