# Colour Maximite core for Karabas Go / Mini / Mini G

[Русская версия](README.ru.md)

The Colour Maximite (Geoff Graham, 2012: PIC32MX795 at 80 MHz, MMBasic 4.5, 480 × 432 in 8 colours, SD card, sound) for the Karabas Go board family (Xilinx Spartan-6 XC6SLX25). The PIC32 is replaced by a VexRiscv soft CPU (RV32IM, 75 MHz, 32 KB 2-way caches) running the original MMBasic 4.5 of the Maximite, built from its source for RISC-V on a layer that plays the parts of the PIC32 it uses; the video, the storage and the sound are in RTL.

| Board | Video | Sound |
|---|---|---|
| Karabas Go | VGA | I2S DAC (PCM5102) |
| Karabas Mini | HDMI | HDMI, analog output (sigma-delta) |
| Karabas Mini G | HDMI | HDMI, I2S DAC |

The core file [`src/maximite.kg`](src/maximite.kg) is one file for all three boards (also attached to the GitHub releases). It has MMBasic inside: it is distributed with the permission of Geoff Graham.

Status: checked on Mini G (the screen, the keyboard, the full-screen editor, the graphics and mode 4, drive A: and the SD card, the clock, the sound). The Go and Mini builds have not been run on a board yet.

Speed: BASIC runs at about 0.84 of the original Maximite (the Rugg / Feldman benchmarks BM1–BM8, against the published 2012 timings).

