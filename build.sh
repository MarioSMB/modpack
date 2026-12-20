#!/usr/bin/env bash

TARGET_ALL=0
CLEAN_BUILD=0
MAKE_TARGETS=("qc")
FILTER_FLAGS="--filter=blob:none"

if [[ "$CI" == "true" ]]; then
  INIT_SUBMODULES=0
else
  INIT_SUBMODULES=1
fi

set -eu

usage() {
  echo "build.sh [-c|--clean] [-a|-all] [-nf|--no-filter] [-ni|--no-init] [-h|--help]"
  echo
  echo " -c  | --clean          Remove compiled .dat and .pk3 file before rebuilding."
  echo " -a  | --all            Build both qc and pk3 targets."
  echo " -h  | --help           Show this message."
  echo " -nf | --no-filter      Don't use --filter flag when initializing submodules."
  echo " -ni | --no-init        Skip initializing submodules, manual initialization."
  echo
  echo "NOTE: Default target is 'qc' only."
}

# Filter repeating arguments.
# Who would pass same arguments multiple times tho?!
if [[ $# -gt 0 ]]; then
  readarray -t arguments < <(printf '%s\n' "$@" | sort -u)
else
  # No arguments were provided
  arguments=()
fi

# Parse CLI arguments
for i in "${arguments[@]}"; do
  case $i in
  -a | --all)
    TARGET_ALL=1
    MAKE_TARGETS+=("pk3")
    ;;
  -c | --clean)
    CLEAN_BUILD=1
    ;;
  -h | --help)
    usage
    exit 0
    ;;
  -ni | --no-init)
    INIT_SUBMODULES=0
    ;;
  -nf | --no-filter)
    FILTER_FLAGS=""
    ;;
  *)
    echo "Unknown flag: '$i' ... aborting"
    exit 1
    ;;
  esac
done

cd "${0%/*}"

if ! CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"; then
  echo "=> Failed to parse git branch name... aborting"
  exit 1
else
  echo "=> Current Branch is ${CURRENT_BRANCH}"
fi

submodule_gmqcc_status=$(git submodule status gmqcc | awk '{ print $1 }')
if ((INIT_SUBMODULES == 1)); then
  if [[ "${submodule_gmqcc_status:0:1}" == "+" || "${submodule_gmqcc_status:0:1}" == "-" ]]; then
    echo "=> Submodule gmqcc not initialized... (commit: ${submodule_gmqcc_status})"
    if ! git submodule update --init $FILTER_FLAGS gmqcc; then
      echo " -> Failed to initialize gmqcc submodule... aborting"
      exit 1
    fi
  else
    echo "=> Submodule gmqcc already initialized. (commit: ${submodule_gmqcc_status})"
  fi
else
  echo "=> Skipping gmqcc initialization... (commit: ${submodule_gmqcc_status})"
fi

if [[ ! -f "gmqcc/gmqcc" ]]; then
  echo "=> Building gmqcc..."
  if ! make -C gmqcc -j"$(nproc)"; then
    echo " -> Failed to build gmqcc... aborting"
    exit 1
  fi
else
  echo "=> Using existing gmqcc binary (VERSION: $(gmqcc/gmqcc --version))"
fi

if [[ ! -d "build/${CURRENT_BRANCH}" ]]; then
  echo "=> Creating build directory... (build/${CURRENT_BRANCH})"
  if ! mkdir -p "build/${CURRENT_BRANCH}"; then
    echo " -> Could not create build directory... aborting"
    exit 1
  fi
fi

submodule_xonotic_status=$(git submodule status xonotic | awk '{ print $1 }')
if ((INIT_SUBMODULES == 1)); then
  if [[ "${submodule_xonotic_status:0:1}" == "+" || "${submodule_xonotic_status:0:1}" == "-" ]]; then
    echo "=> Submodule xonotic not initialized... (commit: ${submodule_xonotic_status})"
    if ! git submodule update --init $FILTER_FLAGS xonotic; then
      echo " -> Failed to initialize xonotic submodule... aborting"
      exit 1
    fi
  else
    echo "=> Submodule xonotic already initialized. (commit: ${submodule_xonotic_status})"
  fi
else
  echo "=> Skipping xonotic submodule initialization... (commit: ${submodule_xonotic_status})"
fi

export XONOTIC=0
export QCC=${QCC:-"$(pwd)/gmqcc/gmqcc"}

