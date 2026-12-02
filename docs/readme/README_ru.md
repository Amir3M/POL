# AMiR VPN

Based on Firefox IP Protection by Mozilla.

[English](../../README.md) · [فارسی](README_fa.md) · [Русский](README_ru.md) · [简体中文](README_zh.md)

| Платформа | Стабильная версия |
| --- | --- |
| Android 7 и новее | [APK с подписью](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-android.apk) |
| Windows x64 | [Установщик](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-windows-setup-x64.exe) · [Переносной ZIP](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-windows-x64.zip) |
| Linux x64 | [Пакет Debian / Ubuntu](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-linux-x64.deb) · [Переносной архив](https://github.com/Amir3M/POL/releases/latest/download/amir-vpn-linux-x64.tar.gz) |

В Android, Windows и Linux режим WARP можно выбрать в **Settings → WARP → WARP mode**. В режиме **Automatic** приложение сначала подключается к Mozilla напрямую и при неудаче пробует путь через WARP. Режим **WARP only** использует сеть Cloudflare для выхода в интернет и требует подтверждения. В настройках маршрутизации можно выбрать, для каких адресов использовать WARP.

Войдите в свою учётную запись Mozilla. Приложение показывает доступную для неё квоту. Начиная с версии 1.0.4 приложение загружает стабильные обновления из этого репозитория и запускает установщик. Система может запросить разрешение на установку или пароль администратора. Для ручной проверки откройте **About → Check for updates**.

[Стабильная версия, исходный код и контрольные суммы](https://github.com/Amir3M/POL/releases/latest) · [GNU GPL v3](../../LICENSE)
