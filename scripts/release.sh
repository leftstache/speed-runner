#!/usr/bin/env bash
set -euo pipefail

# SpeedRunner Release Build Script
# Cleans build outputs, compiles native Libretro GDExtension release binaries,
# runs Godot headless release exports, and packages versioned release archives + SHA256SUMS.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NATIVE_DIR="$ROOT_DIR/native/libretro_gdext"
GODOT_CPP_DIR="$NATIVE_DIR/godot-cpp"
GODOT_CPP_BRANCH="${GODOT_CPP_BRANCH:-10.0.1-stable}"
BUILD_DIR="$ROOT_DIR/build"
DIST_DIR="$ROOT_DIR/dist"
ADDON_BIN_DIR="$ROOT_DIR/addons/libretro/bin"

PLATFORMS_ARG=""
VERSION=""
GODOT_BIN="${GODOT_BIN:-}"
SCONS_BIN="${SCONS_BIN:-}"
APPIMAGETOOL_BIN="${APPIMAGETOOL_BIN:-}"
APPIMAGE_TOOLS_CACHE="${APPIMAGE_TOOLS_CACHE:-$HOME/.cache/speedrunner-appimage-tools}"
SEVENZIP_URL="${SEVENZIP_URL:-https://github.com/ip7z/7zip/releases/download/26.07/7z2607-linux-x64.tar.xz}"
DUGITE_URL="${DUGITE_URL:-https://github.com/desktop/dugite-native/releases/download/v2.56.1-1/dugite-native-v2.56.1-43cd244-ubuntu-x64.tar.gz}"
SKIP_CLEAN=0
SKIP_NATIVE=0
NO_PACKAGE=0
NO_BUNDLE_TOOLS=0
REQUIRE_INSTALLERS=0
JOBS=""

usage() {
  cat <<'EOF'
Usage: scripts/release.sh [options]

Options:
  --platform <list>      Comma-separated target platform(s): linux, windows, macos, or all
                         (default: auto-detected from host OS; on Linux includes windows if mingw-w64 is installed)
  --version <X.Y.Z>      Override release version (default: read config/version from project.godot)
  --godot <path>         Path to Godot 4.8+ executable (default: $GODOT_BIN or auto-detected)
  --scons <path>         Path to scons executable (default: $SCONS_BIN, .venv/bin/scons, or PATH)
  --appimagetool <path>  Path to appimagetool binary/AppImage for Linux .AppImage packaging
  --require-installers   Fail if appimagetool (Linux) or makensis (Windows) is not available
  --no-bundle-tools      Skip bundling portable 7z and git into the Linux AppImage
  --skip-clean           Skip cleaning build/, dist/, and native object files before building
  --skip-native          Skip compiling native GDExtension binaries (reuse existing addons/libretro/bin/)
  --no-package           Skip packaging dist/ archives, installers, and SHA256SUMS.txt
  -j, --jobs <N>         Parallel build jobs for SCons (default: CPU core count)
  -h, --help             Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --platform)
      PLATFORMS_ARG="$2"
      shift 2
      ;;
    --version)
      VERSION="$2"
      shift 2
      ;;
    --godot)
      GODOT_BIN="$2"
      shift 2
      ;;
    --scons)
      SCONS_BIN="$2"
      shift 2
      ;;
    --appimagetool)
      APPIMAGETOOL_BIN="$2"
      shift 2
      ;;
    --require-installers)
      REQUIRE_INSTALLERS=1
      shift
      ;;
    --no-bundle-tools)
      NO_BUNDLE_TOOLS=1
      shift
      ;;
    --skip-clean)
      SKIP_CLEAN=1
      shift
      ;;
    --skip-native)
      SKIP_NATIVE=1
      shift
      ;;
    --no-package)
      NO_PACKAGE=1
      shift
      ;;
    -j|--jobs)
      JOBS="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

log() {
  echo "[release] $*"
}

die() {
  echo "[release] ERROR: $*" >&2
  exit 1
}