if ! WATERMARK="$(git describe --tags --dirty='~' --always)"; then
  echo "-> Error: Failed to generate QCCFLAGS_WATERMARK... aborting"
  exit 1
else
  echo "=> Version tag is: ${WATERMARK}"
fi
export QCCFLAGS_WATERMARK="${WATERMARK}"
BUILD_OUT="$(pwd)/build/${CURRENT_BRANCH}"
if [[ -z "${PROGS_OUT:-}" ]]; then
  PROGS_OUT="$(realpath --relative-to=xonotic/qcsrc "${BUILD_OUT}")"
fi
export PROGS_OUT

if ! TMP_MOD="$(realpath --relative-to=xonotic/qcsrc "$(pwd)")"; then
  echo "-> Error: could not calculate BUILD_MOD... aborting"
  exit 1
fi

if [[ -z "$TMP_MOD" ]]; then
  echo "TMP_MOD is empty! ... aborting"
  exit 1
fi

export BUILD_MOD="${TMP_MOD}"

MAKE_ARGS=()
# Avoid xonotic/qcsrc/Makefile:21 (tab-indented $(warning) when zip/7z/7za are absent from PATH).
# Never export ZIP (or pass ZIP="zip ..." to make, which GNU Make exports to recipes):
# Info-ZIP `zip` (including MSYS2) reads the ZIP env var as extra CLI arguments, causing it
# to treat the first token ("zip") as the output archive ("zip.zip") and the real .pk3 path
# as a missing input file ("zip warning: name not matched: ...pk3").
if [[ -z "${ZIP:-}" ]]; then
  if command -v zip >/dev/null 2>&1; then
    # Let xonotic/qcsrc/Makefile set an unexported ZIP := zip -9mD when `which zip` works.
    if ! command -v which >/dev/null 2>&1 || ! which zip >/dev/null 2>&1; then
      MAKE_ARGS+=("ZIP=env -u ZIP -u ZIPOPT zip -9mD")
    fi
  else
    if ! command -v 7z >/dev/null 2>&1 && [[ -x "/c/Program Files/7-Zip/7z.exe" ]]; then
      export PATH="/c/Program Files/7-Zip:${PATH}"
    fi
    if command -v 7z >/dev/null 2>&1; then
      MAKE_ARGS+=("ZIP=7z a -tzip -mx=9 -sdel")
    elif command -v 7za >/dev/null 2>&1; then
      MAKE_ARGS+=("ZIP=7za a -tzip -mx=9 -sdel")
    elif command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
      PY_ZIP="$(command -v python3 || command -v python)"
      MAKE_ARGS+=("ZIP=${PY_ZIP} -c \"import os,sys,zipfile; z=zipfile.ZipFile(sys.argv[1],'w',zipfile.ZIP_DEFLATED,compresslevel=9); [z.write(f) for f in sys.argv[2:]]; z.close(); [os.remove(f) for f in sys.argv[2:]]\"")
    fi
  fi
else
  case "${ZIP}" in
  zip | zip\ * | */zip | */zip\ *)
    MAKE_ARGS+=("ZIP=env -u ZIP -u ZIPOPT ${ZIP}")
    ;;
  *)
    MAKE_ARGS+=("ZIP=${ZIP}")
    ;;
  esac
fi

# On Windows Git Bash without cc on PATH, fall back to LLVM clang (or gcc) for QC preprocessing.
if [[ -z "${CPP:-}" ]] && ! command -v cc >/dev/null 2>&1; then
  if ! command -v clang >/dev/null 2>&1 && [[ -x "/c/Program Files/LLVM/bin/clang.exe" ]]; then
    export PATH="/c/Program Files/LLVM/bin:${PATH}"
  fi
  if command -v clang >/dev/null 2>&1; then
    MAKE_ARGS+=("CPP=clang --target=x86_64-linux-gnu -std=c23 -xc -E")
  elif command -v gcc >/dev/null 2>&1; then
    MAKE_ARGS+=("CPP=gcc -xc -E")
  fi
fi

if ((CLEAN_BUILD == 1)); then
  echo "=> Cleaning old build artifacts in build/${CURRENT_BRANCH}"
  make -C xonotic "${MAKE_ARGS[@]}" clean
  rm -f "${BUILD_OUT}/"csprogs-*.pk3
fi

echo "=> Starting Compilation..."
if ! make -C xonotic "${MAKE_ARGS[@]}" "${MAKE_TARGETS[@]}"; then
  echo " -> Modpack compilation failed... aborting"
  exit 1
