# FX Organizer

A clean ReaImGui interface for managing REAPER's native `reaper-fxfolders.ini` (`[HiddenFX]` and custom folders) without cluttering plugin names with `#`.

## Features

- **Hide / Show plugins:** Click any plugin's status dot or select multiple plugins (`Shift`/`Cmd`/`Ctrl`) and press `H` to batch-hide or unhide them.
- **Format deduplication:** Automatically hides duplicate formats while keeping your preferred priority (`CLAP > VST3 > VST2 > AU`).
- **Auto-categorization:** Sorts visible plugins into category folders (`EQ`, `Dynamics`, `Reverb`, `Delay`, `Modulation`, `Instruments`, etc.).
- **Project Toolboxes:** Create custom plugin sets (e.g. `Live Mix`, `Podcast`) and switch between them. The active Toolbox is remembered per `.RPP` project.
- **Quick FX adding:** Double-click any plugin in the list (or press `Enter`) to add it straight to the selected track(s).
- **Safe editing:** Full Undo (`Cmd/Ctrl+Z`) and automatic `.bak` backup of `reaper-fxfolders.ini` before saving.

## Installation

### Option 1: ReaPack (Recommended — automatic updates)
1. In REAPER: **Extensions → ReaPack → Import repositories...**
2. Paste:
   ```text
   https://raw.githubusercontent.com/eliyahillel/reaper-fx-organizer/main/index.xml
   ```
3. Open **Extensions → ReaPack → Browse packages...**, search for **FX Organizer**, and install it (along with **ReaImGui** if you don't have it yet).

### Option 2: `.ReaperPkg` (REAPER 7.86+)
1. Download `FX Organizer.ReaperPkg` from [Releases](https://github.com/eliyahillel/reaper-fx-organizer/releases).
2. Drag and drop it onto REAPER.

## Notes & Requirements

- Requires **REAPER 7+** and **ReaImGui** (`ReaImGui: ReaScript binding for Dear ImGui` via ReaPack — if missing, the script prompts ReaPack to open the install page).
- After saving changes to `[HiddenFX]` or folders, click **Save & Restart** (or restart REAPER) so REAPER's native FX Browser reloads `reaper-fxfolders.ini`.

---

*(Built with AI assistance. If that's not your thing, feel free to skip it.)*