detect_jobs() {
  if [[ -n "$JOBS" ]]; then
    echo "$JOBS"
    return
  fi
  if command -v nproc >/dev/null 2>&1; then
    nproc
  elif command -v sysctl >/dev/null 2>&1; then
    sysctl -n hw.ncpu
  else
    echo 4
  fi
}

detect_version() {
  if [[ -n "$VERSION" ]]; then
    echo "${VERSION#v}"
    return
  fi
  local v
  v="$(sed -nE 's/^config\/version="([^"]+)"/\1/p' "$ROOT_DIR/project.godot" | head -n 1)"
  [[ -n "$v" ]] || die "Could not read config/version from project.godot; pass --version X.Y.Z"
  echo "${v#v}"
}

detect_godot() {
  if [[ -n "$GODOT_BIN" ]]; then
    [[ -x "$GODOT_BIN" ]] || command -v "$GODOT_BIN" >/dev/null 2>&1 || die "Specified Godot binary not found: $GODOT_BIN"
    echo "$GODOT_BIN"
    return
  fi
  for cand in godot godot4 Godot_v4.8-stable_linux.x86_64; do
    if command -v "$cand" >/dev/null 2>&1; then
      command -v "$cand"
      return
    fi
  done
  if [[ -d "$HOME/Apps" ]]; then
    local found
    found="$(ls -1 "$HOME"/Apps/Godot_v4.* 2>/dev/null | sort -V | tail -n 1 || true)"
    if [[ -n "$found" && -x "$found" ]]; then
      echo "$found"
      return
    fi
  fi
  if [[ -x "/Applications/Godot.app/Contents/MacOS/Godot" ]]; then
    echo "/Applications/Godot.app/Contents/MacOS/Godot"
    return
  fi
  die "Godot 4.8+ executable not found. Pass --godot /path/to/godot or set GODOT_BIN."
}

detect_scons() {
  if [[ -n "$SCONS_BIN" ]]; then
    [[ -x "$SCONS_BIN" ]] || command -v "$SCONS_BIN" >/dev/null 2>&1 || die "Specified scons binary not found: $SCONS_BIN"
    echo "$SCONS_BIN"
    return
  fi
  if [[ -x "$NATIVE_DIR/.venv/bin/scons" ]]; then
    echo "$NATIVE_DIR/.venv/bin/scons"
    return
  fi
  if command -v scons >/dev/null 2>&1; then
    command -v scons
    return
  fi
  die "scons not found. Install scons or create native/libretro_gdext/.venv (see README.md)."
}

resolve_platforms() {
  local raw="$PLATFORMS_ARG"
  if [[ -z "$raw" ]]; then
    case "$(uname -s)" in
      Linux*)
        if command -v x86_64-w64-mingw32-g++ >/dev/null 2>&1; then
          raw="linux,windows"
        else
          raw="linux"
        fi
        ;;
      Darwin*)
        raw="macos"
        ;;
      MINGW*|MSYS*|CYGWIN*)
        raw="windows"
        ;;
      *)
        raw="linux"
        ;;
    esac
  elif [[ "$raw" == "all" ]]; then
    raw="linux,windows,macos"
  fi

  local out=()
  IFS=',' read -r -a parts <<< "$raw"
  for p in ${parts[@]+"${parts[@]}"}; do
    local clean
    clean="$(echo "$p" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    case "$clean" in
      linux|windows|macos)
        out+=("$clean")
        ;;
      "")
        ;;
      *)
        die "Unsupported platform '$clean'. Expected: linux, windows, macos, or all."
        ;;
    esac
  done
  [[ ${#out[@]} -gt 0 ]] || die "No target platforms resolved."
  printf '%s\n' "${out[@]}"
}

ensure_godot_cpp() {
  if [[ -f "$GODOT_CPP_DIR/SConstruct" ]]; then
    return
  fi
  log "Cloning godot-cpp ($GODOT_CPP_BRANCH) into $GODOT_CPP_DIR..."
  git clone --depth 1 --branch "$GODOT_CPP_BRANCH" https://github.com/godotengine/godot-cpp.git "$GODOT_CPP_DIR"
}

clean_outputs() {
  local platforms=("$@")
  log "Cleaning build/ and dist/ artifacts..."
  rm -rf "$DIST_DIR"
  for p in "${platforms[@]}"; do
    rm -rf "$BUILD_DIR/$p"
  done

  if [[ "$SKIP_NATIVE" -eq 0 && -f "$GODOT_CPP_DIR/SConstruct" ]]; then
    local scons_cmd
    scons_cmd="$(detect_scons)"
    for p in "${platforms[@]}"; do
      log "Cleaning native objects for $p..."
      case "$p" in
        linux)
          (cd "$NATIVE_DIR" && "$scons_cmd" -c platform=linux target=template_release arch=x86_64 production=yes >/dev/null 2>&1 || true)
          rm -f "$ADDON_BIN_DIR"/libgdlibretro.linux.template_release*.so
          ;;
        windows)
          (cd "$NATIVE_DIR" && "$scons_cmd" -c platform=windows target=template_release arch=x86_64 production=yes >/dev/null 2>&1 || true)
          rm -f "$ADDON_BIN_DIR"/libgdlibretro.windows.template_release*.dll
          ;;
        macos)
          local extra=()
          [[ -n "${OSXCROSS_SDK:-}" ]] && extra+=("osxcross_sdk=$OSXCROSS_SDK")
          (cd "$NATIVE_DIR" && "$scons_cmd" -c platform=macos target=template_release arch=universal production=yes ${extra[@]+"${extra[@]}"} >/dev/null 2>&1 || true)
          rm -rf "$ADDON_BIN_DIR"/libgdlibretro.macos.template_release*.dylib "$ADDON_BIN_DIR"/libgdlibretro.macos.template_release.framework
          ;;
      esac
    done
  fi
}