There is also a port to the **MiST** board (see [MiST](#mist)).

Contents: [Getting started](#getting-started) · [Drives](#drives) · [Keys](#keys) · [The clock](#the-clock) · [Sound](#sound) · [The console on USB](#the-console-on-usb) · [What is not there](#what-is-not-there) · [MiST](#mist) · [How the core works](#how-the-core-works) · [Building](#building) · [Licence and sources](#licence-and-sources)

## Getting started

1. Copy `maximite.kg` to the root of the SD card.
2. For drive B: (the SD card of the Maximite) put an image of a FAT volume at `/maximite/sd.img` (see [Drives](#drives)).
3. Choose Colour Maximite in the core menu: the Maximite logo, `Colour Maximite MMBasic V4.5`, the date and time, and the prompt `>`.

The user manual of the Colour Maximite (MMBasic 4.5) applies: commands, graphics, files, sound.

## Drives

- **A:** — the internal flash drive of the Maximite (about 160 KB). It is kept in `/maximite/saves/drivea.sav`, which the firmware makes by itself on the first start. The core saves a change 0.3 s after the last write and before another core is loaded; the flash options (`CONFIG ...`) are kept in the same file. Delete the file for an empty drive A:. PLAYMOD plays from A: only, as on the Maximite: `COPY "B:SONG.MOD" TO "A:SONG.MOD"`.
- **B:** — the SD card of the Maximite: an image file of a FAT12 / FAT16 / FAT32 volume (with or without a partition table), chosen in the OSD item **SD card** (`/maximite/*.img`, default `/maximite/sd.img`). Names are 8.3, as on the Maximite. A new image on Linux: `mkfs.fat -C -F 16 -n MAXIMITE sd.img 65536` (64 MB); files into it: `mcopy -i sd.img FILE.BAS ::`. A read-only image file is a write-protected card; choosing another image in the OSD is a card change.

## Keys

The keyboard of the board is the PS/2 keyboard of the Maximite (its Keyboard.c runs as it is): the function keys, the keys of the full-screen editor (`EDIT`), Ctrl+C to stop a program.

| Key | Action |
|---|---|
| F12 | Reset (the OSD item Reset) |

## The clock

The clock of the Maximite (a DS1307 on its I2C bus) is the clock of the board: the date and time are right at the start, and `TIME$ = ...` / `DATE$ = ...` set the clock of the board.

## Sound

SOUND, PWM, TONE and PLAYMOD (MOD files from A:) as on the Maximite: its right output (mono on the Maximite) and its left one go to HDMI and the DAC of the board (Mini: the analog output). The line in of the board is mixed in.

## The console on USB

The USB serial console of the Maximite is the USB serial port of the board (on Linux the `-if02` port of the board). What MMBasic prints goes to the screen and the port, what comes in is typed: a program can be pasted line by line.

## What is not there

- The I/O pins of the Maximite (`SETPIN`, `PIN()`), its serial ports COM1 / COM2, I2C, 1-Wire and CAN: the commands are accepted, nothing is connected.
- The composite video output: VGA timing only, 640 × 480 with the 480 × 432 picture in the middle.

## MiST

The same machine and the same MMBasic ROM on the MiST (Cyclone III EP3C25, SDRAM 32 MB): `src/mist`. Checked on a MiST by a tester (firmware ATH250908): the screen, the keyboard with autorepeat, drives A: and B: (`CONFIG KEYBOARD` kept after a restart). Not checked yet: the sound, the UART console on the pins, YPbPr. There is no SRAM on the MiST: the frame and the RAM of MMBasic are in the SDRAM; the CPU caches are 16 KB (the block RAM of the EP3C25), so BASIC is about 12 % slower than on the Karabas (`BENCH` on B: 2.84 s on the MiST, 2.49 s on the Karabas in the ISS; the 2012 Maximite in the same layout: 2.46 s).

Any released MiST firmware will do (checked against the sources of 250908 and 260409; the core does not use the multi-sector SD requests of later, unreleased firmware).

Files in the root of the MiST SD card:

| File | What |
|---|---|
| `maximite.rbf` | the core ([`src/mist/maximite.rbf`](src/mist/maximite.rbf)) |
| `MAXIMITE.ROM` | MMBasic ([`src/mist/MAXIMITE.ROM`](src/mist/MAXIMITE.ROM), the ROM of `maximite.kg`); the MiST firmware loads it when the core starts |
| `MAXIMITE.HD0` | drive B: (the SD card of the Maximite): an image of a FAT volume, as `sd.img` above; mounted by itself. [`src/mist/MAXIMITE.HD0`](src/mist/MAXIMITE.HD0) is a 16 MB one with a few checks (`src/mist/sd`, made by `src/mist/mksd.sh`): `HELLO`, `BENCH` (BM1-BM8), `COLOURS`, `KEYS`, `README.TXT` |
| `MAXIMITE.HD1` | drive A: (the internal flash): [`src/mist/MAXIMITE.HD1`](src/mist/MAXIMITE.HD1) is an erased one (329 sectors of zeros); mounted by itself, written back as you save |

(The MiST firmware looks for `MAXIMITE.HD0` / `.HD1` **in the root only**, even when the core is started from a folder (it finds `MAXIMITE.ROM` there too, the images not), and only when there is no `MAXIMITE.VHD`. Images elsewhere: choose them in the OSD.) Without `MAXIMITE.HD1` drive A: lives in memory only, until the next start. Without `MAXIMITE.HD0` (or `.VHD`) every file command on B: (the default drive) says "SD card not found". MMBasic 4.5 changes the drive by `DRIVE "A:"` / `DRIVE "B:"` (not `A:`), and its keyboard layout is `CONFIG KEYBOARD GR` (US / FR / GR / IT / BE / UK / ES; `CONFIG`, not `OPTION`: kept on drive A:).

OSD (F12 on the MiST): **SD card B:** (`.IMG` / `.VHD` / `.HD0`) and **Drive A:** (`.IMG` / `.HD1`) (other images, Backspace unmounts), **Serial console** (the console of the Maximite on the UART pins of the MiST, 115200 8N1; off by default), **Audio L/R** (Normal / Swapped: left and right came out swapped on one MiST, not on a MiSTica), **Reset**. Video: VGA 640 × 480 at 60 Hz (31 kHz; no 15 kHz RGB), YPbPr if set in `mist.ini`. Sound: the audio outputs of the MiST (a PWM of 2.34 MHz with noise shaping, two edges per period). The clock: from the MiST firmware when the board has one, otherwise 1 January 2000. The LED: blinking slowly = waiting for `MAXIMITE.ROM`, blinking fast = the ROM load lost a byte (please report), on = running, flickering = drive access.

## How the core works

- `src/rtl/mm_soc.v`: VexRiscv, the SDRAM (the program, the C stack, drive A:), the SRAM (the RAM of MMBasic and its video buffers), the MMIO registers, the timer.
- `src/rtl/mm_video.v`: the three colour planes of the Maximite (as its SPI / DMA video), mode 4 (240 × 216), the scan line colours, the hardware scroll.
- `src/rtl/mm_blk.v`: the sector port to the file mounter of the firmware (the drive B: image, `drivea.sav`) and the clock registers.
- `src/rtl/mm_pwm.v`: the two PWM outputs (timer 2 + OC2 / OC4) and the samples of timer 1 as PCM.
- `src/mx/`: the PIC32 as MMBasic sees it: its registers and peripheral library calls (`kg_pic32.*`), the 500 µs tick (`kg_mx.c`: timer 4 of Timers.c, the keyboard bits into Keyboard.c, the video registers), the USB console, the file system calls of Files.c on FatFs (`kg_fsio.c`), drive A: (`kg_drivea.c`), the clock (`kg_rtc.c`), the sound (`kg_audio.c`).
- `docs/PLAN.md` (Russian): the phases, the measurements, the decisions.

## Building

Needed: Xilinx ISE 14.7, the xPack riscv-none-elf-gcc 15.2.0-1, Python 3, and the MMBasic 4.5 source zip of the Maximite (`MMBasicSource.zip`).

```
cd src
make -C mx rom MMBASIC_ZIP=/path/to/MMBasicSource.zip   # roms/mmb.bin
make go mini minig                                     # the bitstreams and maximite.kg
```

The source of MMBasic is unpacked into `build/` (not in git); `src/mmb/prep.sh` applies its build fixes.

MiST: Quartus II 13.0 SP1 (or 13.1) with Cyclone III; `make -C src/mist` makes `maximite.rbf`, `MAXIMITE.ROM` and `MAXIMITE.HD1` (`git submodule update --init` first: mist-modules); `src/mist/sim/run_mist.sh` checks the top in Verilator against the ISS.

Simulation (`src/sim`): `iss` (a fast RV32IM simulator with the video, the drives, the clock and the sound: `--sd`, `--drivea`, `--wav`), `tb_rtl` (Verilator: the SoC RTL on the memory models), `run_mx.sh`, `run_files.sh`.

## Licence and sources

- MMBasic and the Maximite: © Geoff Graham. MMBasic is redistributed in `maximite.kg` with his permission (2026-11-28, free of charge and without restrictions). The source of MMBasic is not in this repository: the build takes `MMBasicSource.zip`.
- MMBasic support and its community: [The Back Shed forum, MMBasic section](https://www.thebackshed.com/forum/ViewForum.php?FID=16).
- Our code: GPL-3.0 (`LICENSE`).
- VexRiscv: MIT (`src/rtl/vexriscv/LICENSE`). FatFs R0.15a: © ChaN, BSD-style (`src/mx/fatfs/LICENSE.txt`).
- The board modules (`modules/`): karabas-go-modules. MiST: [mist-modules](https://github.com/mist-devel/mist-modules) (GPL-3.0, `src/mist/mist-modules`); the pin list as the mist-devel cores.
