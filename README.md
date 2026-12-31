# SpeedRunner

Wrapper around retro emulator(s) for setting up speed running challenges.

Controls assume a basic Nintendo/XBox controller naming scheme: ABXY, R/L, Start/Select, Directions.

# Disclosure

This project has used AI in the generation of the code and the placeholder assets (SFX, icons, etc).

# ROMs

This project should be used to play games you legally own and have acquired in legal ways.
For example, [HomeBrew NES games](https://itch.io/c/632436/nes-homebrew-games) or creating your own
backups using your own cartridge reader.

# Prerequisites

1. [git](https://git-scm.com/): for managing Challenge Collections. Technically optional, but is the most convinient way to download and update challenges.
2. [7z](https://www.7-zip.org/): Required only for 7z archived roms. If you do not have those, then it's not required.

# Installation

Download from the Releases page, run the executable file! The app will guide you through some first time configuration (configuring your ROM collection, configuring your Challenge collections).

# Build

SpeedRunner consists of two parts:
1. **Native Libretro GDExtension shim** (`native/libretro_gdext/`): a small C++ wrapper around `libretro.h` and `godot-cpp` compiled into `addons/libretro/bin/`. You do **not** need to compile RetroArch or emulator cores from source—the shim dynamically loads standard libretro cores (`fceumm`, `snes9x`, `gambatte`, etc.) at runtime, which can be downloaded in-app via **Library Manager → Cores**.
2. **Godot 4.8+ project**: the GDScript UI, challenge runner, and creator studio.

## Common Prerequisites

- **Godot 4.8+** (standard edition; GDExtension targets API `4.7+`)
- **Git**
- **Python 3.8+** and **SCons 4.0+** (`pip install scons` or via your OS package manager)
- **`godot-cpp`** (ignored by git; must be cloned before compiling the native shim):

```bash
git clone --depth 1 --branch 10.0.1-stable https://github.com/godotengine/godot-cpp.git native/libretro_gdext/godot-cpp
```

> **Tip:** If you prefer not to install SCons globally, you can install it into a local virtualenv at `native/libretro_gdext/.venv` (already in `.gitignore`):
> ```bash
> python3 -m venv native/libretro_gdext/.venv
> native/libretro_gdext/.venv/bin/pip install scons
> ```
> Then invoke `.venv/bin/scons` (or `.venv\Scripts\scons` on Windows) in the commands below.

---

## Linux (Native)

### Dependencies

- **Debian / Ubuntu:**
  ```bash
  sudo apt install build-essential python3 python3-pip scons
  ```
- **Fedora:**
  ```bash
  sudo dnf install gcc-c++ python3 scons
  ```
- **Arch Linux:**
  ```bash
  sudo pacman -S base-devel python scons
  ```

### Compile

```bash
cd native/libretro_gdext

# Debug build (required for running in the Godot Editor and Debug exports)
scons platform=linux target=template_debug

# Release build (required for Release exports)
scons platform=linux target=template_release production=yes
```

Outputs are written to `addons/libretro/bin/libgdlibretro.linux.template_{debug,release}.<arch>.so` (`x86_64` or `arm64`).

---

## Windows (Native)

### Dependencies

- **Visual Studio 2022** (or **Build Tools for Visual Studio**) with the **Desktop development with C++** workload *(recommended)*, **or** **MSYS2 / MinGW-w64** (`mingw-w64-x86_64-gcc`).
- **Python 3.8+** and **SCons 4.0+**:
  ```powershell
  py -m pip install scons
  ```

### Compile

Open an **x64 Native Tools Command Prompt for VS** (or PowerShell with MSVC tools on `PATH`):

```powershell
cd native\libretro_gdext

# Debug build (Godot Editor & Debug exports)
scons platform=windows target=template_debug arch=x86_64

# Release build (Release exports)
scons platform=windows target=template_release arch=x86_64 production=yes
```

*(If building with MinGW-w64 on Windows instead of MSVC, append `use_mingw=yes`.)*

Outputs are written to `addons/libretro/bin/libgdlibretro.windows.template_{debug,release}.x86_64.dll`.

---

## macOS (Native)

### Dependencies

- **Xcode Command Line Tools:**
  ```bash
  xcode-select --install
  ```
- **Python 3.8+** and **SCons 4.0+:**
  ```bash
  brew install scons
  ```

### Compile

```bash
cd native/libretro_gdext

# Debug universal build (Apple Silicon arm64 + Intel x86_64)
scons platform=macos target=template_debug arch=universal

# Release universal build
scons platform=macos target=template_release arch=universal production=yes
```

*(For faster local development builds, you can pass `arch=arm64` or `arch=x86_64` instead of `arch=universal`.)*

Outputs are written to `addons/libretro/bin/libgdlibretro.macos.template_{debug,release}.framework/`.

---

## Cross-Compiling from Linux

### Linux → Windows (`x86_64`)

Cross-compiling for Windows from Linux is directly supported by `godot-cpp` using **MinGW-w64**.

#### Dependencies

- **Debian / Ubuntu:**
  ```bash
  sudo apt install mingw-w64
  ```
  > **Important (Debian / Ubuntu):** `godot-cpp` requires the **POSIX** threading model for MinGW. Switch the default alternatives to `-posix` if needed:
  > ```bash
  > sudo update-alternatives --config x86_64-w64-mingw32-gcc
  > sudo update-alternatives --config x86_64-w64-mingw32-g++
  > ```
- **Fedora:**
  ```bash
  sudo dnf install mingw64-gcc-c++
  ```
- **Arch Linux:**
  ```bash
  sudo pacman -S mingw-w64-gcc
  ```

#### Compile

```bash
cd native/libretro_gdext

scons platform=windows target=template_debug arch=x86_64
scons platform=windows target=template_release arch=x86_64 production=yes
```

`godot-cpp` automatically invokes `x86_64-w64-mingw32-g++` and statically links `libgcc`/`libstdc++` (`use_static_cpp=yes` by default), so the resulting `.dll` files in `addons/libretro/bin/` have no extra MinGW runtime DLL dependencies.

---

### Linux → macOS (`universal` / `arm64` / `x86_64`)

Cross-compiling for macOS from Linux is supported by `godot-cpp` via **[OSXCross](https://github.com/tpoechtrager/osxcross)**, with one caveat: due to Apple's Xcode license, you must provide a macOS SDK archive (e.g. `MacOSX14.x.sdk.tar.xz`) packaged from Xcode on a Mac.

#### Dependencies (Debian / Ubuntu example)

```bash
sudo apt install clang cmake patch libxml2-dev libssl-dev zlib1g-dev xz-utils bzip2 cpio
```

#### Set up OSXCross (one-time)

```bash
git clone https://github.com/tpoechtrager/osxcross.git ~/osxcross
# Copy your MacOSX<version>.sdk.tar.xz into ~/osxcross/tarballs/
cd ~/osxcross
UNATTENDED=1 ./build.sh
```

Check the generated Darwin triplet name in `~/osxcross/target/bin/` (for example, `x86_64-apple-darwin23.5-clang++` means `osxcross_sdk=darwin23.5`).

#### Compile

```bash
export OSXCROSS_ROOT=~/osxcross
cd native/libretro_gdext

# Replace darwin23.5 with the exact darwin version in $OSXCROSS_ROOT/target/bin/
scons platform=macos target=template_debug arch=universal osxcross_sdk=darwin23.5
scons platform=macos target=template_release arch=universal osxcross_sdk=darwin23.5 production=yes
```

> **Note:** Cross-compiled macOS binaries are unsigned. For signed/notarized macOS releases (or to avoid managing an Apple SDK locally), building on a macOS CI runner (e.g. GitHub Actions `macos-14` / `macos-15`) is usually simpler.

---

## Running & Exporting the Godot Project

1. After compiling the `template_debug` native library for your host OS, open the repository root in **Godot 4.8+** and press **F5** (or run `godot --path .` from the command line).
2. Inside the app, open **Library Manager → Cores** to download libretro cores (e.g., `fceumm`, `snes9x`, `gambatte`), and **Library Manager → ROMs** to point to your ROM folder(s).
3. To export standalone builds, compile `target=template_release production=yes` for each target OS, install the matching Godot export templates, and export via **Project → Export...**.

# Challenge Format

Each "challenge" is a zip file that contains a manifest file and a save-state file as well as a banner/icon png file.

Files :

- starting-state.state
- manifest.yml
- icon.png
- banner.png

`manifest.yml`

```yaml
name: Some NES Game Get Item Challenge
details: |
  See how fast you can grab a powerup!
core: fceumm  # libretro core name (save states are core-specific, e.g. fceumm, snes9x, gambatte)
rom: 
  description: some-nes-game.nes
  sha256: abc123
rules:
	time-limit: 10s  # optional rule. If present the player loses after this much time ellapses
	win-state:
		# each item in list is considered an "AND" (all rules must be met to win)
		- name: Has powerup
		  delay: 45  # optional: wait N emulated frames after rule is met (e.g. for powerup/death animation)
		  values: 
			# each value inside a rule is considered an "OR" (any match satisfies this rule)
			# `$` references memory locations. Basic math (+, -, *, /, %), bitwise (&, |, ^, ~, <<, >>), comparisons (==, !=, <, >, <=, >=), and parentheses are supported. It's not a full scripting language.
			# supported
			- "$0756 == 0x01"
			- "$0756 == 0x02"
	lose-state:
		- name: Has gone too far in the level
		  message: "Out of bounds!"
		  effect: fail  # optional: "fail" (default) or "rewind"
		  # rewind: 3s  # when effect is "rewind" (or if set, implies effect: rewind), rewinds N seconds instead of ending the run
		  values:
			- "($006D * 256) + $0086 > 500"  # the player has gone over 500px to the right
```

## Game Design

The game's main menu has a Create and Play options.

### Play

On first load the player chooses a directory (or directories) where all their games are located.
Each of those games (ROMs) will have their SHA checked and cached.

The player has a button to open the "Challenge Directory" in their OS's file explorer app.
The player will put the challenge zip files into this directory.

Each challenge is associated with the ROMs in the directory selected. Any challenges without
a matching ROM will be highlighted and the Description and SHA should be displayed so the user knows
what they are missing.

Each Challenge shows it's "icon.png" file with the name. When the player selects that challenge a popup is shown
with the banner.png and the "details" text, a local leaderboard (top 5 times) and an option to "Play!"
or go "Back". Back will close the popup.

Choosing "Play" will load the matching rom, load the save state from the zip, present the player with a "3, 2, 1 GO!",
and then when any of the winning-state or losing-steate rules are met, then the appropriate action is taken.

#### Lose Action

If the player loses, they are given the "message" for that rule. After they press the A button it will reset the challenge and present with the "3, 2, 1 GO!". B Button will take them back to the challenge screen.

#### Win Action

Shows the player where they stand in the local leader board (maybe the 5 worse and 5 better than them?), then A button retries and B button goes back to challenge screen.