build_native() {
  local platform="$1"
  local scons_cmd="$2"
  local jobs="$3"

  ensure_godot_cpp
  mkdir -p "$ADDON_BIN_DIR"
  log "Building native GDExtension (release) for $platform (-j$jobs)..."

  case "$platform" in
    linux)
      (cd "$NATIVE_DIR" && "$scons_cmd" platform=linux target=template_release arch=x86_64 production=yes -j"$jobs")
      [[ -f "$ADDON_BIN_DIR/libgdlibretro.linux.template_release.x86_64.so" ]] || die "Expected Linux release .so was not produced."
      ;;
    windows)
      local extra=()
      if [[ "$(uname -s)" == MINGW* || "$(uname -s)" == MSYS* ]]; then
        if ! command -v cl >/dev/null 2>&1 && command -v x86_64-w64-mingw32-g++ >/dev/null 2>&1; then
          extra+=("use_mingw=yes")
        fi
      fi
      (cd "$NATIVE_DIR" && "$scons_cmd" platform=windows target=template_release arch=x86_64 production=yes ${extra[@]+"${extra[@]}"} -j"$jobs")
      [[ -f "$ADDON_BIN_DIR/libgdlibretro.windows.template_release.x86_64.dll" ]] || die "Expected Windows release .dll was not produced."
      ;;
    macos)
      local extra=()
      [[ -n "${OSXCROSS_SDK:-}" ]] && extra+=("osxcross_sdk=$OSXCROSS_SDK")
      (cd "$NATIVE_DIR" && "$scons_cmd" platform=macos target=template_release arch=universal production=yes ${extra[@]+"${extra[@]}"} -j"$jobs")
      [[ -f "$ADDON_BIN_DIR/libgdlibretro.macos.template_release.dylib" ]] || die "Expected macOS release .dylib was not produced."
      ;;
  esac
}

