KERNEL_SRC ?= /lib/modules/$(shell uname -r)/build
DESTDIR ?=
ARCH ?=
CROSS_COMPILE ?=

KERNEL_MAKE = $(MAKE) -C $(KERNEL_SRC) M=$(CURDIR)/nas520_mcu_hwmon \
	$(if $(ARCH),ARCH=$(ARCH)) $(if $(CROSS_COMPILE),CROSS_COMPILE=$(CROSS_COMPILE))

.PHONY: all module install clean

all: module

module:
	$(KERNEL_MAKE) modules

install: module
	install -Dm755 userspace/nas520-sensors $(DESTDIR)/usr/local/sbin/nas520-sensors
	install -Dm644 modules-load.d/nas520-mcu-hwmon.conf \
		$(DESTDIR)/etc/modules-load.d/nas520-mcu-hwmon.conf
	install -d $(DESTDIR)/usr/share/cockpit/nas520
	install -m644 cockpit/nas520/* $(DESTDIR)/usr/share/cockpit/nas520/
	$(KERNEL_MAKE) INSTALL_MOD_PATH=$(DESTDIR) modules_install
	@echo "Installed nas520-sensors. Load with: sudo modprobe nas520_mcu_hwmon"

clean:
	$(KERNEL_MAKE) clean
	rm -f userspace/__pycache__/*.pyc
