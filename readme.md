# Silicon Labs Arduino Core — XIAO MG24 FTD / SIT / LIT Matter Fork

A personal fork of [SiliconLabsSoftware/arduino](https://github.com/SiliconLabsSoftware/arduino) (base `5.0.0`, Simplicity SDK `2024.12.1`, Matter `2.5.1`) tailored for **Seeed Studio XIAO MG24 / MG24 Sense** Matter-over-Thread devices across all three power profiles — **Always-On (FTD)**, **Short Idle Time ICD (SIT)**, and **Long Idle Time ICD (LIT)** — all with Matter OTA support and a proven **~5 µA EM2 sleep floor**.

> Upstream documentation and licensing remain intact in the repository; this fork only modifies the XIAO MG24 Matter/NoRadio core builds and a small set of low-power & Matter patches listed below.

---

## What Changed vs. Upstream

### 1. Three Dedicated XIAO MG24 Matter Stacks (+ NoRadio)
Prebuilt stack configurations under `package/slcp/xiao_mg24/` and `package/slcp/common/`, output to `variants/xiao_mg24/<stack>/`:

| Stack (`variants/xiao_mg24/...`) | Thread Role | Matter ICD Mode | ZAP `FeatureMap` | Default Poll / Idle | Use Case |
|---|---|---|---|---|---|
| **`matter_ftd`** | Full Thread Device (Router) | Disabled | *(no ICD cluster)* | Always-on | Mains / CN105 heat-pump controllers, mesh routers |
| **`matter_sit`** | MTD Sleepy End Device | **SIT** (`LIT=0`, `CIP=0`, `UAT=0`) | `0x0000` | `5 s` poll / `300 s` idle | Battery devices needing fast HA → device response (≤15 s spec cap) |
| **`matter_lit`** | MTD Sleepy End Device | **LIT** (`LIT=1`, `CIP=1`, `UAT=1`) | `0x0007` (`CIP\|UAT\|LITS`) | `60 s` poll / `600 s` idle / `5 s` active threshold | Ultra-low-power sensors & 60 s-cycle thermostats (~5 µA EM2 floor) |
| **`noradio`** | None | Disabled | — | — | TFLite-free bare EM2 hardware & power bring-up baseline |

- **No `matter_uart` / UARTDRV:** Avoids competing with Arduino `Serial` (`USART0` on `PA8`/`PA9`) and prevents back-powering the unpowered `SAMD11` USB bridge on battery.
- **No AI/ML / TFLite bloat:** Removed `aiml` / `tensorflow_lite_micro` from the XIAO MG24 Matter & NoRadio stacks to shrink archives and avoid missing LFS AI libraries.
- **Matter OTA enabled in all 3 Matter stacks:** Works alongside EM2 deep sleep when the application wraps `OTAImageProcessorInterface` to hold `SL_POWER_MANAGER_EM1` only during active downloads.
- **Runtime-configurable ICD timings:** `SL_TRANSPORT_IDLE_INTERVAL`, `SL_IDLE_MODE_DURATION_S`, and `SL_ACTIVE_MODE_DURATION_MS` are mutable RAM fields on `chip::ICDConfigurationData::GetInstance()`. Applications can override them per-app inside the core's `escape_hatch()` hook (which runs right before `SilabsMatterConfig::AppInit()`) **without rebuilding `gsdk.a`**.

### 2. Core & Matter Library Patches
- **64× Hardware IADC Oversampling** (`cores/gecko/adc.h`, `cores/gecko/adc.cpp`): Adds `ADC.set_oversampling(...)` (retained across single-shot reinitializations for clean battery divider sampling; default stays `2x`).
- **Nullable Matter Attributes** (`libraries/Matter/src/`): Marks `TemperatureMeasurement` (`INT16_MIN`), `RelativeHumidityMeasurement` (`UINT16_MAX`), and `PowerSource` (`UINT32_MAX` / `UINT8_MAX`) nullable and initializes them to Matter `null` so startup or sensor I²C/CRC failures report proper `null` instead of `0`.
- **SDK 2024.12.1 Serial Init Fix** (`variants/xiao_mg24/arduino_serial_config.cpp`): Declares `sl_iostream_usart_init_xiao_mg24()` and `sl_iostream_eusart_init_xiao_mg24_1()` omitted from generated headers.
- **PlatformIO Manifest & Clean `.gitignore`:** Adds `package.json` for `symlink://` PlatformIO consumption and ignores generated `variants/xiao_mg24/matter_{ftd,sit,lit}/` and `variants/xiao_mg24/*/prebuilt/` binaries so the fork stays tiny (~30 KB delta) with zero Git LFS quota burn.

### 3. Streamlined One-Command Core Rebuilder
- `scripts/rebuild_xiao_mg24.sh` — Single command to generate, compile, and resolve Git LFS radio libraries for any or all stacks (`ftd`, `sit`, `lit`, `noradio`, `all`), supporting both **Docker (`--docker`)** and **native Linux ARM64/x86_64**.
- `package/generate_gsdk.py` — Supports `GSDK_DIR`, `SILABS_TOOLS_DIR`, and `MAKE_JOBS` env vars, automatic low-RAM chunked `zap-cli` generation on <6 GB RAM hosts (e.g. Home Assistant Green), and automatic cleanup of temporary `gen_gsdk_*` folders.
- `package/restore_radio_libraries.py` — Resolves generated `lib*.a` Git LFS pointers against `.deps/simplicity_sdk` automatically.

---

## How to Use

### Normal App Development (No Core Rebuild Needed)
Pair this checkout as a sibling directory next to your application repository (e.g. `MitsubinoRepo/mg24`):

```text
Arduino/
├── arduino-silabs-icd/   # this repo (with built variants/xiao_mg24/{matter_ftd,matter_sit,matter_lit,noradio})
└── MitsubinoRepo/
    └── mg24/             # PlatformIO platform, xiao_mg24_base library, and apps
```

Once the stacks in `variants/xiao_mg24/` are built (and optionally pre-archived with `MitsubinoRepo/mg24/tools/prebuild_libs.py all` for fast ~1.5 min ARM64 / ~15 s desktop app builds), you should rarely need to touch this repo again.

---

### Rebuilding the Precompiled `gsdk.a` Stacks from Scratch

#### Prerequisites (One-Time on a Fresh Clone)
1. Initialize the `extra/core-api` submodule and check out Silicon Labs Simplicity SDK `2024.12.1` (with Matter `2.5.1` extension and `git-lfs`) under `.deps/simplicity_sdk`:
   ```bash
   git submodule update --init --recursive
   ```
2. Install either:
   - **Docker** (recommended on desktop/WSL — uses `ghcr.io/nabucasa/silabs-firmware-builder:latest`), **or**
   - Native `slc-cli`, `zap-cli` (`2025.10.21` / featureLevel 107), `java21`, `python 3.10`, `make`, and `arm-none-eabi-gcc 12.3.1` (default native paths: `SILABS_TOOLS_DIR=/data/.local/silabs`, `ARM_GCC_DIR=/data/.platformio/packages/toolchain-gccarmnoneeabi`).

#### Build Commands
From the root of this repository:

```bash
# On a desktop/WSL machine with Docker:
./scripts/rebuild_xiao_mg24.sh all --docker

# Or build individual stacks:
./scripts/rebuild_xiao_mg24.sh ftd --docker
./scripts/rebuild_xiao_mg24.sh sit --docker
./scripts/rebuild_xiao_mg24.sh lit --docker
./scripts/rebuild_xiao_mg24.sh noradio --docker

# Natively on Linux (e.g. ARM64 Home Assistant Green):
./scripts/rebuild_xiao_mg24.sh all
```

Each run populates `variants/xiao_mg24/<stack>/` with `gsdk.a`, headers, `linkerfile.ld`, and resolved radio archives (`librail_*`, `libble_*`, `libsl_openthread_*`, etc.). Afterward, refresh the pre-archived Arduino/Matter libraries from your app workspace:

```bash
python3 ../MitsubinoRepo/mg24/tools/prebuild_libs.py all
```

---

## License
Inherits the MIT license from [SiliconLabsSoftware/arduino](https://github.com/SiliconLabsSoftware/arduino) (see [license.md](license.md)).