export_godot_target() {
  local platform="$1"
  local godot_cmd="$2"

  case "$platform" in
    linux)
      mkdir -p "$BUILD_DIR/linux"
      log "Exporting Godot release: Linux -> build/linux/SpeedRunner.x86_64"
      "$godot_cmd" --headless --path "$ROOT_DIR" --export-release "Linux" "$BUILD_DIR/linux/SpeedRunner.x86_64"
      [[ -f "$BUILD_DIR/linux/SpeedRunner.x86_64" ]] || die "Linux export did not produce build/linux/SpeedRunner.x86_64"
      chmod +x "$BUILD_DIR/linux/SpeedRunner.x86_64"
      ;;
    windows)
      mkdir -p "$BUILD_DIR/windows"
      log "Exporting Godot release: Windows Desktop -> build/windows/SpeedRunner.exe"
      "$godot_cmd" --headless --path "$ROOT_DIR" --export-release "Windows Desktop" "$BUILD_DIR/windows/SpeedRunner.exe"
      [[ -f "$BUILD_DIR/windows/SpeedRunner.exe" ]] || die "Windows export did not produce build/windows/SpeedRunner.exe"
      ;;
    macos)
      mkdir -p "$BUILD_DIR/macos"
      log "Exporting Godot release: macOS -> build/macos/SpeedRunner.zip"
      "$godot_cmd" --headless --path "$ROOT_DIR" --export-release "macOS" "$BUILD_DIR/macos/SpeedRunner.zip"
      [[ -f "$BUILD_DIR/macos/SpeedRunner.zip" ]] || die "macOS export did not produce build/macos/SpeedRunner.zip"
      ;;
  esac
}

detect_appimagetool() {
  if [[ -n "$APPIMAGETOOL_BIN" && -x "$APPIMAGETOOL_BIN" ]]; then
    echo "$APPIMAGETOOL_BIN"
    return 0
  fi
  for cand in appimagetool appimagetool-x86_64.AppImage; do
    if command -v "$cand" >/dev/null 2>&1; then
      command -v "$cand"
      return 0
    fi
  done
  if [[ -x "$HOME/.cache/appimagetool/appimagetool-x86_64.AppImage" ]]; then
    echo "$HOME/.cache/appimagetool/appimagetool-x86_64.AppImage"
    return 0
  fi
  return 1
}


ensure_appimage_bundled_tools() {
  local sevenzip_bin="$APPIMAGE_TOOLS_CACHE/7z/7zzs"
  local git_root="$APPIMAGE_TOOLS_CACHE/git"

  if [[ ! -x "$sevenzip_bin" ]]; then
    log "Downloading static 7-Zip (7zzs) for AppImage bundle..."
    local tmp_dir
    tmp_dir="$(mktemp -d)"
    curl -fSL --retry 3 --retry-delay 5 -o "$tmp_dir/7z.tar.xz" "$SEVENZIP_URL"
    tar -xf "$tmp_dir/7z.tar.xz" -C "$tmp_dir" 7zzs
    mkdir -p "$APPIMAGE_TOOLS_CACHE/7z"
    mv -f "$tmp_dir/7zzs" "$sevenzip_bin"
    chmod +x "$sevenzip_bin"
    rm -rf "$tmp_dir"
  fi

  if [[ ! -x "$git_root/bin/git" || ! -x "$git_root/libexec/git-core/git-remote-http" || ! -f "$git_root/ssl/cacert.pem" ]]; then
    log "Downloading portable Git (dugite-native) for AppImage bundle..."
    local tmp_dir
    tmp_dir="$(mktemp -d)"
    mkdir -p "$tmp_dir/extract"
    curl -fSL --retry 3 --retry-delay 5 -o "$tmp_dir/dugite.tar.gz" "$DUGITE_URL"
    tar -xzf "$tmp_dir/dugite.tar.gz" -C "$tmp_dir/extract"
    rm -rf "$git_root"
    mkdir -p "$git_root/bin" "$git_root/libexec/git-core" "$git_root/ssl"
    mv -f "$tmp_dir/extract/bin/git" "$git_root/bin/git"
    mv -f "$tmp_dir/extract/libexec/git-core/git-remote-http" "$git_root/libexec/git-core/git-remote-http"
    mv -f "$tmp_dir/extract/ssl/cacert.pem" "$git_root/ssl/cacert.pem"
    chmod +x "$git_root/bin/git" "$git_root/libexec/git-core/git-remote-http"
    rm -rf "$tmp_dir"
  fi
}


