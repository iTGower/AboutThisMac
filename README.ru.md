# About This Mac

[English](README.md) | **Русский**

![macOS](https://shields.io15.0%2B-blue)
![Architecture](https://shields.io)
![Swift](https://shields.io)
[![License: MIT](https://shields.io)](LICENSE)
[![Build Status](https://github.comAboutThisMac/actions/workflows/build.yml/badge.svg)](https://github.comAboutThisMac/actions/workflows/build.yml)

**Ваш Mac. С первого взгляда.**
Нативная утилита для macOS в стиле классического окна «Об этом Mac», расширенная мониторингом аппаратных сенсоров в реальном времени, живой телеметрией SMART-температур SSD/NVMe, настройкой кривой вентиляторов и глубокой диагностикой звука, дисплеев, сети и накопителей.

---

## Обзор (Overview)

Мгновенная сводка об аппаратном и программном обеспечении вашего Mac: версия и сборка macOS, точный идентификатор модели, количество ядер процессора, оперативная память, графика с поддержкой Metal, подключённые дисплеи, загрузочный диск, загрузчик (`Apple iBoot` / `OpenCore`) и скрытие серийного номера по клику.

<p align="center">
  <img src="screenshots/overview.png" alt="Обзор системы" width="760">
</p>

---

## Дисплеи (Displays)

Просмотр всех подключённых мониторов с нативным и масштабируемым разрешением интерфейса, частотой обновления (от 60 Гц до 240 Гц+), физическими размерами, плотностью пикселей (PPI), запасом яркости HDR/EDR и интерфейсами подключения (`DisplayPort`, `HDMI`, `USB-C`, `Thunderbolt`).

<table>
  <tr>
    <td width="50%"><img src="screenshots/displays-1.png" alt="Основной дисплей"></td>
    <td width="50%"><img src="screenshots/displays-2.png" alt="Дисплей с высокой частотой обновления"></td>
  </tr>
</table>

### Детали дисплея (Popover)

Нажмите на карточку любого монитора, чтобы открыть всплывающее окно с подробными характеристиками: физическим разрешением, цветовым профилем, PPI, запасом HDR и идентификаторами производителя/модели.

<table>
  <tr>
    <td width="50%"><img src="screenshots/displays-popover-1.png" alt="Характеристики LG 5K"></td>
    <td width="50%"><img src="screenshots/displays-popover-2.png" alt="Характеристики 240Hz HDR монитора"></td>
  </tr>
</table>

---

## Хранилище (Storage)

Наглядная картина всех подключённых накопителей: установленные версии macOS, свободное место, индикатор заполнения, живые бейджи **температуры SSD/NVMe (`°C`)**, **шины Thunderbolt / USB4** и смонтированные образы дисков.

<table>
  <tr>
    <td width="50%"><img src="screenshots/storage-1.png" alt="Загрузочный диск"></td>
    <td width="50%"><img src="screenshots/storage-2.png" alt="Встроенный SSD Apple Fabric"></td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/storage-3.png" alt="Внешний USB-накопитель"></td>
    <td width="50%"><img src="screenshots/storage-4.png" alt="Дополнительный том macOS"></td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/storage-tb.png" alt="Шина Thunderbolt / USB4"></td>
    <td width="50%"><img src="screenshots/storage-dmg.png" alt="Смонтированный образ диска"></td>
  </tr>
</table>

### Детали накопителя и S.M.A.R.T. (Popover)

Нажмите на любой том, чтобы увидеть точку монтирования, файловую систему, протокол и скорость шины, имя BSD, модель устройства, версию прошивки, серийный номер, живую **телеметрию NVMe SMART** и кнопки **монтирования/размонтирования раздела EFI**.

<table>
  <tr>
    <td width="50%"><img src="screenshots/storage-popover-usb.png" alt="Детали USB-накопителя"></td>
    <td width="50%"><img src="screenshots/storage-popover-nvme.png" alt="Детали Apple NVMe SMART"></td>
  </tr>
</table>

---

## Звук (Audio)

Переключение устройств вывода и ввода (`Встроенные`, `USB`, `DisplayPort`, `HDMI`, `Bluetooth`), выбор многоканальных аппаратных источников (`Line In` / `Mic-In`), регулировка громкости и баланса, смена частоты дискретизации и откалиброванный индикатор уровня микрофона (`-46...0 dB`).

<table>
  <tr>
    <td width="50%"><img src="screenshots/audio-output-1.png" alt="Вывод USB Audio"></td>
    <td width="50%"><img src="screenshots/audio-output-2.png" alt="USB-C аудио и частота дискретизации"></td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/audio-output-3.png" alt="Встроенные динамики Mac mini"></td>
    <td width="50%"><img src="screenshots/audio-output-list.png" alt="Список устройств вывода"></td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/audio-input.png" alt="Индикатор уровня микрофона"></td>
    <td width="50%"><img src="screenshots/audio-input-list.png" alt="Список устройств ввода"></td>
  </tr>
</table>

---

## Сенсоры и управление охлаждением

Мониторинг температур процессора (CPU), графики (GPU), накопителя Apple SSD, памяти и модуля Wi-Fi в реальном времени, графики истории температур, энергопотребление в ваттах и настройка **4-точечной кривой вентиляторов** через `FanHelper`.

<table>
  <tr>
    <td width="50%"><img src="screenshots/sensors.png" alt="Термодатчики"></td>
    <td width="50%"><img src="screenshots/sensors-power.png" alt="Энергопотребление и график температур"></td>
  </tr>
</table>

<p align="center">
  <img src="screenshots/fan-control.png" alt="4-точечная кривая вентиляторов" width="760">
</p>

---

## Сеть и диагностика (Network)

Просмотр активных интерфейсов Ethernet и Wi-Fi с читаемыми названиями чипсетов контроллеров (например, `Apple / Broadcom BCM4388 Wi-Fi 6E`), скорости загрузки/отдачи, живой диагностики **Ping / Jitter / Потери пакетов** до роутера и `1.1.1.1`, быстрой смены DNS и статуса AirDrop/AWDL.

<table>
  <tr>
    <td width="50%"><img src="screenshots/network-1.png" alt="Скорость сети и диагностика Ping"></td>
    <td width="50%"><img src="screenshots/network-2.png" alt="Контроллер Ethernet и быстрый DNS"></td>
  </tr>
</table>

---

## Bluetooth и поддержка

Просмотр чипсета локального контроллера Bluetooth, прошивки, транспорта, MAC-адреса и уровня заряда/сигнала (RSSI) сопряжённых устройств — а также экспорт полного отчёта о системе (`⌘⇧E`) и проверка обновлений на GitHub во вкладке «Поддержка».

<table>
  <tr>
    <td width="50%"><img src="screenshots/bluetooth.png" alt="Контроллер и устройства Bluetooth"></td>
    <td width="50%"><img src="screenshots/support.png" alt="Поддержка и экспорт отчёта"></td>
  </tr>
</table>

---

## Системные требования

* **ОС:** macOS 15.0 (Sequoia) или новее
* **Архитектура:** Apple Silicon (M1 / M2 / M3 / M4 и новее) или процессоры Intel (включая OpenCore Hackintosh)

## Установка

1. Перейдите на страницу **[Releases](../../releases)** и скачайте нужный установщик `.dmg`:
   * `About This Mac-vX.X.X-arm64.dmg` — для Mac на **Apple Silicon**
   * `About This Mac-vX.X.X-x86_64.dmg` — для Mac на базе **Intel**
   * `About This Mac-vX.X.X-universal.dmg` — **универсальная** сборка (подходит для всех Mac)
2. Откройте скачанный `.dmg` и перетащите **About This Mac** в папку **Программы (Applications)**.

<p align="center">
  <img src="screenshots/dmg-installer.png" alt="Установщик DMG" width="640">
</p>

### Первый запуск (Gatekeeper)

Поскольку приложение не подписано платным сертификатом Apple Developer, при первом запуске macOS может заблокировать его:
* **Вариант 1 (Системные настройки):** откройте **Системные настройки → Конфиденциальность и безопасность**, прокрутите вниз и нажмите **Подтвердить вход**.
* **Вариант 2 (Терминал):** снимите атрибут карантина командой:
  ```bash
  xattr -cr "/Applications/About This Mac.app"
  ```

### Индикатор уровня микрофона на Hackintosh (с отключённым AMFI)

На системах Hackintosh с параметром загрузки `amfi_get_out_of_my_way=1` macOS блокирует системный запрос доступа к микрофону для ad-hoc сборок. Чтобы вручную выдать доступ в Терминале и перезапустить программу:

```bash
sqlite3 ~/Library/Application\ Support/com.apple.TCC/TCC.db "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags) VALUES ('kTCCServiceMicrophone', 'com.opusit.About-This-Mac', 0, 2, 4, 1, 0);"
```

## Сборка из исходного кода

```bash
git clone https://github.com
cd AboutThisMac
chmod +x build.sh
./build.sh
```

## Лицензия

Проект распространяется под лицензией MIT — подробности в файле [LICENSE](LICENSE).

## Автор

**Made by opusiT**
**2026 iTGower** ([@iTGower](https://github.com)) & **2024 Perez987** ([@Perez987](https://github.com))
