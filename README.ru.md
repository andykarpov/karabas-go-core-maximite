# Ядро Colour Maximite для Karabas Go / Mini / Mini G

[English version](README.md)

Colour Maximite (Geoff Graham, 2012: PIC32MX795 на 80 МГц, MMBasic 4.5, 480 × 432 в 8 цветах, SD-карта, звук) для плат семейства Karabas Go (Xilinx Spartan-6 XC6SLX25). Вместо PIC32 — софт-процессор VexRiscv (RV32IM, 75 МГц, кэши 32 КБ, 2 пути), на нём — оригинальный MMBasic 4.5 Maximite, собранный из исходников под RISC-V поверх слоя, который изображает нужные ему части PIC32; видео, накопители и звук — в RTL.

| Плата | Видео | Звук |
|---|---|---|
| Karabas Go | VGA | I2S ЦАП (PCM5102) |
| Karabas Mini | HDMI | HDMI, аналоговый выход (сигма-дельта) |
| Karabas Mini G | HDMI | HDMI, I2S ЦАП |

Файл ядра [`src/maximite.kg`](src/maximite.kg) — один на все три платы (он же приложен к релизам GitHub). Внутри MMBasic: он распространяется с разрешения Geoff Graham.

Состояние: проверено на Mini G (экран, клавиатура, полноэкранный редактор, графика и режим 4, диск A: и SD-карта, часы, звук). Сборки для Go и Mini на платах ещё не запускались.

Скорость: BASIC — около 0.84 от оригинального Maximite (тесты Rugg / Feldman BM1–BM8 против опубликованных замеров 2012 года).

