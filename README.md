# REAPER FX Organizer

A ReaImGui script for managing REAPER's native `reaper-fxfolders.ini` (`[HiddenFX]` and custom folders) in a cleaner UI.

- Batch-hide/show plugins without renaming them with `#`
- Deduplicate plugin formats (prefers `CLAP > VST3 > VST2 > AU`)
- Auto-categorize visible plugins into folders (`EQ`, `Dynamics`, `Reverb`, `Delay`, etc.)
- Clean up stale/dead entries (e.g. old paths from another OS)
- Create per-project **Toolboxes** (remembered per `.RPP` project)
- Double-click any plugin in the list to add it straight to the selected track
- Undo stack (`Cmd/Ctrl+Z`) and automatic `.bak` backup before saving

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

## Requirements
- **REAPER 7+**
- **ReaImGui** (`ReaImGui: ReaScript binding for Dear ImGui` via ReaPack — if missing, the script prompts ReaPack to open the install page)

---

*Note: Built with AI assistance. If that's not your thing, feel free to skip it.*