bundle_appimage_tools() {
  local appdir="$1"
  if [[ "$NO_BUNDLE_TOOLS" -eq 1 ]]; then
    log "Skipping bundled 7z and git (--no-bundle-tools)."
    return 0
  fi

  ensure_appimage_bundled_tools

  local sevenzip_bin="$APPIMAGE_TOOLS_CACHE/7z/7zzs"
  local git_src="$APPIMAGE_TOOLS_CACHE/git"
  local git_dst="$appdir/usr/lib/git"

  # Static 7-Zip binary (zero shared library dependencies)
  cp -f "$sevenzip_bin" "$appdir/usr/bin/7z"
  chmod +x "$appdir/usr/bin/7z"

  # Minimal relocatable Git (clone/pull over HTTPS + CA bundle)
  mkdir -p "$git_dst/bin" "$git_dst/libexec/git-core" "$git_dst/share/git-core/templates" "$git_dst/ssl"
  cp -f "$git_src/bin/git" "$git_dst/bin/git"
  cp -f "$git_src/libexec/git-core/git-remote-http" "$git_dst/libexec/git-core/git-remote-http"
  ln -sf git-remote-http "$git_dst/libexec/git-core/git-remote-https"
  ln -sf ../../bin/git "$git_dst/libexec/git-core/git"
  cp -f "$git_src/ssl/cacert.pem" "$git_dst/ssl/cacert.pem"
  chmod +x "$git_dst/bin/git" "$git_dst/libexec/git-core/git-remote-http"

  cat > "$appdir/usr/bin/git" <<'GITEOF'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(dirname "$(readlink -f "$0")")/.."
GIT_ROOT="$HERE/lib/git"
export GIT_EXEC_PATH="$GIT_ROOT/libexec/git-core"
export GIT_TEMPLATE_DIR="$GIT_ROOT/share/git-core/templates"
export GIT_SSL_CAINFO="$GIT_ROOT/ssl/cacert.pem"
export GIT_CONFIG_NOSYSTEM=1
exec "$GIT_ROOT/bin/git" "$@"
GITEOF
  chmod +x "$appdir/usr/bin/git"
  log "Bundled portable 7z and git into AppDir."
}


package_linux_appimage() {
  local version="$1"
  local tool=""
  if ! tool="$(detect_appimagetool)"; then
    if [[ "$REQUIRE_INSTALLERS" -eq 1 ]]; then
      die "appimagetool not found (required by --require-installers). Pass --appimagetool or set APPIMAGETOOL_BIN."
    fi
    log "Skipping Linux AppImage (appimagetool not installed)."
    return 0
  fi

  local appdir="$DIST_DIR/SpeedRunner.AppDir"
  local out_appimage="$DIST_DIR/SpeedRunner-v${version}-x86_64.AppImage"
  rm -rf "$appdir" "$out_appimage"
  mkdir -p "$appdir/usr/bin" \
    "$appdir/usr/share/applications" \
    "$appdir/usr/share/icons/hicolor/256x256/apps" \
    "$appdir/usr/share/icons/hicolor/scalable/apps"

  cp -f "$BUILD_DIR/linux/"* "$appdir/usr/bin/"
  cp -f "$ROOT_DIR/README.md" "$ROOT_DIR/LICENSE" "$appdir/usr/bin/"
  chmod +x "$appdir/usr/bin/SpeedRunner.x86_64"

  bundle_appimage_tools "$appdir"

  cp -f "$ROOT_DIR/packaging/linux/speedrunner.desktop" "$appdir/speedrunner.desktop"
  cp -f "$ROOT_DIR/packaging/linux/speedrunner.desktop" "$appdir/usr/share/applications/speedrunner.desktop"
  cp -f "$ROOT_DIR/packaging/linux/speedrunner.png" "$appdir/speedrunner.png"
  cp -f "$ROOT_DIR/packaging/linux/speedrunner.png" "$appdir/.DirIcon"
  cp -f "$ROOT_DIR/packaging/linux/speedrunner.png" "$appdir/usr/share/icons/hicolor/256x256/apps/speedrunner.png"
  cp -f "$ROOT_DIR/icon.svg" "$appdir/usr/share/icons/hicolor/scalable/apps/speedrunner.svg"

  cat > "$appdir/AppRun" <<'APPEOF'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(dirname "$(readlink -f "${0}")")"
export PATH="${PATH:-/usr/bin:/bin}:$HERE/usr/bin"

# Register user desktop entry & hicolor icon so KDE Plasma and Steam pick up the icon cleanly.
if [[ -n "${APPIMAGE:-}" && -f "${APPIMAGE:-}" && "${SPEEDRUNNER_NO_DESKTOP_INTEGRATION:-0}" != "1" && -n "${HOME:-}" ]]; then
  (
    XDG_DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
    ICON_PNG="$XDG_DATA/icons/hicolor/256x256/apps/speedrunner.png"
    ICON_SVG="$XDG_DATA/icons/hicolor/scalable/apps/speedrunner.svg"
    DESKTOP_OUT="$XDG_DATA/applications/speedrunner.desktop"
    mkdir -p "$(dirname "$ICON_PNG")" "$(dirname "$ICON_SVG")" "$(dirname "$DESKTOP_OUT")"
    cp -f "$HERE/speedrunner.png" "$ICON_PNG"
    cp -f "$HERE/usr/share/icons/hicolor/scalable/apps/speedrunner.svg" "$ICON_SVG"
    cat > "$DESKTOP_OUT" <<DESKEOF
[Desktop Entry]
Type=Application
Name=SpeedRunner
GenericName=Retro Speedrun Challenges
Comment=Play and create retro speedrunning challenges with Libretro cores
Exec="${APPIMAGE}" %U
Icon=${ICON_PNG}
Categories=Game;Emulator;
Terminal=false
StartupWMClass=SpeedRunner
DESKEOF
  ) >/dev/null 2>&1 || true
fi

exec "$HERE/usr/bin/SpeedRunner.x86_64" "$@"
APPEOF
  chmod +x "$appdir/AppRun"

  log "Packaging Linux AppImage with $tool..."
  if [[ "$tool" == *.AppImage ]]; then
    ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$tool" --appimage-extract-and-run "$appdir" "$out_appimage"
  else
    ARCH=x86_64 "$tool" "$appdir" "$out_appimage"
  fi
  rm -rf "$appdir"
  [[ -f "$out_appimage" ]] || die "AppImage build did not produce $out_appimage"
  chmod +x "$out_appimage"
  log "Packaged $out_appimage"
}


