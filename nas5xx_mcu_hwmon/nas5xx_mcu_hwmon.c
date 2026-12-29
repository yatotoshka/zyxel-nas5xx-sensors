// SPDX-License-Identifier: GPL-2.0
/*
 * Zyxel NAS5xx board MCU hwmon driver.
 *
 * The board MCU (Holtek HT66F30 on NAS5xx) at I2C bus 0 address 0x0a exposes:
 *   reg 0x07 - temperature in degrees Celsius
 *   reg 0x08 - fan tachometer raw register
 *
 * The MCU is only read by this driver.
 *
 * The tachometer register is exposed as a custom read-only sysfs attribute
 * `fan1_raw` on the hwmon device, NOT as the standard hwmon `fan1_input`:
 * standard hwmon fan values are RPM, and the conversion from the raw MCU
 * tachometer byte to RPM is not documented, so publishing the raw byte as
 * RPM would be misleading. Only the temperature is exposed through the
 * standard hwmon channels.
 */
#include <linux/err.h>
#include <linux/hwmon.h>
#include <linux/i2c.h>
#include <linux/init.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/sysfs.h>

#define NAS5XX_MCU_I2C_BUS	0
#define NAS5XX_MCU_ADDR		0x0a
#define NAS5XX_MCU_REG_TEMP	0x07
#define NAS5XX_MCU_REG_TACH	0x08

static umode_t nas5xx_is_visible(const void *drvdata,
				 enum hwmon_sensor_types type,
				 u32 attr, int channel)
{
	switch (type) {
	case hwmon_temp:
		if (attr == hwmon_temp_input || attr == hwmon_temp_label)
			return 0444;
		break;
	default:
		break;
	}
	return 0;
}

static int nas5xx_read(struct device *dev, enum hwmon_sensor_types type,
		       u32 attr, int channel, long *val)
{
	struct i2c_client *client = dev_get_drvdata(dev);
	int ret;

	switch (type) {
	case hwmon_temp:
		if (attr != hwmon_temp_input)
			return -EOPNOTSUPP;
		ret = i2c_smbus_read_byte_data(client, NAS5XX_MCU_REG_TEMP);
		if (ret < 0)
			return ret;
		*val = (long)ret * 1000;
		return 0;
	default:
		return -EOPNOTSUPP;
	}
}

static int nas5xx_read_string(struct device *dev,
			      enum hwmon_sensor_types type,
			      u32 attr, int channel, const char **str)
{
	switch (type) {
	case hwmon_temp:
		if (attr == hwmon_temp_label) {
			*str = "Board (MCU)";
			return 0;
		}
		break;
	default:
		break;
	}
	return -EOPNOTSUPP;
}

static const struct hwmon_ops nas5xx_hwmon_ops = {
	.is_visible = nas5xx_is_visible,
	.read = nas5xx_read,
	.read_string = nas5xx_read_string,
};

static const struct hwmon_channel_info * const nas5xx_hwmon_info[] = {
	HWMON_CHANNEL_INFO(temp, HWMON_T_INPUT | HWMON_T_LABEL),
	NULL
};

static const struct hwmon_chip_info nas5xx_chip_info = {
	.ops = &nas5xx_hwmon_ops,
	.info = nas5xx_hwmon_info,
};

/*
 * Raw fan tachometer byte (MCU register 0x08), read-only custom attribute.
 * Deliberately not a standard hwmon fan channel: hwmon fan values are RPM
 * and the RPM conversion for this MCU register is not documented.
 */
static ssize_t fan1_raw_show(struct device *dev,
			     struct device_attribute *attr, char *buf)
{
	struct i2c_client *client = dev_get_drvdata(dev);
	int ret;

	ret = i2c_smbus_read_byte_data(client, NAS5XX_MCU_REG_TACH);
	if (ret < 0)
		return ret;

	return sysfs_emit(buf, "%d\n", ret);
}
static DEVICE_ATTR_RO(fan1_raw);

static struct attribute *nas5xx_fan_attrs[] = {
	&dev_attr_fan1_raw.attr,
	NULL
};

static const struct attribute_group nas5xx_fan_group = {
	.attrs = nas5xx_fan_attrs,
};

static const struct attribute_group *nas5xx_fan_groups[] = {
	&nas5xx_fan_group,
	NULL
};

static int nas5xx_probe(struct i2c_client *client)
{
	struct device *hwmon_dev;

	hwmon_dev = devm_hwmon_device_register_with_info(&client->dev,
							 "nas5xx_mcu",
							 client,
							 &nas5xx_chip_info,
							 nas5xx_fan_groups);
	if (IS_ERR(hwmon_dev))
		return PTR_ERR(hwmon_dev);

	return 0;
}

static void nas5xx_remove(struct i2c_client *client)
{
}

static const struct i2c_device_id nas5xx_id[] = {
	{ "nas5xx-mcu", 0 },
	{ "nas520-mcu", 0 },
	{ "zyxel,sensors", 0 },
	{ }
};
MODULE_DEVICE_TABLE(i2c, nas5xx_id);

static const struct of_device_id nas5xx_of_match[] = {
	{ .compatible = "zyxel,sensors" },
	{ }
};
MODULE_DEVICE_TABLE(of, nas5xx_of_match);

static struct i2c_driver nas5xx_driver = {
	.driver = {
		.name = "nas5xx-mcu",
		.of_match_table = nas5xx_of_match,
	},
	.probe = nas5xx_probe,
	.remove = nas5xx_remove,
	.id_table = nas5xx_id,
};

static struct i2c_client *nas5xx_client;

static int __init nas5xx_mcu_hwmon_init(void)
{
	struct i2c_adapter *adap;
	struct i2c_board_info info = {
		I2C_BOARD_INFO("nas5xx-mcu", NAS5XX_MCU_ADDR),
	};
	int ret;

	ret = i2c_add_driver(&nas5xx_driver);
	if (ret)
		return ret;

	/* NAS5xx upstream DTS provides a "zyxel,sensors" device at 0x0a. */
	if (of_find_compatible_node(NULL, NULL, "zyxel,sensors"))
		return 0;

	/* Legacy DTS fallback: instantiate the client manually on I2C bus 0. */
	adap = i2c_get_adapter(NAS5XX_MCU_I2C_BUS);
	if (!adap) {
		i2c_del_driver(&nas5xx_driver);
		return -ENODEV;
	}

	nas5xx_client = i2c_new_client_device(adap, &info);
	i2c_put_adapter(adap);
	if (IS_ERR(nas5xx_client)) {
		ret = PTR_ERR(nas5xx_client);
		nas5xx_client = NULL;
		i2c_del_driver(&nas5xx_driver);
		return ret;
	}

	return 0;
}

static void __exit nas5xx_mcu_hwmon_exit(void)
{
	if (nas5xx_client) {
		i2c_unregister_device(nas5xx_client);
		nas5xx_client = NULL;
	}
	i2c_del_driver(&nas5xx_driver);
}

module_init(nas5xx_mcu_hwmon_init);
module_exit(nas5xx_mcu_hwmon_exit);

MODULE_SOFTDEP("pre: i2c_ls1024a");
MODULE_DESCRIPTION("Zyxel NAS5xx MCU hwmon driver");
MODULE_LICENSE("GPL");
