# Changelog

All notable user-facing changes to SpeedRunner are documented in this file.

## [1.3.0]

- **Missing Core Prompt:** Launching a game or challenge without its required Libretro core now prompts you to download it directly (if recognized) or shows a clear error message instead of hanging.
- **Start Opens Menu & Clickable Menu Button:** Physical `Start` now opens the in-game Menu (great for devices without a dedicated Home button like Steam Deck), emulated `Start` and `Select` are left unbound by default, and the play-screen Menu prompt is now a mouse-clickable **Menu** button.
- **Select + Start Fast Restart:** Holding `Select` while pressing `Start` during gameplay triggers an immediate fast restart without opening the Menu.
- **Per-Challenge `enabled-buttons`:** Challenge manifests can now declare `enabled-buttons` to restrict or allow specific buttons (with `start` and `select` disabled by default unless explicitly enabled).
- **Unbound Buttons Warning & Quick Bind:** When a challenge enables buttons that are currently unbound (such as `Start` or `Select`), SpeedRunner alerts you and provides a **Controller Settings** quick-bind modal so you can bind them on the spot before playing.
- **Controller Navigation in Settings:** Added automatic initial focus, `L`/`R` tab switching, focus rings, auto-scrolling, and preserved focus across rebuilds so the entire Settings screen works smoothly with a gamepad.
- **Linux AppImage Icon & Steam Deck Integration:** Fixed AppImage `.DirIcon` (256×256 PNG), embedded desktop/hicolor icons, explicit runtime window icon (`DisplayServer.set_icon`), and automatic user icon/desktop registration in `AppRun` so icons display properly in KDE Plasma and Steam Deck.
- **Clearer Collection Download Label:** Renamed the **Clone Repo** button to **Download** in the Challenge Collections dialog.
- **Challenge ROM Patching (`rom-patch`):** Challenge manifests can now declare an ordered `rom-patch` list (`.ips`, `.bps`, and `.ups` files bundled in the `.challenge`), automatically applied in sequence when loading the ROM and cached in the user `patch-cache/` directory.
- **Initial RAM Overrides (`initial-ram`):** Challenge manifests can now specify RAM addresses and values to write right after loading the save state and before the countdown/timer begins (e.g., setting a power-up state without re-recording the save state).
- **In-Place Linux AppImage Self-Update:** When running from a Linux AppImage, **Settings → Check for Updates** now offers an **Install Update** button that downloads the new AppImage, verifies its SHA-256 checksum, atomically replaces it in place (keeping Steam/desktop shortcuts intact), and lets you restart directly into the new version.
- **Recent ROMs in Library Manager:** Library Manager now tracks your last 10 played ROMs and displays them automatically when neither a Folder nor Letter filter is selected.

## [1.2.0]

- **Super Challenges (Playlists):** Support sequential multi-game playlists in `challenge-collection.yml` with a 2×2 composite icon of the first four challenges, a single timer that pauses between stages, medals, and leaderboards.
- **Settings Screen:** Added a top-level **Settings** option on the main menu for language selection, per-console button remapping (**NES**, **SNES**, and **Game Boy** for both gamepad and keyboard), and checking for updates.
- **Localization:** Added app UI localization (`English` and `Español`) and localized challenge manifest fields (`details.<locale>`, `message.<locale>`, `name.<locale>`) with automatic fallback to base fields.
- **Unified Library & Challenge Creation:** Consolidated the standalone Create option into **Library Manager** (`Create Challenge` button on ROM cards), moved ROM folder management to a dedicated **ROM Config** tab, and added persistent tri-state `(Round)` / `[Square]` filename tag filters (include, exclude, ignore) discovered dynamically from your library.
- **Version & Update Checker:** Displays the current version on the main menu and lets you check GitHub Releases for newer versions in Settings.
- **New Install Formats:** Added Linux `.AppImage` and Windows installer packages alongside portable archives.

## [1.1.0]

- **Play Screen Layout & Controller Overlay:** Enforced centered integer canvas scaling with a 3-column Play layout and a live NES/SNES/GB controller button indicator.
- **Challenge Collections & Git Support:** Added the **Change Collection** modal with `challenge-collection.yml` metadata and `icon.png` support, moved the default collection to `default_challenges/`, and added public Git repository cloning and one-click `Update` (`git pull`).
- **Archive ROM Support:** Added non-recursive `.zip` and `.7z` peeking in both the ROM scanner and Create Challenge Studio.
- **Faster ROM Browsing:** Moved ROM SHA-256 scanning to a background thread, added folder/first-letter filters and pagination in Library Manager, and eliminated lag on large ROM libraries.
- **`prevent-win` Lose Effect:** Added a `prevent-win` lose-state mode with a desaturated screen washout, "Mission Failed" indicator, and audio cue so players can keep practicing before retrying.
- **Per-Challenge Leaderboards (v2):** Keyed high scores by challenge path with full UTC ISO-8601 timestamps so cloned challenges track scores separately.
- **Controller Navigation Polish:** Added `X` button shortcut on the Challenge Browser to focus and navigate top-bar actions with a controller.

## [1.0.0]

- Initial release of SpeedRunner for NES (`fceumm`), SNES (`snes9x`), and Game Boy/GBC (`gambatte`) via Libretro cores.
- Main menu carousel, Game & Challenge Browser, millisecond timers, secret Gold/Silver/Bronze medals, beaten checkmarks, and local top-5 leaderboards.
- RAM rule engine supporting `win-state`, `lose-state` (`fail` and live `rewind`), `cheer-state` effects, `latch-state` variables, frame delays, and `forgiveness-frames`.
- Create Challenge Studio with live RAM search/watch, save-state capture and reuse, icon/banner capture, variable speed playback, and `.challenge` folder/zip export.
- Library Manager for ROM folder scanning (matched by SHA-256) and in-app Libretro core downloads.
- Controller-first navigation, Home button pause menu, menu background music, and UI sound effects.
