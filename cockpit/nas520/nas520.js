(function () {
    "use strict";

    const $ = (id) => document.getElementById(id);

    const I18N = {
        en: {
            title: "NAS520 Sensors",
            refresh: "Refresh",
            temp_title: "Board / CPU temperature",
            temp_note: "MCU I2C 0x0a, register 0x07",
            pwm_title: "Fan: PWM",
            pwm_note: "PWM4 0x9045802C",
            rpm_title: "Fan speed",
            tach_note: "MCU I2C 0x0a, register 0x08 (raw tach)",
            load_title: "Load average / uptime",
            loading: "Loading…",
            updated: "Updated: ",
            rpm: "rpm",
            rpm_estimate: "≈ {rpm} {unit}",
            tach_line: "MCU tach: {hex} ({raw}); PWM-based estimate, not a tachometer",
            pwm_line: "PWM4: {hex} / {max} (0x9045802C)",
            uptime: "Uptime: {parts}",
            uptime_d: "{n} d",
            uptime_h: "{n} h",
            uptime_m: "{n} min",
            parse_error: "Failed to parse response: {err}",
            read_error: "Sensor read error: {err}",
            model_default: "Zyxel NAS520",
        },
        ru: {
            title: "NAS520 Sensors",
            refresh: "Обновить",
            temp_title: "Температура платы / CPU",
            temp_note: "MCU I2C 0x0a, регистр 0x07",
            pwm_title: "Вентилятор: PWM",
            pwm_note: "PWM4 0x9045802C",
            rpm_title: "Скорость вентилятора",
            tach_note: "MCU I2C 0x0a, регистр 0x08 (raw tach)",
            load_title: "Load average / uptime",
            loading: "Загрузка…",
            updated: "Обновлено: ",
            rpm: "об/мин",
            rpm_estimate: "≈ {rpm} {unit}",
            tach_line: "MCU tach: {hex} ({raw}); оценка по PWM, не тахометр",
            pwm_line: "PWM4: {hex} / {max} (0x9045802C)",
            uptime: "Uptime: {parts}",
            uptime_d: "{n} д",
            uptime_h: "{n} ч",
            uptime_m: "{n} мин",
            parse_error: "Не удалось разобрать ответ: {err}",
            read_error: "Ошибка чтения датчиков: {err}",
            model_default: "Zyxel NAS520",
        },
    };

    function detectLanguage() {
        let candidate = "";
        try {
            if (typeof cockpit !== "undefined" && cockpit.language) {
                candidate = String(cockpit.language);
            }
        } catch (e) {
            candidate = "";
        }
        if (!candidate) {
            candidate = (navigator.language || document.documentElement.lang || "en");
        }
        return candidate.toLowerCase().startsWith("ru") ? "ru" : "en";
    }

    const lang = detectLanguage();
    const t = (key, vars) => {
        let text = (I18N[lang] && I18N[lang][key]) || I18N.en[key] || key;
        if (vars) {
            Object.keys(vars).forEach((name) => {
                text = text.split("{" + name + "}").join(String(vars[name]));
            });
        }
        return text;
    };

    function applyLanguage() {
        document.documentElement.lang = lang;
        document.title = t("title");
        document.querySelectorAll("[data-i18n]").forEach((el) => {
            el.textContent = t(el.getAttribute("data-i18n"));
        });
        const model = $("model");
        if (model && (!model.textContent || model.textContent === I18N.en.model_default || model.textContent === I18N.ru.model_default)) {
            model.textContent = t("model_default");
        }
        $("updated").textContent = t("loading");
    }

    function formatUptime(seconds) {
        if (typeof seconds !== "number") return "";
        const days = Math.floor(seconds / 86400);
        const hours = Math.floor((seconds % 86400) / 3600);
        const mins = Math.floor((seconds % 3600) / 60);
        const parts = [];
        if (days) parts.push(t("uptime_d", { n: days }));
        if (hours) parts.push(t("uptime_h", { n: hours }));
        parts.push(t("uptime_m", { n: mins }));
        return t("uptime", { parts: parts.join(" ") });
    }

    function showError(text) {
        const box = $("error");
        box.textContent = text;
        box.hidden = false;
    }

    function clearError() {
        $("error").hidden = true;
    }

    function render(d) {
        const temp = typeof d.temperature_c === "number"
            ? d.temperature_c.toFixed(1).replace(/\.0$/, "") + " °C"
            : "—";
        $("temperature").textContent = temp;

        const duty = typeof d.fan_duty_percent === "number"
            ? d.fan_duty_percent.toFixed(1) + "%"
            : "—";
        $("duty").textContent = duty;
        if (typeof d.fan_pwm_raw === "number") {
            $("pwm_raw").textContent = t("pwm_line", {
                hex: d.fan_pwm_hex,
                max: d.fan_pwm_max,
            });
        }

        const rpm = typeof d.fan_rpm_estimate === "number"
            ? t("rpm_estimate", { rpm: d.fan_rpm_estimate, unit: t("rpm") })
            : "—";
        $("rpm").textContent = rpm;
        if (typeof d.fan_tach_raw === "number") {
            $("tach_raw").textContent = t("tach_line", {
                hex: d.fan_tach_hex,
                raw: d.fan_tach_raw,
            });
        }

        if (Array.isArray(d.load) && d.load.length >= 3) {
            $("load").textContent = d.load.map((x) => x.toFixed(2)).join(" / ");
        }
        $("uptime").textContent = formatUptime(d.uptime_s);
        if (d.model) $("model").textContent = d.model;

        $("updated").textContent = t("updated") + new Date().toLocaleTimeString();
    }

    function refresh() {
        const proc = cockpit.spawn(
            ["/usr/bin/sudo", "-n", "/usr/local/sbin/nas520-sensors"],
            { err: "message" }
        );
        proc.done(function (data) {
            clearError();
            try {
                render(JSON.parse(data));
            } catch (e) {
                showError(t("parse_error", { err: e }));
            }
        });
        proc.fail(function (ex, data) {
            showError(t("read_error", { err: data || ex }));
        });
    }

    applyLanguage();
    $("refresh").addEventListener("click", refresh);
    refresh();
    setInterval(refresh, 5000);
})();
