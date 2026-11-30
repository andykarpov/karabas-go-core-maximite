# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

A Colour Maximite core for the Karabas Go, Mini and Mini G boards (Xilinx Spartan-6 XC6SLX25, ISE 14.7, XST): the real Maximite port of MMBasic 4.5 (src/mx) on a VexRiscv SoC (Ф0-Ф5 done, README.md). The plan: a soft CPU (VexRiscv, as core-doom / core-agon) running MMBasic 4.5 ported to rv32, with the 480x432 8-colour video in RTL. Docs, in Russian: `docs/PLAN.md` (survey, Ф0 measurements, decisions). Follow the phases; record a changed decision in PLAN.md.

## Licence of MMBasic (read first)

MMBasic 4.5 (Geoff Graham): 2026-11-28 he gave the user written permission (e-mail) to use and redistribute MMBasic, free of charge and without restrictions. The user's decision after it: the `.kg` goes into git, the MMBasic source stays out (unchanged rules below). So:

- **No MMBasic text in git**: no copies, no patched files, no diffs. `src/mmb/prep.sh` unpacks the user's local `MMBasicSource.zip` (default `~/Documents/Projects/Retrocomp/Maximite/source/MMBasicSource.zip`, `MMBASIC_ZIP=`) into `build/mmsrc` (gitignored) and applies the build fixes as scripted edits; `src/mmb/fast.py` inserts the optional speed-ups as `#ifdef KG_FAST` blocks, located by function name and structure (no MMBasic statements in it).
- **The only binaries with MMBasic inside in git are `src/maximite.kg` and `src/mist/MAXIMITE.ROM`** (the same ROM for the MiST; user's decision 2026-11-30; the other builds stay in `build/` / gitignored); they are also attached to each GitHub release. karabas-go takes the .kg from master (cores.json `branch` + `path`).
- The repo is public since the release (our sources and `src/maximite.kg`).

## Layout

- `src/mmb/`: `prep.sh` (unpack + fixes), `fast.py` (KG_FAST: findline cache, temp-string high-water mark).
- `src/fw/`: the DOS port of MMBasic (console only) for the host (`build/host*/mmb prog.bas < /dev/null`) and for rv32im (`build/rv32*/mmb.bin`, xPack riscv-none-elf-gcc 15.2.0-1 in `~/opt`). `kg_port.c` = console / timer / single-precision number parsing and sin / cos (FLOAT=1: as a 32-bit double C library), `syscalls.c` = newlib (one read-only .bas file at FILE_BASE). `make`, `make FAST=1`, `make FLOAT=0` (64-bit double), `make NANO=0` (full newlib) -> build/{host,rv32}[-fast][-dbl][-full].
- `src/sim/`: `iss` (RV32IM ISS: cache model 1..N ways, time model `cycles = 1.9 instr + 28 per line fill`, TIMER reads the modelled time), `obj_<CPU>/tb_soc` (Verilator VexRiscv on memory models, `make obj_VexRiscv_16k/tb_soc CPU=VexRiscv_16k`), `run_f0.sh` (host = rv32 check + the BM table).
- `src/rtl/vexriscv/`: pre-generated VexRiscv (MIT): 4K / 4K (core-doom), 16K / 16K (core-agon), and Ф0.3 2-way variants 16k2w / 32k2w / 16k2wd (dynamic branch prediction); candidates 16k2wd / 32k2w, the first Ф1 PAR decides from a locally edited generator (README.md); `xst_alone.sh` = XST of one variant.
- `src/gfx/`: Ф0.3 graphics bench (own primitives on the 480x432 x 3-plane frame in SRAM), `src/sim/run_gfx.sh`.
- `src/mist/` (Ф6): the MiST port (Cyclone III EP3C25, Quartus 13.0 SP1 in /opt/altera): `maximite_mist.v` (mm_soc `SRAM_SD=1`: the SRAM range in the SDRAM, user_io / data_io / mist_video of the `mist-modules` submodule), `rtl/` (adapters: SD images, RTC, keys, UART, sigma-delta, PLL, `kg_tdpram_alt.v` = altsyncram), `make` -> `maximite.rbf`, `MAXIMITE.ROM`, `MAXIMITE.HD1` (in git); `sim/run_mist.sh` (Verilator top with an SPI model of the MiST firmware vs the ISS). No MiST board here: hardware checks by a tester of the user.
- `src/bench/`: BASIC benchmarks (Rugg / Feldman BM1-BM8, own text: `bm_cg.bas` = layout of the 2012 Maximite run, `bm_ln.bas` = classic numbered, `bm_cal.bas` = short for Verilator; `mixed.bas` / `edit.txt` = FAST checks).

## Rules of the core

The rules of the other karabas-go cores apply: standard video timing with syncs always present, `FT_CLK_OUT` about 8 MHz on Mini / Mini G, Go `FDC_*` outputs 0 when unused, Mini / Mini G drive T3 (`FLASH_CS_N`) = 0, OSD switch index = item position unless `"index"`, an OSD value shows 10 characters at most, FL slots 0..7 only, Verilog-2001 for XST, imported code marked `karabas:`.

- **Ask the user before every check on the board** (and the HDMI capture). Ask before a firmware flash.
- One branch per phase of `docs/PLAN.md`, one PR at its end.
- Heavy builds: Mini G only while working on one feature, all boards for a release; map with cost table 2 first.
- Tests and sims run in seconds; longer runs only after asking (Verilator ~1.3 MHz: `bm_cal.bas` only).

## Memory

The Claude Code memory of this repo is shared with all karabas-go repos: `~/.claude/projects/<this project>/memory` is a symlink to `../karabas-go-notes` (private repo `andykarpov/karabas-go-notes`). Its `MEMORY.md` is split by repo; commit and push it after every memory change.