package_windows_installer() {
  local version="$1"
  local stage_dir="$2"
  if ! command -v makensis >/dev/null 2>&1; then
    if [[ "$REQUIRE_INSTALLERS" -eq 1 ]]; then
      die "makensis (NSIS) not found (required by --require-installers). Install nsis."
    fi
    log "Skipping Windows Installer (makensis/NSIS not installed)."
    return 0
  fi

  local out_exe="$DIST_DIR/SpeedRunner-v${version}-windows-x86_64-setup.exe"
  rm -f "$out_exe"
  log "Building Windows Installer via NSIS -> $out_exe"
  makensis -V2 \
    -DVERSION="$version" \
    -DSOURCE_DIR="$stage_dir" \
    -DOUTFILE="$out_exe" \
    "$ROOT_DIR/packaging/windows/speedrunner.nsi"
  [[ -f "$out_exe" ]] || die "NSIS did not produce $out_exe"
  log "Packaged $out_exe"
}


package_target() {
  local platform="$1"
  local version="$2"
  mkdir -p "$DIST_DIR"

  case "$platform" in
    linux)
      local pkg_name="SpeedRunner-v${version}-linux-x86_64"
      local stage_dir="$DIST_DIR/$pkg_name"
      rm -rf "$stage_dir"
      mkdir -p "$stage_dir"
      cp -f "$BUILD_DIR/linux/"* "$stage_dir/"
      cp -f "$ROOT_DIR/README.md" "$ROOT_DIR/LICENSE" "$stage_dir/"
      chmod +x "$stage_dir/SpeedRunner.x86_64"
      local archive="$DIST_DIR/${pkg_name}.tar.gz"
      rm -f "$archive"
      tar -C "$DIST_DIR" -czf "$archive" "$pkg_name"
      rm -rf "$stage_dir"
      log "Packaged $archive"
      package_linux_appimage "$version"
      ;;
    windows)
      local pkg_name="SpeedRunner-v${version}-windows-x86_64"
      local stage_dir="$DIST_DIR/$pkg_name"
      rm -rf "$stage_dir"
      mkdir -p "$stage_dir"
      cp -f "$BUILD_DIR/windows/"* "$stage_dir/"
      cp -f "$ROOT_DIR/README.md" "$ROOT_DIR/LICENSE" "$stage_dir/"
      local archive="$DIST_DIR/${pkg_name}.zip"
      rm -f "$archive"
      if command -v zip >/dev/null 2>&1; then
        (cd "$DIST_DIR" && zip -q -r "$archive" "$pkg_name")
      else
        python3 -c "import shutil; shutil.make_archive('$DIST_DIR/$pkg_name', 'zip', '$DIST_DIR', '$pkg_name')"
      fi
      log "Packaged $archive"
      package_windows_installer "$version" "$stage_dir"
      rm -rf "$stage_dir"
      ;;
    macos)
      local archive="$DIST_DIR/SpeedRunner-v${version}-macos-universal.zip"
      cp -f "$BUILD_DIR/macos/SpeedRunner.zip" "$archive"
      log "Packaged $archive"
      ;;
  esac
}