else
  if ((TARGET_ALL == 1)); then
    CSPROGS_PK3="xonotic/qcsrc/csprogs-${WATERMARK}.pk3"
    if [[ ! -s "${CSPROGS_PK3}" ]]; then
      echo " -> Error: expected ${CSPROGS_PK3} was not created by 'make pk3'... aborting"
      exit 1
    fi
    cp -f "${CSPROGS_PK3}" "${BUILD_OUT}/"
    if [[ ! -s "${BUILD_OUT}/csprogs-${WATERMARK}.pk3" ]]; then
      echo " -> Error: failed to copy csprogs-${WATERMARK}.pk3 into ${BUILD_OUT}... aborting"
      exit 1
    fi
    if [[ -d "assets/gameboy" ]]; then
      echo "=> Packaging companion Gameboy PICO-8 pk3..."
      GAMEBOY_PK3="${BUILD_OUT}/zzz-gameboy-pico8.pk3"
      GAMEBOY_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/gameboy-pk3.XXXXXX")"
      cleanup_gameboy_stage() { rm -rf "${GAMEBOY_STAGE}"; }
      trap cleanup_gameboy_stage EXIT
      cp -R assets/gameboy/. "${GAMEBOY_STAGE}/"
      # Auto-extract any .p8.png cartridges dropped into assets/gameboy/data/p8/
      # (including category subfolders) into text .p8 files inside the packaged PK3
      # (stock DarkPlaces CSQC cannot read binary PNG bytes). Leave explicit sibling
      # .p8 files untouched and omit raw .p8.png copies from the final PK3.
      p8_pngs=()
      if [[ -d "${GAMEBOY_STAGE}/data/p8" ]]; then
        while IFS= read -r -d '' png_cart; do
          p8_pngs+=("${png_cart}")
        done < <(find "${GAMEBOY_STAGE}/data/p8" -type f -name '*.p8.png' -print0 | sort -z)
      fi
      if (( ${#p8_pngs[@]} > 0 )); then
        if ! command -v node >/dev/null 2>&1; then
          echo " -> Found .p8.png cartridges in assets/gameboy/data/p8/, but 'node' is not on PATH."
          echo "    Install Node.js 20+ or convert them manually with: node tools/pico-8/pico-8.mjs extract <file.p8.png>"
          exit 1
        fi
        for png_cart in "${p8_pngs[@]}"; do
          rel_name="${png_cart#${GAMEBOY_STAGE}/data/p8/}"
          out_p8="${png_cart%.p8.png}.p8"
          rel_out="${rel_name%.p8.png}.p8"
          if [[ -f "${out_p8}" ]]; then
            echo " -> Skipping ${rel_name} (explicit ${rel_out} already present)"
          else
            echo " -> Auto-extracting ${rel_name} -> ${rel_out}"
            node tools/pico-8/pico-8.mjs extract "${png_cart}" "${out_p8}"
          fi
          rm -f "${png_cart}"
        done
      fi
      rm -f "${GAMEBOY_PK3}"
      if command -v zip >/dev/null 2>&1; then
        (cd "${GAMEBOY_STAGE}" && env -u ZIP -u ZIPOPT zip -9r "${GAMEBOY_PK3}" .)
      elif command -v 7z >/dev/null 2>&1; then
        (cd "${GAMEBOY_STAGE}" && 7z a -tzip -mx=9 "${GAMEBOY_PK3}" .)
      elif command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
        PY="$(command -v python3 || command -v python)"
        "$PY" -c "import os, zipfile, sys; z=zipfile.ZipFile(sys.argv[1],'w',zipfile.ZIP_DEFLATED); [z.write(os.path.join(r,f), os.path.relpath(os.path.join(r,f), sys.argv[2]).replace(os.sep,'/')) for r,_,fs in os.walk(sys.argv[2]) for f in fs]; z.close()" "${GAMEBOY_PK3}" "${GAMEBOY_STAGE}"
      else
        echo " -> Error: no zip, 7z, or python found to package ${GAMEBOY_PK3}... aborting"
        exit 1
      fi
      if [[ ! -s "${GAMEBOY_PK3}" ]]; then
        echo " -> Error: expected ${GAMEBOY_PK3} was not created... aborting"
        exit 1
      fi
      cleanup_gameboy_stage
      trap - EXIT
    fi
  fi
  exit 0
fi
