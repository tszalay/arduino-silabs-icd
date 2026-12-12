#!/usr/bin/env bash
# Streamlined one-command rebuilder for XIAO MG24 precompiled GSDK stacks.
# Usage:
#   ./scripts/rebuild_xiao_mg24.sh [ftd|sit|lit|noradio|all] [--docker]
#
# Runs natively if `slc` and `arm-none-eabi-gcc` are available (e.g. on this
# HA Green with /data/.local/silabs), or inside Docker with `--docker`.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
USE_DOCKER=0
TARGETS=()

for arg in "$@"; do
  case "$arg" in
    --docker) USE_DOCKER=1 ;;
    ftd|sit|lit|noradio|all) TARGETS+=("$arg") ;;
    -h|--help)
      echo "Usage: $0 [ftd|sit|lit|noradio|all] [--docker]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

if [ "${#TARGETS[@]}" -eq 0 ]; then
  TARGETS=(all)
fi

EXPANDED=()
for t in "${TARGETS[@]}"; do
  if [ "$t" = "all" ]; then
    EXPANDED+=(ftd sit lit noradio)
  else
    EXPANDED+=("$t")
  fi
done

run_native() {
  local target="$1"
  local cfg=""
  local subdir=""
  case "$target" in
    ftd)     cfg="xiao_mg24_matter_ftd_precomp"; subdir="matter_ftd" ;;
    sit)     cfg="xiao_mg24_matter_sit_precomp"; subdir="matter_sit" ;;
    lit)     cfg="xiao_mg24_matter_lit_precomp"; subdir="matter_lit" ;;
    noradio) cfg="xiao_mg24_noradio_precomp";    subdir="noradio" ;;
  esac

  export SILABS_TOOLS_DIR="${SILABS_TOOLS_DIR:-/data/.local/silabs}"
  export ARM_GCC_DIR="${ARM_GCC_DIR:-/data/.platformio/packages/toolchain-gccarmnoneeabi}"
  export GSDK_DIR="${GSDK_DIR:-$REPO_ROOT/.deps/simplicity_sdk/}"
  export PATH="$SILABS_TOOLS_DIR/bin:$SILABS_TOOLS_DIR/java21/jre/bin:$SILABS_TOOLS_DIR/python/bin:$SILABS_TOOLS_DIR/zap:$ARM_GCC_DIR/bin:$PATH"

  echo "=== Building $cfg -> variants/xiao_mg24/$subdir ==="
  slc signature trust --sdk "$GSDK_DIR"
  if [ "$target" != "noradio" ]; then
    slc signature trust --sdk "$GSDK_DIR" -extpath "${GSDK_DIR}extension/matter_extension"
  fi
  (cd "$REPO_ROOT/package" && python3 generate_gsdk.py "$cfg")
  if [ "$target" != "noradio" ]; then
    python3 "$REPO_ROOT/package/restore_radio_libraries.py" "$subdir"
  fi
  echo "=== Completed $subdir ==="
}

run_docker() {
  local target="$1"
  local cfg=""
  local subdir=""
  case "$target" in
    ftd)     cfg="xiao_mg24_matter_ftd_precomp"; subdir="matter_ftd" ;;
    sit)     cfg="xiao_mg24_matter_sit_precomp"; subdir="matter_sit" ;;
    lit)     cfg="xiao_mg24_matter_lit_precomp"; subdir="matter_lit" ;;
    noradio) cfg="xiao_mg24_noradio_precomp";    subdir="noradio" ;;
  esac

  echo "=== Building $cfg via Docker -> variants/xiao_mg24/$subdir ==="
  docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v /usr/bin/make:/usr/local/bin/make:ro \
    -v "$REPO_ROOT":/repo -w /repo/package \
    --entrypoint /bin/bash ghcr.io/nabucasa/silabs-firmware-builder:latest \
    -c "export PATH=/opt/silabs/java21/bin:/opt/silabs/bin:/opt/silabs/python/bin:/opt/toolchains/gcc-arm-none-eabi/bin:\$PATH; \
        export ARM_GCC_DIR=/opt/toolchains/gcc-arm-none-eabi; \
        export SILABS_TOOLS_DIR=/opt/silabs; \
        export GSDK_DIR=/repo/.deps/simplicity_sdk/; \
        slc signature trust --sdk /repo/.deps/simplicity_sdk/; \
        slc signature trust --sdk /repo/.deps/simplicity_sdk/ -extpath /repo/.deps/simplicity_sdk/extension/matter_extension; \
        /opt/venv/bin/python generate_gsdk.py $cfg"
  if [ "$target" != "noradio" ]; then
    python3 "$REPO_ROOT/package/restore_radio_libraries.py" "$subdir"
  fi
}

for target in "${EXPANDED[@]}"; do
  if [ "$USE_DOCKER" -eq 1 ]; then
    run_docker "$target"
  else
    run_native "$target"
  fi
done