write_checksums() {
  local sum_file="$DIST_DIR/SHA256SUMS.txt"
  rm -f "$sum_file"
  local files=()
  while IFS= read -r f; do
    files+=("$f")
  done < <(find "$DIST_DIR" -maxdepth 1 -type f \( -name "*.tar.gz" -o -name "*.zip" -o -name "*.AppImage" -o -name "*-setup.exe" \) -exec basename {} \; | sort)
  [[ ${#files[@]} -gt 0 ]] || return

  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$DIST_DIR" && sha256sum "${files[@]}" > "$sum_file")
  elif command -v shasum >/dev/null 2>&1; then
    (cd "$DIST_DIR" && shasum -a 256 "${files[@]}" > "$sum_file")
  else
    python3 - "$DIST_DIR" "$sum_file" "${files[@]}" <<'PYEOF'
import hashlib, os, sys
dist_dir, out_file, names = sys.argv[1], sys.argv[2], sys.argv[3:]
with open(out_file, "w", encoding="utf-8") as out:
    for name in names:
        h = hashlib.sha256()
        with open(os.path.join(dist_dir, name), "rb") as f:
            for chunk in iter(lambda: f.read(65536), b""):
                h.update(chunk)
        out.write(f"{h.hexdigest()}  {name}\n")
PYEOF
  fi
  log "Wrote $sum_file"
}

main() {
  local version jobs godot_cmd scons_cmd
  version="$(detect_version)"
  jobs="$(detect_jobs)"
  godot_cmd="$(detect_godot)"

  local platforms=()
  while IFS= read -r line; do
    platforms+=("$line")
  done < <(resolve_platforms)

  log "Version:   v$version"
  log "Platforms: ${platforms[*]}"
  log "Godot:     $godot_cmd"
  log "Jobs:      $jobs"

  if grep -q "addons/godot_ai" "$ROOT_DIR/project.godot"; then
    echo "[release] WARNING: project.godot contains local godot_ai plugin/autoload entries (excluded from export_presets.cfg)." >&2
  fi

  if [[ "$SKIP_CLEAN" -eq 0 ]]; then
    clean_outputs "${platforms[@]}"
  fi

  if [[ "$SKIP_NATIVE" -eq 0 ]]; then
    scons_cmd="$(detect_scons)"
    log "SCons:     $scons_cmd"
    for p in "${platforms[@]}"; do
      build_native "$p" "$scons_cmd" "$jobs"
    done
  fi

  log "Refreshing Godot resource/class cache..."
  "$godot_cmd" --headless --path "$ROOT_DIR" --import

  for p in "${platforms[@]}"; do
    export_godot_target "$p" "$godot_cmd"
  done

  if [[ "$NO_PACKAGE" -eq 0 ]]; then
    for p in "${platforms[@]}"; do
      package_target "$p" "$version"
    done
    write_checksums
    log "Release artifacts ready in $DIST_DIR:"
    ls -lh "$DIST_DIR"
  fi
}

main "$@"
