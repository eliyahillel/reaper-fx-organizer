# REAPER FX Organizer & FX Sidebar

A clean ReaImGui suite for organizing REAPER's native `reaper-fxfolders.ini` (`[HiddenFX]` and custom folders) and browsing/inserting FX from a dockable daily mixing sidebar.

## Features

### FX Organizer
- **Hide / Show plugins:** Click any plugin's status dot or select multiple plugins (`Shift`/`Cmd`/`Ctrl`) and press `H` to batch-hide or unhide them.
- **Native vs x86 / x86_64 Filter:** Spot bridged `x86`/`x86_64` plugins at a glance in the `Arch` column and filter `All | Native | x86`.
- **Format deduplication:** Automatically hides duplicate formats while keeping your preferred priority (`CLAP > VST3 > VST2 > AU`).
- **Auto-categorization:** Sorts visible plugins into category folders (`EQ`, `Dynamics`, `Reverb`, `Delay`, `Modulation`, `Instruments`, etc.).
- **Project Toolboxes:** Create custom plugin sets (e.g. `Live Mix`, `Podcast`) and switch between them. The active Toolbox is remembered per `.RPP` project.
- **Quick FX adding & Safe editing:** Double-click (or press `Enter`) to add to selected track(s), full Undo (`Cmd/Ctrl+Z`), and automatic `.bak` backup before saving.

### FX Sidebar
- **Dockable List & Thumbnail Gallery:** Switch between compact List view (with hover screenshot preview) and Thumbnail Gallery view (accordion folder expansion).
- **Drag & Drop + Quick Routing:** Drag plugins straight onto tracks or items (`Alt` for Take FX), or insert on a new track / FX send bus.
- **Track FX & Track Info Drawer:** Multi-track selection banner, toggle/float/delete/drag Track FX, track icon, stereo peak meter, and SWS custom colors.
- **Saved Presets (`.RfxChain`):** Right-click any plugin in Track FX → `Save as Preset (.RfxChain)...` to pin loaded instruments/FX (e.g., Kontakt patches) as standalone items in the sidebar.
- **Built-in Thumbnail Capture & Auto-Start:** Capture plugin screenshots (Auto or Manual) and optionally run FX Sidebar automatically on REAPER startup.

## Installation

### Option 1: ReaPack (Recommended — automatic updates)
1. In REAPER: **Extensions → ReaPack → Import repositories...**
2. Paste:
   ```text
   https://raw.githubusercontent.com/eliyahillel/reaper-fx-organizer/main/index.xml
   ```
3. Open **Extensions → ReaPack → Browse packages...**, search for **FX Organizer** and **FX Sidebar**, and install them (along with **ReaImGui** and optionally **js_ReaScriptAPI**).

### Option 2: `.ReaperPkg` (REAPER 7.86+)
1. Download `.ReaperPkg` from [Releases](https://github.com/eliyahillel/reaper-fx-organizer/releases).
2. Drag and drop it onto REAPER.

## Notes & Requirements

- Requires **REAPER 7+** and **ReaImGui** (`ReaImGui: ReaScript binding for Dear ImGui` via ReaPack).
- **js_ReaScriptAPI** (via ReaPack) is recommended for **FX Sidebar** thumbnail capture and drag-and-drop onto tracks/items.
- After saving changes in **FX Organizer**, click **Save & Restart** (or restart REAPER) so REAPER's native FX Browser reloads `reaper-fxfolders.ini`.

---

*(Built with AI assistance. If that's not your thing, feel free to skip it.)*