Есть и порт на плату **MiST** (см. [MiST](#mist)).

Содержание: [Начало](#начало) · [Диски](#диски) · [Клавиши](#клавиши) · [Часы](#часы) · [Звук](#звук) · [Консоль по USB](#консоль-по-usb) · [Чего нет](#чего-нет) · [MiST](#mist) · [Как устроено](#как-устроено) · [Сборка](#сборка) · [Лицензии и исходники](#лицензии-и-исходники)

## Начало

1. Скопируйте `maximite.kg` в корень SD-карты.
2. Для диска B: (SD-карта Maximite) положите образ тома FAT в `/maximite/sd.img` (см. [Диски](#диски)).
3. Выберите Colour Maximite в меню ядер: логотип Maximite, `Colour Maximite MMBasic V4.5`, дата и время, приглашение `>`.

Работает руководство пользователя Colour Maximite (MMBasic 4.5): команды, графика, файлы, звук.

## Диски

- **A:** — внутренний флеш-диск Maximite (около 160 КБ). Хранится в `/maximite/saves/drivea.sav`, прошивка создаёт его сама при первом запуске. Ядро сохраняет изменения через 0.3 с после последней записи и перед загрузкой другого ядра; там же — флеш-настройки (`CONFIG ...`). Удалите файл — диск A: станет пустым. PLAYMOD, как и на Maximite, играет только с A:: `COPY "B:SONG.MOD" TO "A:SONG.MOD"`.
- **B:** — SD-карта Maximite: файл-образ тома FAT12 / FAT16 / FAT32 (с таблицей разделов или без), выбирается пунктом OSD **SD card** (`/maximite/*.img`, по умолчанию `/maximite/sd.img`). Имена 8.3, как на Maximite. Новый образ в Linux: `mkfs.fat -C -F 16 -n MAXIMITE sd.img 65536` (64 МБ), файлы в него: `mcopy -i sd.img FILE.BAS ::`. Файл только для чтения — защищённая от записи карта; выбор другого образа в OSD — смена карты.

## Клавиши

Клавиатура платы — PS/2-клавиатура Maximite (его Keyboard.c работает как есть): функциональные клавиши, клавиши полноэкранного редактора (`EDIT`), Ctrl+C останавливает программу.

| Клавиша | Действие |
|---|---|
| F12 | Сброс (пункт OSD Reset) |

## Часы

Часы Maximite (DS1307 на его шине I2C) — это часы платы: дата и время верны с самого старта, `TIME$ = ...` / `DATE$ = ...` ставят часы платы.

## Звук

SOUND, PWM, TONE и PLAYMOD (MOD-файлы с A:) как на Maximite: правый выход (на Maximite — моно) и левый идут в HDMI и ЦАП платы (Mini — аналоговый выход). Линейный вход платы подмешивается.

## Консоль по USB

USB-консоль Maximite — USB serial платы (в Linux — порт `-if02` платы). Вывод MMBasic идёт на экран и в порт, ввод из порта набирается как с клавиатуры: программу можно вставить построчно.

## Чего нет

- Выводы Maximite (`SETPIN`, `PIN()`), его последовательные порты COM1 / COM2, I2C, 1-Wire и CAN: команды принимаются, но ни к чему не подключены.
- Композитный видеовыход: только VGA, 640 × 480 с картинкой 480 × 432 по центру.

## MiST

Та же машина и тот же ROM MMBasic на MiST (Cyclone III EP3C25, SDRAM 32 МБ): `src/mist`. **На MiST ещё не проверялось** (собрано, тайминги выполнены, проверено в симуляции с настоящими `user_io` / `data_io` из mist-modules). SRAM на MiST нет: кадр и RAM MMBasic лежат в SDRAM; кэши процессора — по 16 КБ (блочная память EP3C25), поэтому BASIC немного медленнее, чем на Karabas.

Файлы в корне SD-карты MiST:

| Файл | Что это |
|---|---|
| `maximite.rbf` | ядро ([`src/mist/maximite.rbf`](src/mist/maximite.rbf)) |
| `MAXIMITE.ROM` | MMBasic ([`src/mist/MAXIMITE.ROM`](src/mist/MAXIMITE.ROM), тот же ROM, что в `maximite.kg`); прошивка MiST загружает его при запуске ядра |
| `MAXIMITE.HD0` | диск B: (SD-карта Maximite): образ тома FAT, как `sd.img` выше; монтируется сам |
| `MAXIMITE.HD1` | диск A: (внутренний флеш): [`src/mist/MAXIMITE.HD1`](src/mist/MAXIMITE.HD1) — пустой (329 секторов нулей); монтируется сам, сохранения пишутся в него |

(Прошивка MiST монтирует `MAXIMITE.HD0` / `.HD1`, только если нет `MAXIMITE.VHD`.) Без `MAXIMITE.HD1` диск A: живёт только в памяти, до следующего запуска.

OSD (F12 на MiST): **SD card B:** и **Drive A:** (другие образы, Backspace — отключить), **Serial console** (консоль Maximite на выводах UART MiST, 115200 8N1; по умолчанию выключена), **Audio L/R** (Normal / Swapped: на одном MiST левый и правый оказались переставлены, на MiSTica — нет), **Reset**. Видео: VGA 640 × 480, 60 Гц (31 кГц; 15 кГц RGB нет), YPbPr — если включён в `mist.ini`. Звук — аудиовыходы MiST (ШИМ 2.34 МГц с noise shaping, два фронта за период). Часы — от прошивки MiST, если они есть на плате, иначе 1 января 2000. Светодиод: медленно мигает — ждёт `MAXIMITE.ROM`, быстро мигает — при загрузке ROM потерялся байт (сообщите), горит — работает, мерцает — обращение к диску.

## Как устроено

- `src/rtl/mm_soc.v`: VexRiscv, SDRAM (программа, стек C, диск A:), SRAM (память MMBasic и его видеобуферы), регистры MMIO, таймер.
- `src/rtl/mm_video.v`: три цветовые плоскости Maximite (как его видео через SPI / DMA), режим 4 (240 × 216), цвета строк, аппаратная прокрутка.
- `src/rtl/mm_blk.v`: порт секторов к монтировщику файлов прошивки (образ диска B:, `drivea.sav`) и регистры часов.
- `src/rtl/mm_pwm.v`: два выхода ШИМ (таймер 2 + OC2 / OC4) и сэмплы таймера 1 — в PCM.
- `src/mx/`: PIC32 глазами MMBasic: регистры и вызовы библиотеки периферии (`kg_pic32.*`), тик 500 мкс (`kg_mx.c`: таймер 4 Timers.c, биты клавиатуры в Keyboard.c, видеорегистры), USB-консоль, файловые вызовы Files.c поверх FatFs (`kg_fsio.c`), диск A: (`kg_drivea.c`), часы (`kg_rtc.c`), звук (`kg_audio.c`).
- `docs/PLAN.md`: фазы, замеры, решения.

## Сборка

Нужны: Xilinx ISE 14.7, xPack riscv-none-elf-gcc 15.2.0-1, Python 3 и zip с исходниками MMBasic 4.5 для Maximite (`MMBasicSource.zip`).

```
cd src
make -C mx rom MMBASIC_ZIP=/путь/к/MMBasicSource.zip   # roms/mmb.bin
make go mini minig                                     # битстримы и maximite.kg
```

Исходники MMBasic распаковываются в `build/` (не в git); `src/mmb/prep.sh` вносит правки для сборки.

MiST: Quartus II 13.0 SP1 (или 13.1) с Cyclone III; `make -C src/mist` собирает `maximite.rbf`, `MAXIMITE.ROM` и `MAXIMITE.HD1` (сначала `git submodule update --init`: mist-modules); `src/mist/sim/run_mist.sh` сверяет топ в Verilator с ISS.

Симуляция (`src/sim`): `iss` (быстрый симулятор RV32IM с видео, дисками, часами и звуком: `--sd`, `--drivea`, `--wav`), `tb_rtl` (Verilator: RTL SoC на моделях памяти), `run_mx.sh`, `run_files.sh`.

## Лицензии и исходники

- MMBasic и Maximite: © Geoff Graham. MMBasic распространяется в составе `maximite.kg` с его разрешения (2026-11-28, бесплатно и без ограничений). Исходников MMBasic в этом репозитории нет: сборка берёт `MMBasicSource.zip`.
- Поддержка MMBasic и сообщество: [форум The Back Shed, раздел MMBasic](https://www.thebackshed.com/forum/ViewForum.php?FID=16).
- Наш код: GPL-3.0 (`LICENSE`).
- VexRiscv: MIT (`src/rtl/vexriscv/LICENSE`). FatFs R0.15a: © ChaN, лицензия в стиле BSD (`src/mx/fatfs/LICENSE.txt`).
- Модули платы (`modules/`): karabas-go-modules. MiST: [mist-modules](https://github.com/mist-devel/mist-modules) (GPL-3.0, `src/mist/mist-modules`); выводы — как у ядер mist-devel.
