-- @description REAPER FX Sidebar
-- @author Eliyah
-- @version 1.2.0
-- @about
--   Clean, narrow, dockable left-sidebar FX & Instrument browser for REAPER.
--   Features List & Thumbnail Gallery views, non-blocking thumbnail capture,
--   custom artwork assignment, synced [HiddenFX] / folders / per-project Toolboxes,
--   and a tabbed Track FX + Track Info panel.
-- @changelog
--   v1.2.0 - Multi-track selection banner, gallery accordion mode, vector refresh icon,
--            REAPER startup auto-run prompt, and Track FX .RfxChain preset saving/browser.
--   v1.1.0 - Added Gallery Mode with plugin thumbnails, auto-capture (via js_ReaScriptAPI),
--            custom image picker, and collapsible tabbed Track FX / Track Info panel.
--   v1.0.0 - Initial release.

local function ensure_reaim_gui()
  if reaper.ImGui_GetBuiltinPath and reaper.ImGui_CreateContext then
    return true
  end
  if reaper.APIExists("ReaPack_BrowsePackages") then
    local ans = reaper.MB(
      "FX Sidebar requires the ReaImGui extension.\n\nOpen ReaPack now to install 'ReaImGui: ReaScript binding for Dear ImGui'?",
      "FX Sidebar -- Missing Dependency",
      4
    )
    if ans == 6 then
      reaper.ReaPack_BrowsePackages("ReaImGui: ReaScript binding for Dear ImGui")
    end
  else
    reaper.MB(
      "FX Sidebar requires ReaImGui (and ReaPack to install it).\n\nInstall ReaPack from https://reapack.com first.",
      "FX Sidebar -- Missing Dependency",
      0
    )
  end
  return false
end

if not ensure_reaim_gui() then return end
if reaper.set_action_options then reaper.set_action_options(3) end -- 1=auto-terminate + 2=relaunch

package.path = reaper.ImGui_GetBuiltinPath() .. "/?.lua"
local ImGui = require "imgui" "0.9"
local ctx

local OS = reaper.GetOS()
local IS_MAC = OS:find("OSX") ~= nil or OS:find("macOS") ~= nil
local IS_WIN = OS:find("Win") ~= nil
local SEP = IS_WIN and "\\" or "/"

local RESOURCE_PATH = reaper.GetResourcePath()
local FXFOLDERS_PATH = RESOURCE_PATH .. SEP .. "reaper-fxfolders.ini"
local TOOLBOXES_PATH = RESOURCE_PATH .. SEP .. "reaper-fxorganizer-toolboxes.ini"
local META_PATH = RESOURCE_PATH .. SEP .. "reaper-fxsidebar-meta.ini"
local REAPER_INI_PATH = RESOURCE_PATH .. SEP .. "reaper.ini"
local TRACK_ICONS_DIR = RESOURCE_PATH .. SEP .. "Data" .. SEP .. "track_icons"
local THUMB_DIR = RESOURCE_PATH .. SEP .. "Data" .. SEP .. "FXSidebar_Thumbnails"
local FXCHAINS_DIR = RESOURCE_PATH .. SEP .. "FXChains"
local PRESETS_DIR_NAME = "FXSidebar_Presets"
local PRESETS_DIR = FXCHAINS_DIR .. SEP .. PRESETS_DIR_NAME
local STARTUP_PATH = RESOURCE_PATH .. SEP .. "Scripts" .. SEP .. "__startup.lua"
local AUTOSTART_TAG_START = "-- [FX Sidebar Auto-Start]"
local AUTOSTART_TAG_END   = "-- [/FX Sidebar Auto-Start]"
local TK_CUSTOM_DIR = RESOURCE_PATH .. SEP .. "Scripts" .. SEP .. "TK Scripts" .. SEP .. "FX" .. SEP .. "CustomImages"
local TK_SCREEN_DIR = RESOURCE_PATH .. SEP .. "Scripts" .. SEP .. "TK Scripts" .. SEP .. "FX" .. SEP .. "Screenshots"
local SELF_PATH = debug.getinfo(1, "S").source:sub(2)
local SCRIPT_DIR = SELF_PATH:match("^(.*[/\\])") or (RESOURCE_PATH .. SEP .. "Scripts" .. SEP)

reaper.RecursiveCreateDirectory(THUMB_DIR, 0)

local FORMAT_PRIORITY = {
  CLAP  = 1,
  VST3  = 2,
  VST2  = 3,
  AU    = 4,
  JSFX  = 5,
  LV2   = 6,
  OTHER = 9,
}

-- DaVinci Resolve Studio Graphite Palette
local C = {
  bg_app        = 0x1A1A1EFF,
  bg_surface    = 0x212126FF,
  bg_elevated   = 0x28282FFF,
  bg_input      = 0x141418FF,
  bg_hover      = 0x31313AFF,
  bg_active     = 0x3A3A45FF,
  border        = 0x2E2E36FF,
  hairline      = 0xFFFFFF0D,

  text_primary  = 0xE2E2E8FF,
  text_secondary= 0x9C9CA8FF,
  text_muted    = 0x6A6A76FF,

  accent        = 0xD94B4BFF,
  accent_soft   = 0xD94B4B28,
  accent_hov    = 0xD94B4B3C,
  accent_text   = 0xF59E9EFF,

  green         = 0x34D399FF,
  green_soft    = 0x34D39926,
  red           = 0xEF5A5AFF,
  red_soft      = 0xEF5A5A2C,
  gold          = 0xF5B942FF,
  gold_soft     = 0xF5B9422C,

  dot = {
    CLAP  = 0x2DD4BFFF,
    VST3  = 0x60A5FAFF,
    VST2  = 0x94A3B8FF,
    AU    = 0xFBBF24FF,
    JSFX  = 0xC084FCFF,
    LV2   = 0xA3E635FF,
    CHAIN = 0xF472B6FF,
    OTHER = 0x6B7280FF,
  },

  card_tint = {
    CLAP  = 0x14B8A61E,
    VST3  = 0x3B82F61E,
    VST2  = 0x64748B1A,
    AU    = 0xF59E0B1E,
    JSFX  = 0xA855F71E,
    LV2   = 0x84CC161E,
    CHAIN = 0xEC48991E,
    OTHER = 0x6B72801A,
  },

  badge_border = {
    CLAP  = 0x2DD4BF4D,
    VST3  = 0x60A5FA4D,
    VST2  = 0x94A3B844,
    AU    = 0xFBBF244D,
    JSFX  = 0xC084FC4D,
    LV2   = 0xA3E6354D,
    CHAIN = 0xF472B64D,
    OTHER = 0x6B728044,
  },
}

--------------------------------------------------------------------------------
-- Parsing & Helpers
--------------------------------------------------------------------------------
local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function safe_filename(name)
  return (name:gsub("[^%w%-%_%.]+", "_"):gsub("^_+", ""):gsub("_+$", ""))
end

local function make_monogram(name)
  local words = {}
  for w in name:gmatch("[%w]+") do
    words[#words + 1] = w
  end
  if #words >= 2 then
    return (words[1]:sub(1, 1) .. words[2]:sub(1, 1)):upper()
  elseif #words == 1 then
    return words[1]:sub(1, 2):upper()
  end
  return "FX"
end

local function parse_fx_entry(raw_name, ident)
  local fmt = "OTHER"
  local is_inst = false
  local rest = raw_name

  local prefix, body = raw_name:match("^([%w]+):%s*(.+)$")
  if prefix then
    rest = body
    if prefix == "CLAP" or prefix == "CLAPi" then
      fmt = "CLAP"; is_inst = (prefix == "CLAPi")
    elseif prefix == "VST3" or prefix == "VST3i" then
      fmt = "VST3"; is_inst = (prefix == "VST3i")
    elseif prefix == "VST" or prefix == "VSTi" then
      fmt = "VST2"; is_inst = (prefix == "VSTi")
    elseif prefix == "AU" or prefix == "AUi" then
      fmt = "AU"; is_inst = (prefix == "AUi")
    elseif prefix == "JS" then
      fmt = "JSFX"
      if ident:lower():find("inst/") or raw_name:lower():find("synth") or raw_name:lower():find("organ") or raw_name:lower():find("piano") or raw_name:lower():find("drum") then
        is_inst = true
      end
    elseif prefix == "LV2" or prefix == "LV2i" then
      fmt = "LV2"; is_inst = (prefix == "LV2i")
    end
  end

  local stripped = rest
  stripped = stripped:gsub("%s*%([%d%-%>]+ch%)", "")
  stripped = stripped:gsub("%s*%(%d+%s+out%)", "")
  stripped = stripped:gsub("%s*%(x86_64%)", "")
  stripped = stripped:gsub("%s*%(x86%)", "")
  stripped = stripped:gsub("%s*%(mono%)", "")
  stripped = stripped:gsub("%s*%(stereo%)", "")
  stripped = trim(stripped)

  local clean_name = stripped
  local developer = ""

  local name_part, dev_part = stripped:match("^(.-)%s*%(([^%(%)]+)%)%s*$")
  if name_part and dev_part and #name_part > 0 then
    clean_name = trim(name_part)
    developer = trim(dev_part)
  else
    local n2, d2 = stripped:match("^(.-)%s+by%s+(.+)$")
    if n2 and d2 then
      clean_name = trim(n2)
      developer = trim(d2)
    end
  end

  if fmt == "AU" and developer == "" then
    local au_dev, au_name = clean_name:match("^([^:]+):%s*(.+)$")
    if au_dev and au_name then
      developer = trim(au_dev)
      clean_name = trim(au_name)
    end
  end

  if fmt == "OTHER" and (raw_name == "Container" or raw_name == "Video processor") then
    developer = "Cockos"
  end

  local safe_id = safe_filename(clean_name)
  if safe_id == "" then safe_id = safe_filename(ident) end

  return {
    raw_name   = raw_name,
    ident      = ident,
    name       = clean_name,
    developer  = developer,
    format     = fmt,
    is_inst    = is_inst,
    safe_key   = safe_id,
    monogram   = make_monogram(clean_name),
    search_str = (clean_name .. " " .. developer .. " " .. fmt .. " " .. raw_name):lower(),
  }
end

local function read_ini_sections(path)
  local sections = {}
  local f = io.open(path, "r")
  if not f then return sections end
  local cur = nil
  for line in f:lines() do
    line = line:gsub("\r$", "")
    local sec = line:match("^%[(.+)%]$")
    if sec then
      cur = sec
      if not sections[cur] then sections[cur] = {} end
    elseif cur then
      local k, v = line:match("^([^=]+)=(.*)$")
      if k then sections[cur][k] = v end
    end
  end
  f:close()
  return sections
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
local state = {
  plugins = {},
  by_ident = {},
  hidden_set = {},
  folders = {},
  fav_set = {},
  recent = {},

  toolboxes = {},
  active_toolbox = nil,

  tab = "all",          -- "all", "fx", "inst", "fav"
  view_mode = (reaper.GetExtState("FXSidebar", "view_mode") == "grid") and "grid" or "list", -- "list" or "grid"
  search = "",
  expanded = {},
  show_drawer = true,
  drawer_tab = "fx",    -- "fx" or "info"
  drawer_height = tonumber(reaper.GetExtState("FXSidebar", "drawer_height")) or nil,
  split_drag = nil,
  last_proj = nil,
  status_msg = "",
  status_timer = 0,

  -- Thumbnail cache & capture state
  thumb_cache = {},
  track_icon_cache = {},
  loads_this_frame = 0,
  cap = nil,
  hover_preview = (reaper.GetExtState("FXSidebar", "hover_preview") ~= "0"),
  hover_item = nil,

  -- Metadata: aliases, smart folders, capture skips, folder colors/icons, SWS colors
  aliases = {},
  smart_folders = {},
  sf_edit = nil,
  cap_skip_set = {},
  crash_recover = nil,
  snap_fx_dlg = nil,
  preset_save_dlg = nil,
  folder_colors = {},
  folder_icons = {},
  sws_colors = {},
  alias_edit = nil,

  -- Compact Stereo Peak Meter & Track Notes state
  meter_tr = nil,
  meter_l = -60.0,
  meter_r = -60.0,
  peak_l = -60.0,
  peak_r = -60.0,
  note_tr = nil,

  -- REAPER startup auto-run state
  autostart_enabled = false,
  autostart_prompt = false,
  note_buf = "",
  note_active = false,
  note_done = false,

  -- Native drag-and-drop state
  drag_plugin = nil,
  drag_track_fx = nil,
  fx_focus_grace = 0,
}

local function set_toast(msg)
  state.status_msg = msg
  state.status_timer = reaper.time_precise() + 3.0
end

local function get_display_name(p)
  local a = state.aliases[p.ident]
  if a and a ~= "" then return a end
  return p.name
end

local function load_meta()
  state.aliases = {}
  state.folder_colors = {}
  state.folder_icons = {}
  state.smart_folders = {}
  state.cap_skip_set = {}
  local secs = read_ini_sections(META_PATH)
  if secs["Aliases"] then
    for k, v in pairs(secs["Aliases"]) do
      if v ~= "" then state.aliases[k] = v end
    end
  end
  if secs["FolderColors"] then
    for k, v in pairs(secs["FolderColors"]) do
      local num = tonumber(v)
      if num then state.folder_colors[k] = num end
    end
  end
  if secs["FolderIcons"] then
    for k, v in pairs(secs["FolderIcons"]) do
      if v ~= "" then state.folder_icons[k] = v end
    end
  end
  if secs["SmartFolders"] then
    local sk = {}
    for k, v in pairs(secs["SmartFolders"]) do
      if k ~= "" and v ~= "" then sk[#sk + 1] = k end
    end
    table.sort(sk, function(a, b) return a:lower() < b:lower() end)
    for _, k in ipairs(sk) do
      state.smart_folders[#state.smart_folders + 1] = { name = k, query = secs["SmartFolders"][k] }
    end
  end
  if secs["CaptureSkip"] then
    for k, v in pairs(secs["CaptureSkip"]) do
      if v == "1" then state.cap_skip_set[k] = true end
    end
  end
end

local function save_meta()
  local out = { "[Aliases]" }
  local ak = {}
  for k in pairs(state.aliases) do ak[#ak + 1] = k end
  table.sort(ak)
  for _, k in ipairs(ak) do
    out[#out + 1] = k .. "=" .. state.aliases[k]
  end
  out[#out + 1] = ""
  out[#out + 1] = "[FolderColors]"
  local ck = {}
  for k in pairs(state.folder_colors) do ck[#ck + 1] = k end
  table.sort(ck)
  for _, k in ipairs(ck) do
    out[#out + 1] = string.format("%s=0x%08X", k, state.folder_colors[k])
  end
  out[#out + 1] = ""
  out[#out + 1] = "[FolderIcons]"
  local ik = {}
  for k in pairs(state.folder_icons) do ik[#ik + 1] = k end
  table.sort(ik)
  for _, k in ipairs(ik) do
    out[#out + 1] = k .. "=" .. state.folder_icons[k]
  end
  out[#out + 1] = ""
  out[#out + 1] = "[SmartFolders]"
  for _, sf in ipairs(state.smart_folders) do
    if sf.name ~= "" and sf.query ~= "" then
      out[#out + 1] = sf.name .. "=" .. sf.query
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = "[CaptureSkip]"
  local csk = {}
  for k in pairs(state.cap_skip_set) do csk[#csk + 1] = k end
  table.sort(csk)
  for _, k in ipairs(csk) do
    out[#out + 1] = k .. "=1"
  end
  out[#out + 1] = ""
  local f = io.open(META_PATH, "wb")
  if f then
    f:write(table.concat(out, "\n"))
    f:close()
  end
end

local function load_sws_colors()
  state.sws_colors = {}
  local f = io.open(REAPER_INI_PATH, "r")
  if f then
    for line in f:lines() do
      local hex = line:match("^custcolors=([0-9A-Fa-f]+)")
      if hex then
        for idx = 1, math.min(16, math.floor(#hex / 8)) do
          local chunk = hex:sub((idx - 1) * 8 + 1, idx * 8)
          local r = tonumber(chunk:sub(1, 2), 16) or 0
          local g = tonumber(chunk:sub(3, 4), 16) or 0
          local b = tonumber(chunk:sub(5, 6), 16) or 0
          if r > 0 or g > 0 or b > 0 then
            state.sws_colors[#state.sws_colors + 1] = {
              r = r, g = g, b = b,
              rgba = (r << 24) | (g << 16) | (b << 8) | 0xFF,
            }
          end
        end
        break
      end
    end
    f:close()
  end
  if #state.sws_colors == 0 then
    local defaults = {
      { 0xF9, 0x41, 0x44 }, { 0xF3, 0x72, 0x2C }, { 0xF8, 0x96, 0x1E },
      { 0xF9, 0xC7, 0x4F }, { 0x90, 0xBE, 0x6D }, { 0x43, 0xAA, 0x8B },
      { 0x4D, 0x90, 0x8E }, { 0x57, 0x75, 0x90 }, { 0x27, 0x7D, 0xA1 },
      { 0x9B, 0x5D, 0xE5 },
    }
    for _, c in ipairs(defaults) do
      state.sws_colors[#state.sws_colors + 1] = {
        r = c[1], g = c[2], b = c[3],
        rgba = (c[1] << 24) | (c[2] << 16) | (c[3] << 8) | 0xFF,
      }
    end
  end
end

local function apply_sws_track_color(r, g, b)
  local cnt = reaper.CountSelectedTracks(0)
  if cnt == 0 then return end
  reaper.Undo_BeginBlock()
  for i = 0, cnt - 1 do
    local t = reaper.GetSelectedTrack(0, i)
    if r == nil then
      reaper.SetMediaTrackInfo_Value(t, "I_CUSTOMCOLOR", 0)
    else
      reaper.SetTrackColor(t, reaper.ColorToNative(r, g, b) | 0x1000000)
    end
  end
  reaper.Undo_EndBlock(r == nil and "Clear Track Color" or "Set Track Color", -1)
end

local function resolve_track_icon_path(icon_str)
  if not icon_str or icon_str == "" then return nil end
  if reaper.file_exists(icon_str) then return icon_str end
  local p2 = TRACK_ICONS_DIR .. SEP .. icon_str
  if reaper.file_exists(p2) then return p2 end
  return nil
end

local function get_track_icon_entry(icon_path)
  if not icon_path then return nil end
  local cached = state.track_icon_cache[icon_path]
  if cached ~= nil then return cached end
  local ok, img = pcall(ImGui.CreateImage, icon_path)
  if ok and img then
    local aok = pcall(ImGui.Attach, ctx, img)
    if aok then
      local w, h = ImGui.Image_GetSize(img)
      local e = { img = img, w = w or 0, h = h or 0 }
      state.track_icon_cache[icon_path] = e
      return e
    end
  end
  state.track_icon_cache[icon_path] = false
  return false
end

local function choose_track_icon()
  local cnt = reaper.CountSelectedTracks(0)
  if cnt == 0 then return end
  local ok, path = reaper.GetUserFileNameForRead(TRACK_ICONS_DIR .. SEP, "Choose Track Icon", ".png;.jpg;.ico")
  if not ok or not path or path == "" then return end
  reaper.Undo_BeginBlock()
  for i = 0, cnt - 1 do
    reaper.GetSetMediaTrackInfo_String(reaper.GetSelectedTrack(0, i), "P_ICON", path, true)
  end
  reaper.Undo_EndBlock("Set Track Icon", -1)
end

local function clear_track_icon()
  local cnt = reaper.CountSelectedTracks(0)
  if cnt == 0 then return end
  reaper.Undo_BeginBlock()
  for i = 0, cnt - 1 do
    reaper.GetSetMediaTrackInfo_String(reaper.GetSelectedTrack(0, i), "P_ICON", "", true)
  end
  reaper.Undo_EndBlock("Clear Track Icon", -1)
end

local function get_toolbox_by_name(name)
  if not name then return nil end
  for _, tb in ipairs(state.toolboxes) do
    if tb.name == name then return tb end
  end
  return nil
end

local function plugin_in_toolbox(p, tb)
  if not tb then return true end
  if tb.item_set[p.ident] then return true end
  for _, fld in ipairs(state.folders) do
    if tb.folder_set[fld.name] and fld.item_set[p.ident] then
      return true
    end
  end
  return false
end

local function load_toolboxes()
  state.toolboxes = {}
  local sections = read_ini_sections(TOOLBOXES_PATH)
  local meta = sections["Toolboxes"]
  if meta then
    local cnt = tonumber(meta["Count"]) or 0
    for i = 0, cnt - 1 do
      local name = meta["Name" .. i]
      if name and name ~= "" then
        local sec = sections["Toolbox" .. i] or {}
        local folder_set, item_set = {}, {}
        for j = 0, (tonumber(sec["FolderCount"]) or 0) - 1 do
          local fn = sec["Folder" .. j]
          if fn then folder_set[fn] = true end
        end
        for j = 0, (tonumber(sec["ItemCount"]) or 0) - 1 do
          local id = sec["Item" .. j]
          if id then item_set[id] = true end
        end
        state.toolboxes[#state.toolboxes + 1] = {
          name = name,
          folder_set = folder_set,
          item_set = item_set,
        }
      end
    end
  end

  local ok, proj_tb = reaper.GetProjExtState(0, "FXOrganizer", "toolbox")
  if ok > 0 and proj_tb ~= "" and get_toolbox_by_name(proj_tb) then
    state.active_toolbox = proj_tb
  else
    state.active_toolbox = nil
  end
end

local function load_library()
  state.plugins = {}
  state.by_ident = {}
  state.hidden_set = {}
  state.folders = {}
  state.fav_set = {}
  state.thumb_cache = {}

  local sections = read_ini_sections(FXFOLDERS_PATH)
  local hsec = sections["HiddenFX"] or {}
  for j = 0, (tonumber(hsec["Nb"]) or 0) - 1 do
    local it = hsec["Item" .. j]
    if it then state.hidden_set[it] = true end
  end

  local i = 0
  while true do
    local ok, name, ident = reaper.EnumInstalledFX(i)
    if not ok then break end
    if name and ident and not state.hidden_set[ident] and not state.by_ident[ident] then
      local p = parse_fx_entry(name, ident)
      state.plugins[#state.plugins + 1] = p
      state.by_ident[ident] = p
    end
    i = i + 1
  end

  table.sort(state.plugins, function(a, b)
    local al, bl = a.name:lower(), b.name:lower()
    if al ~= bl then return al < bl end
    return (FORMAT_PRIORITY[a.format] or 9) < (FORMAT_PRIORITY[b.format] or 9)
  end)

  local fmeta = sections["Folders"] or {}
  for idx = 0, (tonumber(fmeta["NbFolders"]) or 0) - 1 do
    local id = tonumber(fmeta["Id" .. idx]) or idx
    local fname = fmeta["Name" .. idx] or ("Folder " .. idx)
    local fsec = sections["Folder" .. id] or {}
    local list, set = {}, {}
    for j = 0, (tonumber(fsec["Nb"]) or 0) - 1 do
      local it = fsec["Item" .. j]
      local p = it and state.by_ident[it]
      if p and not set[it] then
        set[it] = true
        list[#list + 1] = p
        if fname:lower() == "favorites" then
          state.fav_set[it] = true
        end
      end
    end
    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    if #list > 0 then
      state.folders[#state.folders + 1] = {
        name = fname,
        items = list,
        item_set = set,
      }
      if state.expanded[fname] == nil and fname:lower() == "favorites" then
        state.expanded[fname] = true
      end
    end
  end

  -- Load saved FXSidebar preset chains (.RfxChain) as individual browser items
  do
    local chain_list, chain_set = {}, {}
    local idx = 0
    while true do
      local fn = reaper.EnumerateFiles(PRESETS_DIR, idx)
      if not fn then break end
      if fn:lower():match("%.rfxchain$") then
        local full_path = PRESETS_DIR .. SEP .. fn
        local rel_path = PRESETS_DIR_NAME .. "/" .. fn
        local disp_name = fn:gsub("%.[Rr][Ff][Xx][Cc][Hh][Aa][Ii][Nn]$", "")
        local is_inst = false
        local cf = io.open(full_path, "r")
        if cf then
          local head = cf:read(2048) or ""
          cf:close()
          if head:find("VST3i:") or head:find("VSTi:") or head:find("AUi:") or head:find("CLAPi:") or head:find("LV2i:") then
            is_inst = true
          end
        end
        local ident = "FXCHAIN:" .. fn
        local p = {
          raw_name   = rel_path,
          ident      = ident,
          name       = disp_name,
          developer  = "Saved Preset",
          format     = "CHAIN",
          fmt_label  = "CHAIN",
          monogram   = "CH",
          is_inst    = is_inst,
          is_chain   = true,
          chain_path = full_path,
          search_str = (disp_name .. " saved preset chain " .. (is_inst and "instrument" or "fx")):lower(),
        }
        if not state.by_ident[ident] then
          state.plugins[#state.plugins + 1] = p
          state.by_ident[ident] = p
        end
        if not chain_set[ident] then
          chain_set[ident] = true
          chain_list[#chain_list + 1] = p
        end
      end
      idx = idx + 1
    end
    if #chain_list > 0 then
      table.sort(chain_list, function(a, b) return a.name:lower() < b.name:lower() end)
      state.folders[#state.folders + 1] = {
        name = "Saved Presets",
        items = chain_list,
        item_set = chain_set,
      }
    end
  end

  load_toolboxes()
  load_meta()
  load_sws_colors()

  local pending = reaper.GetExtState("FXSidebar", "cap_pending")
  if pending and pending ~= "" then
    reaper.DeleteExtState("FXSidebar", "cap_pending", true)
    local mp = state.by_ident[pending]
    state.crash_recover = {
      ident = pending,
      name = (mp and mp.name) or pending,
      open_req = true,
    }
  end
end

--------------------------------------------------------------------------------
-- Thumbnails: Lookup, Safe Throttled Cache, Custom Image, & Auto-Capture
--------------------------------------------------------------------------------
local function find_thumbnail_path(p)
  local exts = { ".png", ".jpg", ".jpeg" }
  local dirs = { THUMB_DIR, TK_CUSTOM_DIR, TK_SCREEN_DIR }
  local keys = { p.safe_key, safe_filename(p.raw_name), p.name }

  for _, dir in ipairs(dirs) do
    for _, key in ipairs(keys) do
      if key ~= "" then
        for _, ext in ipairs(exts) do
          local fp = dir .. SEP .. key .. ext
          if reaper.file_exists(fp) then
            return fp
          end
        end
      end
    end
  end
  return nil
end

local function invalidate_thumb(p)
  state.thumb_cache[p.safe_key] = nil
end

local function get_thumb_entry(ctx, p)
  local cached = state.thumb_cache[p.safe_key]
  if cached ~= nil then
    return cached
  end

  -- Throttle new image creation per frame to avoid ReaImGui short-lived resource errors
  if state.loads_this_frame >= 4 then
    return nil
  end
  state.loads_this_frame = state.loads_this_frame + 1

  local path = find_thumbnail_path(p)
  if not path then
    local empty = { img = false, w = 0, h = 0, path = nil }
    state.thumb_cache[p.safe_key] = empty
    return empty
  end

  local ok, img = pcall(ImGui.CreateImage, path)
  if ok and img then
    local attach_ok = pcall(ImGui.Attach, ctx, img)
    if attach_ok then
      local w, h = ImGui.Image_GetSize(img)
      local entry = { img = img, w = w or 0, h = h or 0, path = path }
      state.thumb_cache[p.safe_key] = entry
      return entry
    end
  end

  local empty = { img = false, w = 0, h = 0, path = nil }
  state.thumb_cache[p.safe_key] = empty
  return empty
end

local function set_custom_image(p)
  local ok, src = reaper.GetUserFileNameForRead("", "Choose Thumbnail Image for " .. p.name, ".png;.jpg;.jpeg")
  if not ok or not src or src == "" then return end

  local ext = (src:match("%.([^%.]+)$") or "png"):lower()
  if ext ~= "png" and ext ~= "jpg" and ext ~= "jpeg" then
    set_toast("Unsupported format (use PNG or JPG)")
    return
  end

  local dst = THUMB_DIR .. SEP .. p.safe_key .. "." .. ext
  local rf = io.open(src, "rb")
  if not rf then
    set_toast("Could not read selected image")
    return
  end
  local data = rf:read("*a")
  rf:close()

  -- Remove any existing extension for this plugin in THUMB_DIR
  for _, e in ipairs({ ".png", ".jpg", ".jpeg" }) do
    os.remove(THUMB_DIR .. SEP .. p.safe_key .. e)
  end

  local wf = io.open(dst, "wb")
  if not wf then
    set_toast("Could not save thumbnail")
    return
  end
  wf:write(data)
  wf:close()

  invalidate_thumb(p)
  set_toast("Saved thumbnail: " .. p.name)
end

local function remove_thumbnail(p)
  local removed = false
  for _, e in ipairs({ ".png", ".jpg", ".jpeg" }) do
    local fp = THUMB_DIR .. SEP .. p.safe_key .. e
    if reaper.file_exists(fp) then
      os.remove(fp)
      removed = true
    end
  end
  invalidate_thumb(p)
  if removed then
    set_toast("Removed thumbnail: " .. p.name)
  else
    set_toast("Built-in TK image cannot be deleted here")
  end
end

local function ensure_js_api_for_capture()
  if reaper.JS_LICE_CreateBitmap and reaper.JS_Window_GetClientRect and reaper.JS_GDI_GetClientDC and reaper.JS_GDI_Blit then
    return true
  end
  if reaper.APIExists("ReaPack_BrowsePackages") then
    local ans = reaper.MB(
      "Auto-capturing plugin UI screenshots requires the 'js_ReaScriptAPI' extension.\n\n(Tip: You can also assign thumbnails manually via Right-Click -> Set Custom Image...)\n\nOpen ReaPack now to install js_ReaScriptAPI?",
      "FX Sidebar -- Optional Extension",
      4
    )
    if ans == 6 then
      reaper.ReaPack_BrowsePackages("js_ReaScriptAPI")
    end
  else
    reaper.MB(
      "Auto-capturing plugin UI screenshots requires 'js_ReaScriptAPI' (available via ReaPack).\n\nYou can still assign thumbnails via Right-Click -> Set Custom Image...",
      "FX Sidebar -- Optional Extension",
      0
    )
  end
  return false
end

local function queue_capture(list, manual)
  if not list or #list == 0 then
    set_toast("No missing thumbnails to capture")
    return
  end
  if not ensure_js_api_for_capture() then return end
  if state.cap then
    set_toast("Capture already in progress")
    return
  end

  local filtered = list
  if not manual and #list > 1 then
    filtered = {}
    for _, p in ipairs(list) do
      if not state.cap_skip_set[p.ident] then
        filtered[#filtered + 1] = p
      end
    end
    if #filtered == 0 then
      set_toast("All remaining items are marked skip")
      return
    end
  end

  state.cap = {
    queue = filtered,
    idx = 1,
    saved = 0,
    failed = 0,
    manual = (manual == true),
    from_track = false,
    phase = "open", -- "open" -> "wait" / "manual_wait" -> "snap"
    wait_until = 0,
    retries = 0,
    tr = nil,
    fx_idx = -1,
    was_open = false,
  }
end

local function queue_track_capture(items, manual)
  if not items or #items == 0 then
    set_toast("No track FX selected to snapshot")
    return
  end
  if not ensure_js_api_for_capture() then return end
  if state.cap then
    set_toast("Capture already in progress")
    return
  end

  state.cap = {
    queue = items,
    idx = 1,
    saved = 0,
    failed = 0,
    manual = (manual == true),
    from_track = true,
    phase = "open",
    wait_until = 0,
    retries = 0,
    tr = nil,
    fx_idx = -1,
    was_open = false,
  }
end

local function cleanup_capture_track()
  reaper.DeleteExtState("FXSidebar", "cap_pending", true)
  if state.cap and state.cap.tr and reaper.ValidatePtr(state.cap.tr, "MediaTrack*") then
    if state.cap.from_track then
      if state.cap.fx_idx >= 0 and not state.cap.was_open then
        reaper.TrackFX_Show(state.cap.tr, state.cap.fx_idx, 2)
      end
    else
      if state.cap.fx_idx >= 0 then
        reaper.TrackFX_Show(state.cap.tr, state.cap.fx_idx, 2)
      end
      reaper.DeleteTrack(state.cap.tr)
    end
  end
  if state.cap then
    state.cap.tr = nil
    state.cap.fx_idx = -1
    state.cap.was_open = false
  end
end

local function cancel_capture()
  if not state.cap then return end
  local saved = state.cap.saved or 0
  cleanup_capture_track()
  state.cap = nil
  set_toast(saved > 0 and string.format("Capture cancelled (%d saved)", saved) or "Capture cancelled")
end

local function skip_capture()
  if not state.cap then return end
  cleanup_capture_track()
  state.cap.idx = state.cap.idx + 1
  state.cap.phase = "open"
end

local function snapshot_top_windows()
  local before = {}
  if not reaper.JS_Window_ListAllTop or not reaper.JS_Window_HandleFromAddress then return before end
  local _, tops = reaper.JS_Window_ListAllTop()
  for addr in tostring(tops or ""):gmatch("[^,]+") do
    local num = tonumber(addr)
    if num then before[num] = true end
  end
  return before
end

local function find_capture_hwnd(tr, fx_idx, p, before_wins)
  local hwnd = reaper.TrackFX_GetFloatingWindow(tr, fx_idx)
  if hwnd then return hwnd end
  if not reaper.JS_Window_ListAllTop or not reaper.JS_Window_HandleFromAddress or not reaper.JS_Window_GetClientRect then
    return nil
  end
  local main = reaper.GetMainHwnd and reaper.GetMainHwnd() or nil
  local core = p.name:lower()
  local _, tops = reaper.JS_Window_ListAllTop()
  local best, sole, cnt = nil, nil, 0
  for addr in tostring(tops or ""):gmatch("[^,]+") do
    local num = tonumber(addr)
    local w = num and reaper.JS_Window_HandleFromAddress(num) or nil
    if w and w ~= main and (not before_wins or not before_wins[num]) then
      local vis = (not reaper.JS_Window_IsVisible) or reaper.JS_Window_IsVisible(w)
      if vis then
        local title = reaper.JS_Window_GetTitle and (reaper.JS_Window_GetTitle(w) or "") or ""
        local ok, l, t, rr, b = reaper.JS_Window_GetClientRect(w)
        local ww = (rr or 0) - (l or 0)
        local hh = IS_MAC and math.abs((t or 0) - (b or 0)) or ((b or 0) - (t or 0))
        if ok and ww >= 64 and hh >= 32 and not title:find("FX Sidebar", 1, true) then
          if core ~= "" and title:lower():find(core, 1, true) then
            best = w
            break
          end
          sole, cnt = w, cnt + 1
        end
      end
    end
  end
  return best or (cnt == 1 and sole) or nil
end

local function trigger_capture_now()
  local cap = state.cap
  if not cap or cap.phase ~= "manual_wait" then return end
  if not cap.tr or not reaper.ValidatePtr(cap.tr, "MediaTrack*") then
    cap.tr = nil
    cap.fx_idx = -1
    cap.idx = cap.idx + 1
    cap.phase = "open"
    return
  end
  local qitem = cap.queue[cap.idx]
  local p = cap.from_track and qitem.plugin or qitem
  local hwnd = p and find_capture_hwnd(cap.tr, cap.fx_idx, p, cap.before_wins) or reaper.TrackFX_GetFloatingWindow(cap.tr, cap.fx_idx)
  if not hwnd then
    reaper.TrackFX_Show(cap.tr, cap.fx_idx, 3)
    hwnd = p and find_capture_hwnd(cap.tr, cap.fx_idx, p, cap.before_wins) or reaper.TrackFX_GetFloatingWindow(cap.tr, cap.fx_idx)
  end
  if hwnd and reaper.JS_Window_SetForeground then
    reaper.JS_Window_SetForeground(hwnd)
  end
  cap.phase = "wait"
  cap.wait_until = reaper.time_precise() + 0.15
end

local function step_capture()
  local cap = state.cap
  if not cap then return end

  if cap.idx > #cap.queue then
    cleanup_capture_track()
    local saved, total, failed = cap.saved, #cap.queue, cap.failed or 0
    state.cap = nil
    if failed > 0 then
      set_toast(string.format("Captured %d/%d (%d skipped/blank)", saved, total, failed))
    else
      set_toast(string.format("Captured %d/%d thumbnails", saved, total))
    end
    return
  end

  local qitem = cap.queue[cap.idx]
  local p = cap.from_track and qitem.plugin or qitem

  if cap.phase == "open" then
    cap.retries = 0
    cap.before_wins = snapshot_top_windows()
    if cap.from_track then
      local tr = qitem.tr
      local fx_idx = qitem.fx_idx
      if not tr or not reaper.ValidatePtr(tr, "MediaTrack*") or fx_idx < 0 then
        cap.failed = (cap.failed or 0) + 1
        cap.idx = cap.idx + 1
        return
      end
      cap.was_open = qitem.was_open
      reaper.SetExtState("FXSidebar", "cap_pending", p.ident, true)
      if not cap.was_open then
        reaper.TrackFX_Show(tr, fx_idx, 3)
      else
        local hw = reaper.TrackFX_GetFloatingWindow(tr, fx_idx)
        if hw and reaper.JS_Window_SetForeground then reaper.JS_Window_SetForeground(hw) end
      end
      cap.tr = tr
      cap.fx_idx = fx_idx
      cap.deadline = reaper.time_precise() + 4.0
      if cap.manual then
        cap.phase = "manual_wait"
      else
        cap.phase = "wait"
        cap.wait_until = reaper.time_precise() + (cap.was_open and 0.25 or 0.65)
      end
    else
      local idx = reaper.CountTracks(0)
      reaper.InsertTrackAtIndex(idx, false)
      local tr = reaper.GetTrack(0, idx)
      reaper.SetMediaTrackInfo_Value(tr, "B_MUTE", 1)
      reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", "__FXSidebar_Capture", true)
      reaper.SetExtState("FXSidebar", "cap_pending", p.ident, true)
      local fx_idx = reaper.TrackFX_AddByName(tr, p.raw_name, false, -1)
      if fx_idx < 0 then fx_idx = reaper.TrackFX_AddByName(tr, p.ident, false, -1) end
      if fx_idx < 0 then
        reaper.DeleteExtState("FXSidebar", "cap_pending", true)
        reaper.DeleteTrack(tr)
        cap.failed = (cap.failed or 0) + 1
        cap.idx = cap.idx + 1
        return
      end
      reaper.TrackFX_Show(tr, fx_idx, 3)
      cap.tr = tr
      cap.fx_idx = fx_idx
      cap.was_open = false
      cap.deadline = reaper.time_precise() + 4.0
      if cap.manual then
        cap.phase = "manual_wait"
      else
        cap.phase = "wait"
        cap.wait_until = reaper.time_precise() + 0.65
      end
    end

  elseif cap.phase == "manual_wait" then
    -- Wait for user to click Capture Now / Skip / Cancel

  elseif cap.phase == "wait" then
    if reaper.time_precise() >= cap.wait_until then
      if not cap.manual and cap.tr and reaper.ValidatePtr(cap.tr, "MediaTrack*") then
        local hwnd = find_capture_hwnd(cap.tr, cap.fx_idx, p, cap.before_wins)
        if not hwnd and reaper.time_precise() < (cap.deadline or 0) then
          cap.wait_until = reaper.time_precise() + 0.25
          return
        end
      end
      cap.phase = "snap"
    end

  elseif cap.phase == "snap" then
    local tr, fx_idx = cap.tr, cap.fx_idx
    local snap_ok = false
    local need_retry = false
    if tr and reaper.ValidatePtr(tr, "MediaTrack*") then
      local hwnd = find_capture_hwnd(tr, fx_idx, p, cap.before_wins)
      if hwnd then
        local ok, left, top, right, bottom = reaper.JS_Window_GetClientRect(hwnd)
        local w = (right or 0) - (left or 0)
        local h = IS_MAC and math.abs((top or 0) - (bottom or 0)) or ((bottom or 0) - (top or 0))
        if ok and w > 20 and h > 20 then
          if reaper.JS_Window_SetForeground then reaper.JS_Window_SetForeground(hwnd) end
          local tmp_path = THUMB_DIR .. SEP .. "__tmp_cap.png"
          local out_path = THUMB_DIR .. SEP .. p.safe_key .. ".png"
          os.remove(tmp_path)
          if IS_MAC then
            local sx, sy = ImGui.PointConvertNative(ctx, left, top, false)
            os.execute(string.format('screencapture -x -R %d,%d,%d,%d -t png "%s"', math.floor(sx), math.floor(sy), math.floor(w), math.floor(h), tmp_path))
          else
            local bmp = reaper.JS_LICE_CreateBitmap(true, w, h)
            if bmp then
              local dest_dc = reaper.JS_LICE_GetDC(bmp)
              local src_dc = reaper.JS_GDI_GetClientDC(hwnd)
              if dest_dc and src_dc then
                reaper.JS_GDI_Blit(dest_dc, 0, 0, src_dc, 0, 0, w, h)
                reaper.JS_LICE_WritePNG(tmp_path, bmp, false)
              end
              if src_dc then reaper.JS_GDI_ReleaseDC(hwnd, src_dc) end
              reaper.JS_LICE_DestroyBitmap(bmp)
            end
          end
          local vf = io.open(tmp_path, "rb")
          if vf then
            local sz = vf:seek("end")
            vf:close()
            if sz and sz > 600 then
              for _, e in ipairs({ ".png", ".jpg", ".jpeg" }) do
                os.remove(THUMB_DIR .. SEP .. p.safe_key .. e)
              end
              os.rename(tmp_path, out_path)
              cap.saved = cap.saved + 1
              invalidate_thumb(p)
              snap_ok = true
            else
              os.remove(tmp_path)
              if not cap.manual and (cap.retries or 0) < 1 then
                need_retry = true
              end
            end
          end
        end
      end
      if need_retry then
        cap.retries = (cap.retries or 0) + 1
        cap.phase = "wait"
        cap.wait_until = reaper.time_precise() + 0.6
        return
      end
      if cap.from_track then
        if not cap.was_open then
          reaper.TrackFX_Show(tr, fx_idx, 2)
        end
      else
        reaper.TrackFX_Show(tr, fx_idx, 2)
        reaper.DeleteTrack(tr)
      end
    end
    reaper.DeleteExtState("FXSidebar", "cap_pending", true)
    if not snap_ok then
      cap.failed = (cap.failed or 0) + 1
    end
    cap.tr = nil
    cap.fx_idx = -1
    cap.was_open = false
    cap.before_wins = nil
    cap.idx = cap.idx + 1
    cap.phase = "open"
    if not snap_ok and #cap.queue == 1 then
      state.cap = nil
      set_toast(IS_MAC and "Capture failed / blank (check Screen Recording permission)" or "Capture failed or blank")
    end
  end
end

local function open_snapshot_fx_dialog()
  local tr = reaper.GetSelectedTrack(0, 0)
  if not tr then
    set_toast("Select a track first")
    return
  end
  local cnt = reaper.TrackFX_GetCount(tr)
  if cnt == 0 then
    set_toast("No FX on selected track")
    return
  end
  local items = {}
  local any_missing = false
  for i = 0, cnt - 1 do
    local _, raw = reaper.TrackFX_GetFXName(tr, i)
    local clean = raw:gsub("^[^:]+:%s*", ""):gsub("%s*%([^%(%)]+%)%s*$", "")
    local found_p = nil
    for _, pl in ipairs(state.plugins) do
      if pl.raw_name == raw or pl.name:lower() == clean:lower() then
        found_p = pl
        break
      end
    end
    if not found_p then
      found_p = {
        raw_name = raw,
        ident = raw,
        name = clean ~= "" and clean or raw,
        developer = "",
        format = "OTHER",
        safe_key = safe_filename(clean ~= "" and clean or raw),
      }
    end
    local has_img = find_thumbnail_path(found_p) ~= nil
    if not has_img then any_missing = true end
    items[#items + 1] = {
      plugin = found_p,
      tr = tr,
      fx_idx = i,
      was_open = reaper.TrackFX_GetOpen(tr, i),
      has_img = has_img,
      checked = not has_img,
    }
  end
  if not any_missing then
    for _, it in ipairs(items) do it.checked = true end
  end
  state.snap_fx_dlg = { tr = tr, items = items, open_req = true }
end

--------------------------------------------------------------------------------
-- REAPER Track & FX Actions
--------------------------------------------------------------------------------
local function record_recent(ident)
  for i = #state.recent, 1, -1 do
    if state.recent[i] == ident then table.remove(state.recent, i) end
  end
  table.insert(state.recent, 1, ident)
  if #state.recent > 12 then table.remove(state.recent) end
end

local function insert_on_new_track(p)
  local sel = reaper.GetSelectedTrack(0, 0)
  local idx = sel and math.floor(reaper.GetMediaTrackInfo_Value(sel, "IP_TRACKNUMBER")) or reaper.CountTracks(0)
  reaper.Undo_BeginBlock()
  reaper.InsertTrackAtIndex(idx, true)
  local tr = reaper.GetTrack(0, idx)
  reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", p.name, true)
  if p.is_inst then
    reaper.SetMediaTrackInfo_Value(tr, "I_RECINPUT", 6112)
    reaper.SetMediaTrackInfo_Value(tr, "I_RECMON", 1)
    reaper.SetMediaTrackInfo_Value(tr, "I_RECARM", 1)
  end
  local fx_idx = reaper.TrackFX_AddByName(tr, p.raw_name, false, -1)
  if fx_idx < 0 then fx_idx = reaper.TrackFX_AddByName(tr, p.ident, false, -1) end
  if fx_idx >= 0 then
    reaper.TrackFX_Show(tr, fx_idx, 3)
    state.fx_focus_grace = reaper.time_precise() + 0.45
  end
  reaper.SetOnlyTrackSelected(tr)
  reaper.Undo_EndBlock("New track: " .. p.name, -1)
  record_recent(p.ident)
  set_toast("New track: " .. p.name)
end

local function add_fx_to_selected(p)
  local cnt = reaper.CountSelectedTracks(0)
  if cnt == 0 then
    insert_on_new_track(p)
    return
  end

  reaper.Undo_BeginBlock()
  local added = 0
  for i = 0, cnt - 1 do
    local tr = reaper.GetSelectedTrack(0, i)
    local fx_idx = reaper.TrackFX_AddByName(tr, p.raw_name, false, -1)
    if fx_idx < 0 then fx_idx = reaper.TrackFX_AddByName(tr, p.ident, false, -1) end
    if fx_idx >= 0 then
      added = added + 1
      if cnt == 1 then
        reaper.TrackFX_Show(tr, fx_idx, 3)
        state.fx_focus_grace = reaper.time_precise() + 0.45
      end
    end
  end
  reaper.Undo_EndBlock("Add FX: " .. p.name, -1)
  if added > 0 then
    record_recent(p.ident)
    set_toast("Added " .. get_display_name(p))
  end
end

local function add_fx_as_send(p)
  local cnt = reaper.CountSelectedTracks(0)
  if cnt == 0 then
    insert_on_new_track(p)
    return
  end

  local src_tracks = {}
  local max_idx = 0
  for i = 0, cnt - 1 do
    local tr = reaper.GetSelectedTrack(0, i)
    if tr then
      src_tracks[#src_tracks + 1] = tr
      local num = math.floor(reaper.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER"))
      if num > max_idx then max_idx = num end
    end
  end
  if #src_tracks == 0 then
    insert_on_new_track(p)
    return
  end

  reaper.Undo_BeginBlock()
  reaper.InsertTrackAtIndex(max_idx, true)
  local send_tr = reaper.GetTrack(0, max_idx)
  reaper.GetSetMediaTrackInfo_String(send_tr, "P_NAME", "FX: " .. get_display_name(p), true)

  local fx_idx = reaper.TrackFX_AddByName(send_tr, p.raw_name, false, -1)
  if fx_idx < 0 then fx_idx = reaper.TrackFX_AddByName(send_tr, p.ident, false, -1) end
  if fx_idx >= 0 then
    reaper.TrackFX_Show(send_tr, fx_idx, 3)
    state.fx_focus_grace = reaper.time_precise() + 0.45
  end

  for _, src in ipairs(src_tracks) do
    if src ~= send_tr then
      reaper.CreateTrackSend(src, send_tr)
    end
  end
  reaper.SetOnlyTrackSelected(send_tr)
  reaper.Undo_EndBlock("Add as Send: " .. p.name, -1)
  record_recent(p.ident)
  set_toast("Added send: " .. get_display_name(p))
end

local function step_selected_track(delta)
  local total = reaper.CountTracks(0)
  if total == 0 then return end
  local cur = reaper.GetSelectedTrack(0, 0)
  local cur_idx = cur and (math.floor(reaper.GetMediaTrackInfo_Value(cur, "IP_TRACKNUMBER")) - 1) or -1
  local nxt = math.max(0, math.min(total - 1, cur_idx + delta))
  local tr = reaper.GetTrack(0, nxt)
  if tr then reaper.SetOnlyTrackSelected(tr) end
end

local function handle_drag_and_drop()
  if not state.drag_plugin and not state.drag_track_fx then return end

  local mx, my = reaper.GetMousePosition()
  local target_tr = reaper.GetTrackFromPoint(mx, my)
  local _, target_take = reaper.GetItemFromPoint(mx, my, true)
  local mods = ImGui.GetKeyMods(ctx)
  local alt = (mods & ImGui.Mod_Alt) ~= 0
  local cmd_or_ctrl = (mods & (ImGui.Mod_Ctrl | ImGui.Mod_Super)) ~= 0
  local inside_sidebar = ImGui.IsWindowHovered(ctx, ImGui.HoveredFlags_RootAndChildWindows)

  local label_name = state.drag_plugin and state.drag_plugin.name or state.drag_track_fx.name
  local action_hint = ""

  if inside_sidebar then
    action_hint = "Drag onto any REAPER track..."
  elseif state.drag_plugin then
    if alt and target_take then
      action_hint = "Drop as Take FX"
    elseif target_tr then
      local num = math.floor(reaper.GetMediaTrackInfo_Value(target_tr, "IP_TRACKNUMBER"))
      local _, tname = reaper.GetSetMediaTrackInfo_String(target_tr, "P_NAME", "", false)
      if tname == "" then tname = "Track " .. num end
      action_hint = string.format("Drop on: %d %s", num, tname)
    else
      action_hint = "Drop to create new track"
    end
  else
    if target_tr and target_tr ~= state.drag_track_fx.tr then
      local num = math.floor(reaper.GetMediaTrackInfo_Value(target_tr, "IP_TRACKNUMBER"))
      local _, tname = reaper.GetSetMediaTrackInfo_String(target_tr, "P_NAME", "", false)
      if tname == "" then tname = "Track " .. num end
      action_hint = string.format("%s to: %d %s", cmd_or_ctrl and "Copy" or "Move", num, tname)
    else
      action_hint = "Drop onto another track to move (Cmd/Ctrl: copy)"
    end
  end

  ImGui.BeginTooltip(ctx)
  ImGui.Text(ctx, label_name)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, inside_sidebar and C.text_muted or C.accent_text)
  ImGui.Text(ctx, action_hint)
  ImGui.PopStyleColor(ctx, 1)
  ImGui.EndTooltip(ctx)

  if not ImGui.IsMouseDown(ctx, 0) then
    if not inside_sidebar then
      if state.drag_plugin then
        local p = state.drag_plugin
        if alt and target_take then
          reaper.Undo_BeginBlock()
          local fx_idx = reaper.TakeFX_AddByName(target_take, p.raw_name, -1)
          if fx_idx < 0 then fx_idx = reaper.TakeFX_AddByName(target_take, p.ident, -1) end
          reaper.Undo_EndBlock("Add Take FX: " .. p.name, -1)
          if fx_idx >= 0 then
            record_recent(p.ident)
            set_toast("Added Take FX: " .. p.name)
          end
        elseif target_tr then
          reaper.Undo_BeginBlock()
          local fx_idx = reaper.TrackFX_AddByName(target_tr, p.raw_name, false, -1)
          if fx_idx < 0 then fx_idx = reaper.TrackFX_AddByName(target_tr, p.ident, false, -1) end
          if fx_idx >= 0 then
            reaper.TrackFX_Show(target_tr, fx_idx, 3)
            reaper.SetOnlyTrackSelected(target_tr)
            state.fx_focus_grace = reaper.time_precise() + 0.45
          end
          reaper.Undo_EndBlock("Drop FX: " .. p.name, -1)
          if fx_idx >= 0 then
            local num = math.floor(reaper.GetMediaTrackInfo_Value(target_tr, "IP_TRACKNUMBER"))
            local _, tname = reaper.GetSetMediaTrackInfo_String(target_tr, "P_NAME", "", false)
            if tname == "" then tname = "Track " .. num end
            record_recent(p.ident)
            set_toast("Dropped " .. p.name .. " on " .. tname)
          end
        else
          insert_on_new_track(p)
        end
      elseif state.drag_track_fx then
        local d = state.drag_track_fx
        if target_tr and reaper.ValidatePtr(d.tr, "MediaTrack*") and target_tr ~= d.tr then
          local is_move = not cmd_or_ctrl
          reaper.Undo_BeginBlock()
          reaper.TrackFX_CopyToTrack(d.tr, d.idx, target_tr, reaper.TrackFX_GetCount(target_tr), is_move)
          reaper.SetOnlyTrackSelected(target_tr)
          reaper.Undo_EndBlock((is_move and "Move FX: " or "Copy FX: ") .. d.name, -1)
          set_toast((is_move and "Moved " or "Copied ") .. d.name)
        end
      end
    end
    state.drag_plugin = nil
    state.drag_track_fx = nil
  end
end

local function extract_track_fx_chunk(tr, target_idx)
  local ok, chunk = reaper.GetTrackStateChunk(tr, "", false)
  if not ok or not chunk then return nil end

  local in_fxchain = false
  local depth = 0
  local cur_idx = -1
  local lines = {}

  for line in (chunk .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    local t = line:match("^%s*(.-)%s*$")
    if not in_fxchain then
      if t == "<FXCHAIN" or t:match("^<FXCHAIN%s") then
        in_fxchain = true
        depth = 0
      end
    else
      if depth == 0 and t == ">" then
        break
      end
      if depth == 0 and t:match("^BYPASS%s") then
        cur_idx = cur_idx + 1
        if cur_idx > target_idx then
          break
        end
      end
      if cur_idx == target_idx then
        if not t:match("^FXID%s") then
          lines[#lines + 1] = line
        end
      end
      if t:sub(1, 1) == "<" then
        depth = depth + 1
      elseif t == ">" then
        depth = math.max(0, depth - 1)
      end
    end
  end

  if #lines == 0 then return nil end
  return table.concat(lines, "\n") .. "\n"
end

local function save_track_fx_preset(tr, fx_idx, preset_name)
  local cleaned = trim(preset_name or ""):gsub('[\\/:*?"<>|]+', "_")
  if cleaned == "" then return false, "Enter a valid preset name" end
  local body = extract_track_fx_chunk(tr, fx_idx)
  if not body then return false, "Could not extract FX state" end

  reaper.RecursiveCreateDirectory(PRESETS_DIR, 0)
  local out_path = PRESETS_DIR .. SEP .. cleaned .. ".RfxChain"
  local f = io.open(out_path, "w")
  if not f then return false, "Failed to write .RfxChain file" end
  f:write(body)
  f:close()
  load_library()
  return true, cleaned
end

local function restart_script()
  cleanup_capture_track()
  local cmd = reaper.AddRemoveReaScript(true, 0, SELF_PATH, true)
  if cmd and cmd ~= 0 then
    reaper.Main_OnCommand(cmd, 0)
  end
end

local function is_autostart_enabled()
  local f = io.open(STARTUP_PATH, "r")
  if not f then return false end
  local data = f:read("*a") or ""
  f:close()
  return data:find(AUTOSTART_TAG_START, 1, true) ~= nil
end

local function set_autostart_enabled(enable)
  local content = ""
  local rf = io.open(STARTUP_PATH, "r")
  if rf then
    content = rf:read("*a") or ""
    rf:close()
  end

  local pat = "%-%-%s*%[FX Sidebar Auto%-Start%].-%-%-%s*%[/FX Sidebar Auto%-Start%]\r?\n?"
  content = content:gsub(pat, "")
  content = content:gsub("\r\n", "\n"):gsub("%s+$", "")

  if enable then
    local cmd_num = reaper.AddRemoveReaScript(true, 0, SELF_PATH, true)
    local named = (cmd_num and cmd_num ~= 0) and reaper.ReverseNamedCommandLookup(cmd_num) or ""
    if named == "" then
      return false, "Could not resolve action ID"
    end
    if named:sub(1, 1) ~= "_" then named = "_" .. named end
    local block = table.concat({
      AUTOSTART_TAG_START,
      string.format('local fx_sidebar_cmd = reaper.NamedCommandLookup("%s")', named),
      "if fx_sidebar_cmd ~= 0 then reaper.Main_OnCommand(fx_sidebar_cmd, 0) end",
      AUTOSTART_TAG_END,
    }, "\n")
    if content ~= "" then
      content = content .. "\n\n" .. block .. "\n"
    else
      content = block .. "\n"
    end
  else
    if content ~= "" then content = content .. "\n" end
  end

  local wf = io.open(STARTUP_PATH, "w")
  if not wf then
    return false, "Failed to write __startup.lua"
  end
  wf:write(content)
  wf:close()
  return true
end

state.autostart_enabled = is_autostart_enabled()
state.autostart_prompt = (not state.autostart_enabled) and (reaper.GetExtState("FXSidebar", "autostart_prompted") ~= "1")

local function launch_organizer()
  local org_path = SCRIPT_DIR .. "FX Organizer.lua"
  local f = io.open(org_path, "r")
  if f then
    f:close()
    local cmd = reaper.AddRemoveReaScript(true, 0, org_path, true)
    if cmd and cmd ~= 0 then
      reaper.Main_OnCommand(cmd, 0)
      return
    end
  end
  set_toast("Put FX Organizer.lua in the same folder")
end

--------------------------------------------------------------------------------
-- Filtering
--------------------------------------------------------------------------------
local function matches_tab_and_tb(p, active_tb)
  if active_tb and not plugin_in_toolbox(p, active_tb) then return false end
  if state.tab == "fx" and p.is_inst then return false end
  if state.tab == "inst" and not p.is_inst then return false end
  if state.tab == "fav" and not state.fav_set[p.ident] then return false end
  return true
end

local function get_visible_list(active_tb)
  local list = {}
  local q = trim(state.search):lower()
  for _, p in ipairs(state.plugins) do
    if matches_tab_and_tb(p, active_tb) then
      local alias_l = (state.aliases[p.ident] or ""):lower()
      if q == "" or p.search_str:find(q, 1, true) or (alias_l ~= "" and alias_l:find(q, 1, true)) then
        list[#list + 1] = p
      end
    end
  end
  return list
end

local function tokenize_query(q)
  local tokens = {}
  local i, n = 1, #q
  while i <= n do
    local c = q:sub(i, i)
    if c:match("%s") then
      i = i + 1
    elseif c == "(" or c == ")" then
      tokens[#tokens + 1] = c
      i = i + 1
    elseif c == '"' then
      local j = q:find('"', i + 1, true)
      if j then
        tokens[#tokens + 1] = { word = q:sub(i + 1, j - 1):lower() }
        i = j + 1
      else
        tokens[#tokens + 1] = { word = q:sub(i + 1):lower() }
        break
      end
    else
      local j = i
      while j <= n and not q:sub(j, j):match("[%s%(%)]") do j = j + 1 end
      local w = q:sub(i, j - 1):lower()
      if w == "and" or w == "or" or w == "not" then
        tokens[#tokens + 1] = w
      else
        tokens[#tokens + 1] = { word = w }
      end
      i = j
    end
  end
  return tokens
end

local function build_plugin_haystack(p)
  local parts = {
    p.search_str,
    (state.aliases[p.ident] or ""):lower(),
    p.is_inst and "inst instrument" or "fx effect",
    state.fav_set[p.ident] and "fav favorite" or "",
  }
  for _, fld in ipairs(state.folders) do
    if fld.item_set[p.ident] then
      parts[#parts + 1] = fld.name:lower()
    end
  end
  return table.concat(parts, " ")
end

local function eval_smart_query(p, query)
  local tokens = tokenize_query(trim(query or ""))
  if #tokens == 0 then return false end
  local hay = build_plugin_haystack(p)
  local pos = 1

  local parse_or
  local function parse_primary()
    local tok = tokens[pos]
    if not tok then return true end
    if tok == "not" then
      pos = pos + 1
      return not parse_primary()
    elseif tok == "(" then
      pos = pos + 1
      local v = parse_or()
      if tokens[pos] == ")" then pos = pos + 1 end
      return v
    elseif type(tok) == "table" then
      pos = pos + 1
      return hay:find(tok.word, 1, true) ~= nil
    else
      pos = pos + 1
      return true
    end
  end

  local function parse_and()
    local left = parse_primary()
    while tokens[pos] do
      local t = tokens[pos]
      if t == "and" then
        pos = pos + 1
        local right = parse_primary()
        left = left and right
      elseif t == "not" or t == "(" or type(t) == "table" then
        local right = parse_primary()
        left = left and right
      else
        break
      end
    end
    return left
  end

  parse_or = function()
    local left = parse_and()
    while tokens[pos] == "or" do
      pos = pos + 1
      local right = parse_and()
      left = left or right
    end
    return left
  end

  return parse_or()
end

local function get_smart_folder_items(query, active_tb)
  local list = {}
  if trim(query or "") == "" then return list end
  for _, p in ipairs(state.plugins) do
    if (not active_tb or matches_tab_and_tb(p, active_tb)) and matches_tab_and_tb(p, nil) then
      if eval_smart_query(p, query) then
        list[#list + 1] = p
      end
    end
  end
  return list
end

--------------------------------------------------------------------------------
-- UI Setup & Theme
--------------------------------------------------------------------------------
ctx = ImGui.CreateContext("FX Sidebar", ImGui.ConfigFlags_DockingEnable)
local set_cfg = rawget(ImGui, "SetConfigVar")
local nav_cap = rawget(ImGui, "ConfigVar_NavCaptureKeyboard")
if set_cfg and nav_cap then
  set_cfg(ctx, nav_cap, 0)
end
local font_main, font_small, font_bold, font_mono = nil, nil, nil, nil
pcall(function()
  font_main  = ImGui.CreateFont("sans-serif", 13)
  font_small = ImGui.CreateFont("sans-serif", 11)
  font_bold  = ImGui.CreateFont("sans-serif", 13, ImGui.FontFlags_Bold)
  font_mono  = ImGui.CreateFont("sans-serif", 18, ImGui.FontFlags_Bold)
  if font_main  then ImGui.Attach(ctx, font_main) end
  if font_small then ImGui.Attach(ctx, font_small) end
  if font_bold  then ImGui.Attach(ctx, font_bold) end
  if font_mono  then ImGui.Attach(ctx, font_mono) end
end)

load_library()

local function push_theme()
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowRounding, 0)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowBorderSize, 0)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_ChildRounding, 6)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FrameRounding, 6)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_PopupRounding, 8)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_GrabRounding, 6)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_ScrollbarRounding, 8)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_ScrollbarSize, 6)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowPadding, 8, 8)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 8, 5)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_ItemSpacing, 6, 4)

  ImGui.PushStyleColor(ctx, ImGui.Col_WindowBg, C.bg_app)
  ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, C.bg_app)
  ImGui.PushStyleColor(ctx, ImGui.Col_PopupBg, 0x1A1E27FF)
  ImGui.PushStyleColor(ctx, ImGui.Col_Border, C.border)
  ImGui.PushStyleColor(ctx, ImGui.Col_Separator, C.hairline)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_primary)
  ImGui.PushStyleColor(ctx, ImGui.Col_TextDisabled, C.text_muted)
  ImGui.PushStyleColor(ctx, ImGui.Col_FrameBg, C.bg_elevated)
  ImGui.PushStyleColor(ctx, ImGui.Col_FrameBgHovered, C.bg_hover)
  ImGui.PushStyleColor(ctx, ImGui.Col_FrameBgActive, C.bg_active)
  ImGui.PushStyleColor(ctx, ImGui.Col_SliderGrab, C.accent)
  ImGui.PushStyleColor(ctx, ImGui.Col_SliderGrabActive, C.accent_text)
  ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.bg_elevated)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.bg_hover)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonActive, C.bg_active)
  ImGui.PushStyleColor(ctx, ImGui.Col_Header, C.accent_soft)
  ImGui.PushStyleColor(ctx, ImGui.Col_HeaderHovered, 0xFFFFFF0E)
  ImGui.PushStyleColor(ctx, ImGui.Col_HeaderActive, C.accent_soft)
  ImGui.PushStyleColor(ctx, ImGui.Col_ScrollbarBg, 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_ScrollbarGrab, 0xFFFFFF1C)
  ImGui.PushStyleColor(ctx, ImGui.Col_ScrollbarGrabHovered, 0xFFFFFF36)
  ImGui.PushStyleColor(ctx, ImGui.Col_ScrollbarGrabActive, 0xFFFFFF50)
end

local function pop_theme()
  ImGui.PopStyleColor(ctx, 22)
  ImGui.PopStyleVar(ctx, 11)
end

local function truncate_text(text, max_w)
  if max_w <= 20 then return "" end
  local w = ImGui.CalcTextSize(ctx, text)
  if w <= max_w then return text end
  local ell = "..."
  local ew = ImGui.CalcTextSize(ctx, ell)
  local lo, hi = 1, #text
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if ImGui.CalcTextSize(ctx, text:sub(1, mid)) + ew <= max_w then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return text:sub(1, lo) .. ell
end

local function draw_plugin_context_menu(ctx_id, p, entry)
  if ImGui.BeginPopupContextItem(ctx, ctx_id) then
    if ImGui.MenuItem(ctx, "Add to Selected Track") then
      add_fx_to_selected(p)
    end
    if ImGui.MenuItem(ctx, p.is_inst and "Insert on New Instrument Track" or "Insert on New Track") then
      insert_on_new_track(p)
    end
    local sel_cnt = reaper.CountSelectedTracks(0)
    if sel_cnt > 0 then
      local lbl = (sel_cnt == 1) and "Add to New Track as Send" or string.format("Add to New Track as Send (%d tracks)", sel_cnt)
      if ImGui.MenuItem(ctx, lbl) then
        add_fx_as_send(p)
      end
    end
    ImGui.Separator(ctx)
    if ImGui.MenuItem(ctx, "Set Alias...") then
      state.alias_edit = {
        ident = p.ident,
        name = p.name,
        buf = state.aliases[p.ident] or p.name,
        open_req = true,
      }
    end
    if state.aliases[p.ident] and state.aliases[p.ident] ~= "" then
      if ImGui.MenuItem(ctx, "Clear Alias") then
        state.aliases[p.ident] = nil
        save_meta()
        set_toast("Cleared alias: " .. p.name)
      end
    end
    ImGui.Separator(ctx)
    if ImGui.MenuItem(ctx, "Capture Thumbnail (Manual)...") then
      queue_capture({ p }, true)
    end
    if ImGui.MenuItem(ctx, "Capture Thumbnail (Auto)") then
      queue_capture({ p }, false)
    end
    if ImGui.MenuItem(ctx, "Set Custom Image...") then
      set_custom_image(p)
    end
    if entry and entry.path then
      if ImGui.MenuItem(ctx, "Remove Thumbnail") then
        remove_thumbnail(p)
      end
    end
    if p.is_chain and p.chain_path then
      ImGui.Separator(ctx)
      if ImGui.MenuItem(ctx, "Delete Saved Preset") then
        os.remove(p.chain_path)
        load_library()
        set_toast("Deleted preset: " .. p.name)
      end
    end
    ImGui.EndPopup(ctx)
  end
end

--------------------------------------------------------------------------------
-- Top Track Banner & Folder Headers
--------------------------------------------------------------------------------
local function draw_track_banner()
  local sel_cnt = reaper.CountSelectedTracks(0)
  local tr = reaper.GetSelectedTrack(0, 0)
  local avail_w = ImGui.GetContentRegionAvail(ctx)
  local h = 32
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)

  local accent_col = C.accent
  local fill_col   = C.bg_surface
  local label      = "No track selected"
  local multi_tip  = nil

  if tr then
    local nat = reaper.GetTrackColor(tr)
    if nat ~= 0 then
      local r, g, b = reaper.ColorFromNative(nat)
      accent_col = (r << 24) | (g << 16) | (b << 8) | 0xFF
      fill_col   = (r << 24) | (g << 16) | (b << 8) | 0x22
    end

    if sel_cnt <= 1 then
      local num = math.floor(reaper.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER"))
      local _, tname = reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", "", false)
      if tname == "" then tname = "Track " .. num end
      label = string.format("%d  %s", num, tname)
    else
      local short_names = {}
      local tip_lines = { string.format("%d tracks selected:", sel_cnt) }
      for i = 0, sel_cnt - 1 do
        local st = reaper.GetSelectedTrack(0, i)
        if st then
          local snum = math.floor(reaper.GetMediaTrackInfo_Value(st, "IP_TRACKNUMBER"))
          local _, sname = reaper.GetSetMediaTrackInfo_String(st, "P_NAME", "", false)
          if sname == "" then sname = "Track " .. snum end
          if i < 4 then
            short_names[#short_names + 1] = sname
          end
          if i < 15 then
            tip_lines[#tip_lines + 1] = string.format("  %d  %s", snum, sname)
          end
        end
      end
      if sel_cnt > 4 then
        short_names[#short_names + 1] = "..."
      end
      if sel_cnt > 15 then
        tip_lines[#tip_lines + 1] = string.format("  ...and %d more", sel_cnt - 15)
      end
      label = string.format("%d Tracks: %s", sel_cnt, table.concat(short_names, ", "))
      multi_tip = table.concat(tip_lines, "\n")
    end
  end

  ImGui.DrawList_AddRectFilled(dl, x, y, x + avail_w, y + h, fill_col, 6)
  ImGui.DrawList_AddRect(dl, x, y, x + avail_w, y + h, C.border, 6, 0, 1.0)
  if tr then
    ImGui.DrawList_AddRectFilled(dl, x + 1, y + 5, x + 4, y + h - 5, accent_col, 2)
  end

  local btn_w = 22
  local right_pad = 4
  local text_max_w = avail_w - 14 - (btn_w * 2 + right_pad + 6)
  if font_bold then ImGui.PushFont(ctx, font_bold) end
  local disp = truncate_text(label, text_max_w)
  local _, th = ImGui.CalcTextSize(ctx, disp)
  ImGui.DrawList_AddText(dl, x + 12, y + (h - th) * 0.5, tr and C.text_primary or C.text_muted, disp)
  if font_bold then ImGui.PopFont(ctx) end

  if multi_tip and ImGui.IsMouseHoveringRect(ctx, x, y, x + avail_w - btn_w * 2 - right_pad - 4, y + h) then
    ImGui.SetTooltip(ctx, multi_tip)
  end

  ImGui.SetCursorScreenPos(ctx, x + avail_w - btn_w * 2 - right_pad - 2, y + 4)
  ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xFFFFFF18)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_secondary)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 0, 0)
  if ImGui.Button(ctx, "<##prev_tr", btn_w, h - 8) then step_selected_track(-1) end
  ImGui.SameLine(ctx, 0, 2)
  if ImGui.Button(ctx, ">##next_tr", btn_w, h - 8) then step_selected_track(1) end
  ImGui.PopStyleVar(ctx, 1)
  ImGui.PopStyleColor(ctx, 3)

  ImGui.SetCursorScreenPos(ctx, x, y + h)
  ImGui.Dummy(ctx, 0, 4)
end

local FOLDER_ICONS = {
  { id = "none",   label = "None" },
  { id = "star",   label = "Star" },
  { id = "eq",     label = "EQ" },
  { id = "dyn",    label = "Dynamics" },
  { id = "rev",    label = "Reverb / Space" },
  { id = "mod",    label = "Modulation" },
  { id = "synth",  label = "Synth / Keys" },
  { id = "util",   label = "Utility / Meter" },
  { id = "folder", label = "Folder" },
}

local function draw_folder_icon(dl, kind, cx, cy, col)
  if not kind or kind == "none" then return false end
  if kind == "star" then
    ImGui.DrawList_AddTriangleFilled(dl, cx, cy - 4.5, cx - 4, cy + 2.5, cx + 4, cy + 2.5, col)
    ImGui.DrawList_AddTriangleFilled(dl, cx, cy + 4.5, cx - 4, cy - 1.5, cx + 4, cy - 1.5, col)
  elseif kind == "eq" then
    ImGui.DrawList_AddLine(dl, cx - 4, cy + 2, cx - 2, cy - 3, col, 1.4)
    ImGui.DrawList_AddLine(dl, cx - 2, cy - 3, cx + 1, cy + 3, col, 1.4)
    ImGui.DrawList_AddLine(dl, cx + 1, cy + 3, cx + 4, cy - 2, col, 1.4)
  elseif kind == "dyn" then
    ImGui.DrawList_AddRectFilled(dl, cx - 4, cy - 1, cx - 2, cy + 4, col, 0)
    ImGui.DrawList_AddRectFilled(dl, cx - 1, cy - 4, cx + 1, cy + 4, col, 0)
    ImGui.DrawList_AddRectFilled(dl, cx + 2, cy - 2, cx + 4, cy + 4, col, 0)
  elseif kind == "rev" then
    ImGui.DrawList_AddCircle(dl, cx, cy, 4.2, col, 12, 1.2)
    ImGui.DrawList_AddCircleFilled(dl, cx, cy, 1.6, col, 8)
  elseif kind == "mod" then
    ImGui.DrawList_AddLine(dl, cx - 4.5, cy, cx - 2, cy - 3.5, col, 1.4)
    ImGui.DrawList_AddLine(dl, cx - 2, cy - 3.5, cx + 2, cy + 3.5, col, 1.4)
    ImGui.DrawList_AddLine(dl, cx + 2, cy + 3.5, cx + 4.5, cy, col, 1.4)
  elseif kind == "synth" then
    ImGui.DrawList_AddRect(dl, cx - 4.5, cy - 3.5, cx + 4.5, cy + 3.5, col, 1, 0, 1.1)
    ImGui.DrawList_AddLine(dl, cx - 1.5, cy - 3.5, cx - 1.5, cy + 1, col, 1.2)
    ImGui.DrawList_AddLine(dl, cx + 1.5, cy - 3.5, cx + 1.5, cy + 1, col, 1.2)
  elseif kind == "util" then
    ImGui.DrawList_AddRect(dl, cx - 4, cy - 4, cx + 4, cy + 4, col, 2, 0, 1.2)
    ImGui.DrawList_AddLine(dl, cx - 2, cy + 1, cx + 2, cy - 2, col, 1.3)
  else
    -- folder
    ImGui.DrawList_AddRectFilled(dl, cx - 4.5, cy - 3.5, cx - 0.5, cy - 1.5, col, 1)
    ImGui.DrawList_AddRect(dl, cx - 4.5, cy - 2, cx + 4.5, cy + 3.5, col, 1.5, 0, 1.2)
  end
  return true
end

local function draw_folder_header(id, name, count, is_open, folder_items, smart_def)
  local avail_w = ImGui.GetContentRegionAvail(ctx)
  local h = 26
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local clicked = ImGui.InvisibleButton(ctx, "##fh_" .. id, avail_w, h)
  local hovered = ImGui.IsItemHovered(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)

  local fcol = state.folder_colors[name]
  local fico = state.folder_icons[name]

  if hovered then
    ImGui.DrawList_AddRectFilled(dl, x, y, x + avail_w, y + h, 0xFFFFFF0A, 5)
  end

  local cx, cy = x + 10, y + h * 0.5
  local chev_col = hovered and C.text_primary or C.text_muted
  if is_open then
    ImGui.DrawList_AddTriangleFilled(dl, cx - 3.5, cy - 2, cx + 3.5, cy - 2, cx, cy + 3, chev_col)
  else
    ImGui.DrawList_AddTriangleFilled(dl, cx - 2, cy - 3.5, cx + 3, cy, cx - 2, cy + 3.5, chev_col)
  end

  local tx = x + 22
  if fico and fico ~= "none" then
    draw_folder_icon(dl, fico, tx + 5, cy, fcol or (is_open and C.text_primary or C.text_secondary))
    tx = tx + 15
  elseif smart_def then
    draw_folder_icon(dl, "star", tx + 5, cy, fcol or C.accent_text)
    tx = tx + 15
  end

  local cnt_str = tostring(count)
  if font_small then ImGui.PushFont(ctx, font_small) end
  local cw, ch = ImGui.CalcTextSize(ctx, cnt_str)
  ImGui.DrawList_AddText(dl, x + avail_w - cw - 8, y + (h - ch) * 0.5, C.text_muted, cnt_str)
  if font_small then ImGui.PopFont(ctx) end

  local max_tw = avail_w - (tx - x) - cw - 16
  if font_bold then ImGui.PushFont(ctx, font_bold) end
  local disp = truncate_text(name, max_tw)
  local _, th = ImGui.CalcTextSize(ctx, disp)
  local txt_col = fcol or (smart_def and (is_open and C.accent_text or C.text_primary)) or (is_open and C.text_primary or C.text_secondary)
  ImGui.DrawList_AddText(dl, tx, y + (h - th) * 0.5, txt_col, disp)
  if font_bold then ImGui.PopFont(ctx) end

  if ImGui.BeginPopupContextItem(ctx, "fh_ctx_" .. id) then
    if smart_def then
      if ImGui.MenuItem(ctx, "Edit Smart Folder...") then
        state.sf_edit = {
          orig_name = smart_def.name,
          name = smart_def.name,
          query = smart_def.query,
          open_req = true,
        }
      end
      if ImGui.MenuItem(ctx, "Delete Smart Folder") then
        for i = #state.smart_folders, 1, -1 do
          if state.smart_folders[i].name == smart_def.name then
            table.remove(state.smart_folders, i)
          end
        end
        save_meta()
        set_toast("Deleted smart folder: " .. smart_def.name)
      end
      ImGui.Separator(ctx)
    end
    if ImGui.BeginMenu(ctx, "Set Folder Color") then
      for si, sc in ipairs(state.sws_colors) do
        local is_cur = (fcol == sc.rgba)
        if ImGui.MenuItem(ctx, string.format("Color %d (#%02X%02X%02X)", si, sc.r, sc.g, sc.b), nil, is_cur) then
          state.folder_colors[name] = sc.rgba
          save_meta()
        end
      end
      if fcol then
        ImGui.Separator(ctx)
        if ImGui.MenuItem(ctx, "Reset Color") then
          state.folder_colors[name] = nil
          save_meta()
        end
      end
      ImGui.EndMenu(ctx)
    end
    if ImGui.BeginMenu(ctx, "Set Folder Icon") then
      for _, ic in ipairs(FOLDER_ICONS) do
        local is_cur = ((fico or "none") == ic.id)
        if ImGui.MenuItem(ctx, ic.label, nil, is_cur) then
          state.folder_icons[name] = (ic.id ~= "none") and ic.id or nil
          save_meta()
        end
      end
      ImGui.EndMenu(ctx)
    end
    if folder_items and #folder_items > 0 then
      local missing = {}
      for _, fp in ipairs(folder_items) do
        if not find_thumbnail_path(fp) then missing[#missing + 1] = fp end
      end
      if #missing > 0 then
        ImGui.Separator(ctx)
        if ImGui.MenuItem(ctx, string.format("Capture Missing (%d) - Manual...", #missing)) then
          queue_capture(missing, true)
        end
        if ImGui.MenuItem(ctx, string.format("Capture Missing (%d) - Auto", #missing)) then
          queue_capture(missing, false)
        end
      end
    end
    ImGui.EndPopup(ctx)
  end

  return clicked
end

--------------------------------------------------------------------------------
-- List Mode Row & Gallery Mode Card
--------------------------------------------------------------------------------
-- DaVinci Resolve-style List Row (18x18 icon badge + clean label + drag start)
local function draw_plugin_row(id, p, indent, show_dev)
  local avail_w = ImGui.GetContentRegionAvail(ctx)
  local h = 26
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local clicked = ImGui.InvisibleButton(ctx, "##pr_" .. id, avail_w, h)
  local active = ImGui.IsItemActive(ctx)
  local hovered = ImGui.IsItemHovered(ctx)
  local dbl = hovered and ImGui.IsMouseDoubleClicked(ctx, 0)
  local dl = ImGui.GetWindowDrawList(ctx)

  if active and ImGui.IsMouseDragging(ctx, 0, 5.0) and not state.drag_plugin and not state.drag_track_fx then
    state.drag_plugin = p
  end

  if hovered then
    ImGui.DrawList_AddRectFilled(dl, x + 2, y, x + avail_w - 2, y + h, C.bg_hover, 4)
  end

  -- 18x18 rounded icon badge (DaVinci Resolve Effects Library style)
  local dot_col = C.dot[p.format] or C.dot.OTHER
  local badge_fill = C.card_tint[p.format] or C.card_tint.OTHER
  local badge_bdr  = C.badge_border[p.format] or C.badge_border.OTHER
  local bx = x + indent + 4
  local by = y + (h - 18) * 0.5
  ImGui.DrawList_AddRectFilled(dl, bx, by, bx + 18, by + 18, badge_fill, 4)
  ImGui.DrawList_AddRect(dl, bx, by, bx + 18, by + 18, badge_bdr, 4, 0, 1.0)
  if font_small then ImGui.PushFont(ctx, font_small) end
  local mw, mh = ImGui.CalcTextSize(ctx, p.monogram)
  ImGui.DrawList_AddText(dl, bx + (18 - mw) * 0.5, by + (18 - mh) * 0.5, dot_col, p.monogram)
  if font_small then ImGui.PopFont(ctx) end

  local right_w = 10
  if hovered then
    if font_small then ImGui.PushFont(ctx, font_small) end
    local fl = p.format == "OTHER" and "FX" or p.format
    local fw, fh = ImGui.CalcTextSize(ctx, fl)
    ImGui.DrawList_AddText(dl, x + avail_w - fw - 8, y + (h - fh) * 0.5, dot_col, fl)
    right_w = fw + 16
    if font_small then ImGui.PopFont(ctx) end
  elseif state.fav_set[p.ident] then
    ImGui.DrawList_AddCircleFilled(dl, x + avail_w - 10, y + h * 0.5, 2.3, C.gold, 8)
    right_w = 18
  end

  local tx = bx + 25
  local max_tw = avail_w - (tx - x) - right_w
  local dname = get_display_name(p)
  local disp = dname
  if show_dev and p.developer ~= "" then
    disp = dname .. "  -  " .. p.developer
  end
  disp = truncate_text(disp, max_tw)
  local _, th = ImGui.CalcTextSize(ctx, disp)
  ImGui.DrawList_AddText(dl, tx, y + (h - th) * 0.5, hovered and C.text_primary or C.text_secondary, disp)

  local entry = hovered and get_thumb_entry(ctx, p) or state.thumb_cache[p.safe_key]
  if dbl and not state.drag_plugin then
    add_fx_to_selected(p)
  elseif hovered and not state.drag_plugin and not state.drag_track_fx then
    if state.hover_preview and entry and entry.img then
      state.hover_item = { p = p, entry = entry, row_y = y }
    elseif p.developer ~= "" then
      local name_line = (dname ~= p.name) and (dname .. " (" .. p.name .. ")") or p.name
      ImGui.SetTooltip(ctx, string.format("%s\n%s  (%s)\nDouble-click to add  |  Drag onto any track", name_line, p.developer, p.format))
    end
  end

  draw_plugin_context_menu("pr_ctx_" .. id, p, entry)
  return clicked
end

local function draw_plugin_card(id, p, card_w, thumb_h)
  local footer_h = 24
  local total_h = thumb_h + footer_h
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local clicked = ImGui.InvisibleButton(ctx, "##card_" .. id, card_w, total_h)
  local active = ImGui.IsItemActive(ctx)
  local hovered = ImGui.IsItemHovered(ctx)
  local dbl = hovered and ImGui.IsMouseDoubleClicked(ctx, 0)
  local dl = ImGui.GetWindowDrawList(ctx)

  if active and ImGui.IsMouseDragging(ctx, 0, 5.0) and not state.drag_plugin and not state.drag_track_fx then
    state.drag_plugin = p
  end

  local entry = get_thumb_entry(ctx, p)
  local dot_col = C.dot[p.format] or C.dot.OTHER

  -- DaVinci Resolve flat dark graphite card shell
  ImGui.DrawList_AddRectFilled(dl, x, y, x + card_w, y + total_h, 0x232329FF, 6)

  -- Thumbnail area
  if entry and entry.img then
    local ix1, iy1 = x + 1, y + 1
    local ix2, iy2 = x + card_w - 1, y + thumb_h
    ImGui.DrawList_AddRectFilled(dl, ix1, iy1, ix2, iy2, 0x121216FF, 5)
    local box_w, box_h = ix2 - ix1, iy2 - iy1
    local iw, ih = entry.w, entry.h
    if iw > 0 and ih > 0 then
      local scale = math.min(box_w / iw, box_h / ih)
      local dw, dh = iw * scale, ih * scale
      local dx = ix1 + (box_w - dw) * 0.5
      local dy = iy1 + (box_h - dh) * 0.5
      ImGui.DrawList_AddImage(dl, entry.img, dx, dy, dx + dw, dy + dh)
    else
      ImGui.DrawList_AddImage(dl, entry.img, ix1, iy1, ix2, iy2)
    end
  else
    local tint = C.card_tint[p.format] or C.card_tint.OTHER
    ImGui.DrawList_AddRectFilled(dl, x + 1, y + 1, x + card_w - 1, y + thumb_h, tint, 5)

    if font_mono then ImGui.PushFont(ctx, font_mono) end
    local mw, mh = ImGui.CalcTextSize(ctx, p.monogram)
    ImGui.DrawList_AddText(dl, x + (card_w - mw) * 0.5, y + thumb_h * 0.5 - mh * 0.6, dot_col, p.monogram)
    if font_mono then ImGui.PopFont(ctx) end

    if p.developer ~= "" then
      if font_small then ImGui.PushFont(ctx, font_small) end
      local dev = truncate_text(p.developer, card_w - 16)
      local dw, _ = ImGui.CalcTextSize(ctx, dev)
      ImGui.DrawList_AddText(dl, x + (card_w - dw) * 0.5, y + thumb_h * 0.5 + 8, C.text_muted, dev)
      if font_small then ImGui.PopFont(ctx) end
    end
  end

  ImGui.DrawList_AddLine(dl, x + 1, y + thumb_h, x + card_w - 1, y + thumb_h, C.hairline, 1)
  ImGui.DrawList_AddCircleFilled(dl, x + 10, y + thumb_h + footer_h * 0.5, 2.8, dot_col, 8)

  local right_pad = state.fav_set[p.ident] and 18 or 8
  if state.fav_set[p.ident] then
    ImGui.DrawList_AddCircleFilled(dl, x + card_w - 10, y + thumb_h + footer_h * 0.5, 2.3, C.gold, 8)
  end

  local dname = get_display_name(p)
  local title = truncate_text(dname, card_w - 18 - right_pad)
  local _, th = ImGui.CalcTextSize(ctx, title)
  ImGui.DrawList_AddText(dl, x + 18, y + thumb_h + (footer_h - th) * 0.5, hovered and C.text_primary or C.text_secondary, title)

  -- Resolve-style border (coral-red highlight on hover)
  ImGui.DrawList_AddRect(dl, x, y, x + card_w, y + total_h, hovered and C.accent or 0x32323BFF, 6, 0, hovered and 1.4 or 1.0)

  if dbl and not state.drag_plugin then
    add_fx_to_selected(p)
  elseif hovered and not state.drag_plugin and not state.drag_track_fx then
    local name_line = (dname ~= p.name) and (dname .. " (" .. p.name .. ")") or p.name
    local dev_line = (p.developer ~= "") and (p.developer .. "  (" .. p.format .. ")") or p.format
    ImGui.SetTooltip(ctx, string.format("%s\n%s\nDouble-click to add  |  Drag onto track  |  Right-click for options", name_line, dev_line))
  end

  draw_plugin_context_menu("card_ctx_" .. id, p, entry)
  return clicked
end

local function draw_gallery_grid(items)
  local avail_w = ImGui.GetContentRegionAvail(ctx)
  local cols = (avail_w < 230) and 1 or ((avail_w <= 400) and 2 or 3)
  local gap = 8
  local card_w = math.floor((avail_w - gap * (cols - 1) - 4) / cols)
  local thumb_h = math.floor(card_w * 0.62)

  for i, p in ipairs(items) do
    local col_idx = (i - 1) % cols
    if col_idx > 0 then
      ImGui.SameLine(ctx, 0, gap)
    end
    draw_plugin_card("g_" .. i, p, card_w, thumb_h)
  end
end

--------------------------------------------------------------------------------
-- Bottom Collapsible Tabbed Drawer: Track FX | Track Info
--------------------------------------------------------------------------------
local function get_track_item_summary(tr)
  local n = reaper.CountTrackMediaItems(tr)
  if n == 0 then return "Empty (0 items)" end
  local has_audio, has_midi = false, false
  for i = 0, n - 1 do
    local it = reaper.GetTrackMediaItem(tr, i)
    local tk = reaper.GetActiveTake(it)
    if tk then
      if reaper.TakeIsMIDI(tk) then has_midi = true else has_audio = true end
    end
  end
  local kind = (has_audio and has_midi and "Mixed") or (has_midi and "MIDI") or (has_audio and "Audio") or "Empty"
  return string.format("%d %s %s", n, n == 1 and "item" or "items", kind ~= "Empty" and ("(" .. kind .. ")") or "")
end

local function draw_bottom_drawer()
  local tr = reaper.GetSelectedTrack(0, 0)
  local fx_cnt = tr and reaper.TrackFX_GetCount(tr) or 0
  local avail_w = ImGui.GetContentRegionAvail(ctx)

  -- Compact header bar: [v] [Track FX (N)] [Track Info]
  local hdr_h = 26
  local hx, hy = ImGui.GetCursorScreenPos(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)

  -- Chevron toggle button
  if ImGui.InvisibleButton(ctx, "##drw_tog", 22, hdr_h) then
    state.show_drawer = not state.show_drawer
  end
  local chev_hov = ImGui.IsItemHovered(ctx)
  local cx, cy = hx + 11, hy + hdr_h * 0.5
  local chev_col = chev_hov and C.text_primary or C.text_muted
  if state.show_drawer then
    ImGui.DrawList_AddTriangleFilled(dl, cx - 3.5, cy - 2, cx + 3.5, cy - 2, cx, cy + 3, chev_col)
  else
    ImGui.DrawList_AddTriangleFilled(dl, cx - 2, cy - 3.5, cx + 3, cy, cx - 2, cy + 3.5, chev_col)
  end

  local tab_w = math.floor((avail_w - 28) / 2)
  ImGui.SameLine(ctx, 0, 2)
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 0, 4)

  local fx_on = (state.drawer_tab == "fx")
  ImGui.PushStyleColor(ctx, ImGui.Col_Button,        fx_on and C.accent_soft or 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, fx_on and C.accent_hov or 0xFFFFFF0C)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text,          fx_on and C.accent_text or C.text_secondary)
  if ImGui.Button(ctx, string.format("Track FX (%d)##drw_fx", fx_cnt), tab_w, hdr_h - 2) then
    state.drawer_tab = "fx"
    state.show_drawer = true
  end
  ImGui.PopStyleColor(ctx, 3)

  ImGui.SameLine(ctx, 0, 4)
  local info_on = (state.drawer_tab == "info")
  ImGui.PushStyleColor(ctx, ImGui.Col_Button,        info_on and C.accent_soft or 0x00000000)
  ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, info_on and C.accent_hov or 0xFFFFFF0C)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text,          info_on and C.accent_text or C.text_secondary)
  if ImGui.Button(ctx, "Track Info##drw_info", tab_w, hdr_h - 2) then
    state.drawer_tab = "info"
    state.show_drawer = true
  end
  ImGui.PopStyleColor(ctx, 3)
  ImGui.PopStyleVar(ctx, 1)

  local auto_h = (state.drawer_tab == "info") and 196 or math.min(138, math.max(36, fx_cnt * 24 + (fx_cnt > 0 and 30 or 10)))
  local _, win_h = ImGui.GetWindowSize(ctx)
  local max_h = math.max(120, win_h - 240)
  local body_h = state.drawer_height and math.max(36, math.min(max_h, state.drawer_height)) or auto_h

  if state.show_drawer then

  ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, C.bg_surface)
  if ImGui.BeginChild(ctx, "BottomDrawerBody", 0, body_h, ImGui.ChildFlags_Border) then
    local bw = ImGui.GetContentRegionAvail(ctx)

    if state.drawer_tab == "fx" then
      if not tr or fx_cnt == 0 then
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
        ImGui.SetCursorPos(ctx, 10, 8)
        ImGui.Text(ctx, tr and "No FX on this track" or "Select a track")
        ImGui.PopStyleColor(ctx, 1)
      else
        local delete_idx = nil
        local all_bypassed = true
        for i = 0, fx_cnt - 1 do
          if reaper.TrackFX_GetEnabled(tr, i) then all_bypassed = false break end
        end

        for i = 0, fx_cnt - 1 do
          local _, raw = reaper.TrackFX_GetFXName(tr, i)
          local en = reaper.TrackFX_GetEnabled(tr, i)
          local is_open = reaper.TrackFX_GetOpen(tr, i)
          local clean = raw:gsub("^[^:]+:%s*", ""):gsub("%s*%([^%(%)]+%)%s*$", "")
          local w = ImGui.GetContentRegionAvail(ctx)
          local row_h = 22
          local rx, ry = ImGui.GetCursorScreenPos(ctx)
          local rdl = ImGui.GetWindowDrawList(ctx)

          if ImGui.InvisibleButton(ctx, "##fxen_" .. i, 20, row_h) then
            reaper.TrackFX_SetEnabled(tr, i, not en)
          end
          if ImGui.IsItemHovered(ctx) then ImGui.SetTooltip(ctx, en and "Bypass" or "Enable") end
          ImGui.DrawList_AddCircleFilled(rdl, rx + 10, ry + row_h * 0.5, 3.5, en and C.green or C.text_muted, 10)

          ImGui.SameLine(ctx, 0, 2)
          local name_w = math.max(40, w - 44)
          local nx, ny = ImGui.GetCursorScreenPos(ctx)
          if ImGui.InvisibleButton(ctx, "##fxnm_" .. i, name_w, row_h) and not state.drag_track_fx then
            reaper.TrackFX_Show(tr, i, is_open and 2 or 3)
            if not is_open then state.fx_focus_grace = reaper.time_precise() + 0.45 end
          end
          if ImGui.BeginPopupContextItem(ctx, "tfx_ctx_" .. i) then
            if ImGui.MenuItem(ctx, is_open and "Hide FX Window" or "Open / Float FX") then
              reaper.TrackFX_Show(tr, i, is_open and 2 or 3)
              if not is_open then state.fx_focus_grace = reaper.time_precise() + 0.45 end
            end
            if ImGui.MenuItem(ctx, en and "Bypass" or "Enable") then
              reaper.TrackFX_SetEnabled(tr, i, not en)
            end
            ImGui.Separator(ctx)
            if ImGui.MenuItem(ctx, "Save as Preset (.RfxChain)...") then
              state.preset_save_dlg = { tr = tr, idx = i, name = clean, open_req = true }
            end
            ImGui.Separator(ctx)
            if ImGui.MenuItem(ctx, "Remove from Track") then
              delete_idx = i
            end
            ImGui.EndPopup(ctx)
          end
          if ImGui.IsItemActive(ctx) and ImGui.IsMouseDragging(ctx, 0, 5.0) and not state.drag_plugin and not state.drag_track_fx then
            state.drag_track_fx = { tr = tr, idx = i, name = clean }
          end
          if ImGui.IsItemHovered(ctx) then
            ImGui.DrawList_AddRectFilled(rdl, nx, ny, nx + name_w, ny + row_h, 0xFFFFFF0D, 4)
            if not state.drag_track_fx and not state.drag_plugin then
              ImGui.SetTooltip(ctx, "Click: open  |  Right-click: save preset  |  Drag: move")
            end
          end
          local disp = truncate_text(clean, name_w - 6)
          local _, th = ImGui.CalcTextSize(ctx, disp)
          local tcol = not en and C.text_muted or (is_open and C.accent_text or C.text_primary)
          ImGui.DrawList_AddText(rdl, nx + 3, ny + (row_h - th) * 0.5, tcol, disp)

          ImGui.SameLine(ctx, 0, 2)
          ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x00000000)
          ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xEF5A5A30)
          ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
          ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 4, 1)
          if ImGui.SmallButton(ctx, "x##fxdel_" .. i) then
            delete_idx = i
          end
          ImGui.PopStyleVar(ctx, 1)
          ImGui.PopStyleColor(ctx, 3)
        end

        if delete_idx ~= nil then
          reaper.Undo_BeginBlock()
          reaper.TrackFX_Delete(tr, delete_idx)
          reaper.Undo_EndBlock("Remove FX", -1)
        end

        -- Compact Bypass All toggle + Snap FX
        ImGui.PushStyleColor(ctx, ImGui.Col_Button, all_bypassed and C.gold_soft or C.bg_elevated)
        ImGui.PushStyleColor(ctx, ImGui.Col_Text,   all_bypassed and C.gold or C.text_secondary)
        ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 6, 2)
        if ImGui.SmallButton(ctx, all_bypassed and "Enable All FX" or "Bypass All FX") then
          reaper.Undo_BeginBlock()
          for i = 0, fx_cnt - 1 do
            reaper.TrackFX_SetEnabled(tr, i, all_bypassed)
          end
          reaper.Undo_EndBlock("Toggle All Track FX", -1)
        end
        ImGui.PopStyleColor(ctx, 2)
        ImGui.SameLine(ctx, 0, 6)
        ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.bg_elevated)
        ImGui.PushStyleColor(ctx, ImGui.Col_Text,   C.text_secondary)
        if ImGui.SmallButton(ctx, "Snap FX##tr_snap") then
          open_snapshot_fx_dialog()
        end
        if ImGui.IsItemHovered(ctx) then
          ImGui.SetTooltip(ctx, "Capture thumbnails for FX on this track")
        end
        ImGui.PopStyleColor(ctx, 2)
        ImGui.PopStyleVar(ctx, 1)
      end

    else
      -- TRACK INFO TAB: Track Icon + Stereo Peak Meter + SWS Color Swatches + Metadata
      if not tr then
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
        ImGui.SetCursorPos(ctx, 10, 10)
        ImGui.Text(ctx, "Select a track to inspect meter, icon & colors")
        ImGui.PopStyleColor(ctx, 1)
      else
        if state.meter_tr ~= tr then
          state.meter_tr = tr
          state.meter_l, state.meter_r = -60.0, -60.0
          state.peak_l, state.peak_r = -60.0, -60.0
        end

        -- 1. Top row: Track Icon (36x36) + Stereo Peak Meter
        local icon_sz = 36
        local ix, iy = ImGui.GetCursorScreenPos(ctx)
        local idl = ImGui.GetWindowDrawList(ctx)
        local _, icon_str = reaper.GetSetMediaTrackInfo_String(tr, "P_ICON", "", false)
        local icon_path = resolve_track_icon_path(icon_str)
        local icon_entry = get_track_icon_entry(icon_path)

        if ImGui.InvisibleButton(ctx, "##tr_icon_btn", icon_sz, icon_sz) then
          choose_track_icon()
        end
        local icon_hov = ImGui.IsItemHovered(ctx)
        ImGui.DrawList_AddRectFilled(idl, ix, iy, ix + icon_sz, iy + icon_sz, C.bg_input, 6)
        if icon_entry and icon_entry.img then
          local pad = 3
          local box = icon_sz - pad * 2
          local iw, ih = icon_entry.w, icon_entry.h
          if iw > 0 and ih > 0 then
            local sc = math.min(box / iw, box / ih)
            local dw, dh = iw * sc, ih * sc
            ImGui.DrawList_AddImage(idl, icon_entry.img, ix + pad + (box - dw) * 0.5, iy + pad + (box - dh) * 0.5, ix + pad + (box + dw) * 0.5, iy + pad + (box + dh) * 0.5)
          else
            ImGui.DrawList_AddImage(idl, icon_entry.img, ix + pad, iy + pad, ix + icon_sz - pad, iy + icon_sz - pad)
          end
        else
          local cx, cy = ix + icon_sz * 0.5, iy + icon_sz * 0.5
          local pcol = icon_hov and C.text_primary or C.text_muted
          ImGui.DrawList_AddLine(idl, cx - 5, cy, cx + 5, cy, pcol, 1.5)
          ImGui.DrawList_AddLine(idl, cx, cy - 5, cx, cy + 5, pcol, 1.5)
        end
        ImGui.DrawList_AddRect(idl, ix, iy, ix + icon_sz, iy + icon_sz, icon_hov and C.accent or C.border, 6, 0, 1.0)
        if icon_hov then
          ImGui.SetTooltip(ctx, icon_entry and "Track Icon  |  Click to change  |  Right-click to clear" or "Click to set Track Icon...")
        end
        if ImGui.BeginPopupContextItem(ctx, "tr_icon_ctx") then
          if ImGui.MenuItem(ctx, "Set Track Icon...") then choose_track_icon() end
          if icon_str and icon_str ~= "" then
            if ImGui.MenuItem(ctx, "Remove Track Icon") then clear_track_icon() end
          end
          ImGui.EndPopup(ctx)
        end

        -- Stereo Peak Meter beside icon
        ImGui.SameLine(ctx, 0, 8)
        local mw = math.max(80, bw - icon_sz - 8)
        local mx, my = ImGui.GetCursorScreenPos(ctx)
        if ImGui.InvisibleButton(ctx, "##tr_meter", mw, icon_sz) then
          state.peak_l, state.peak_r = -60.0, -60.0
        end
        local m_hov = ImGui.IsItemHovered(ctx)

        local raw_l = reaper.Track_GetPeakInfo(tr, 0) or 0
        local raw_r = reaper.Track_GetPeakInfo(tr, 1) or 0
        local db_l = (raw_l > 0.00001) and math.max(-60.0, math.min(6.0, 20 * math.log(raw_l, 10))) or -60.0
        local db_r = (raw_r > 0.00001) and math.max(-60.0, math.min(6.0, 20 * math.log(raw_r, 10))) or -60.0
        state.meter_l = (db_l >= state.meter_l) and db_l or math.max(-60.0, state.meter_l - 1.6)
        state.meter_r = (db_r >= state.meter_r) and db_r or math.max(-60.0, state.meter_r - 1.6)
        if db_l > state.peak_l then state.peak_l = db_l end
        if db_r > state.peak_r then state.peak_r = db_r end

        ImGui.DrawList_AddRectFilled(idl, mx, my, mx + mw, my + icon_sz, C.bg_input, 6)
        ImGui.DrawList_AddRect(idl, mx, my, mx + mw, my + icon_sz, m_hov and C.text_muted or C.border, 6, 0, 1.0)

        local readout_w = 34
        local bar_x1 = mx + 6
        local bar_x2 = mx + mw - readout_w - 4
        local bar_w = math.max(20, bar_x2 - bar_x1)
        local function db_to_x(db)
          local norm = (math.max(-60.0, math.min(6.0, db)) + 60.0) / 66.0
          return bar_x1 + bar_w * norm
        end
        local x_yell = db_to_x(-12.0)
        local x_red  = db_to_x(-3.0)
        local x_zero = db_to_x(0.0)

        local function draw_bar(by1, by2, db, hold)
          ImGui.DrawList_AddRectFilled(idl, bar_x1, by1, bar_x2, by2, 0x1D1D24FF, 2)
          local vx = db_to_x(db)
          if vx > bar_x1 + 1 then
            local g2 = math.min(vx, x_yell)
            if g2 > bar_x1 then ImGui.DrawList_AddRectFilled(idl, bar_x1, by1, g2, by2, C.green, 1) end
            if vx > x_yell then
              local y2 = math.min(vx, x_red)
              ImGui.DrawList_AddRectFilled(idl, x_yell, by1, y2, by2, C.gold, 1)
            end
            if vx > x_red then
              ImGui.DrawList_AddRectFilled(idl, x_red, by1, vx, by2, C.red, 1)
            end
          end
          if hold > -59.5 then
            local hx = db_to_x(hold)
            local hcol = (hold >= 0.0) and C.red or C.text_primary
            ImGui.DrawList_AddLine(idl, hx, by1, hx, by2, hcol, 1.5)
          end
        end

        draw_bar(my + 6,  my + 15, state.meter_l, state.peak_l)
        draw_bar(my + 19, my + 28, state.meter_r, state.peak_r)
        ImGui.DrawList_AddLine(idl, x_zero, my + 4, x_zero, my + icon_sz - 4, 0xFFFFFF30, 1.0)

        local max_pk = math.max(state.peak_l, state.peak_r)
        local pk_txt = (max_pk <= -59.5) and "-inf" or string.format("%+.1f", max_pk)
        if font_small then ImGui.PushFont(ctx, font_small) end
        local ptw, pth = ImGui.CalcTextSize(ctx, pk_txt)
        local pk_col = (max_pk >= 0.0) and C.red or C.text_secondary
        ImGui.DrawList_AddText(idl, mx + mw - ptw - 5, my + (icon_sz - pth) * 0.5, pk_col, pk_txt)
        if font_small then ImGui.PopFont(ctx) end

        if m_hov then
          ImGui.SetTooltip(ctx, string.format("Stereo Peak Meter  |  Peak: %s dB\nClick to reset peak hold", pk_txt))
        end

        -- 2. SWS Track Color Swatches
        ImGui.Dummy(ctx, 0, 2)
        local cur_nat = reaper.GetTrackColor(tr)
        local cur_r, cur_g, cur_b = -1, -1, -1
        if cur_nat ~= 0 then cur_r, cur_g, cur_b = reaper.ColorFromNative(cur_nat) end

        local sw_count = #state.sws_colors
        local total_slots = sw_count + 1 -- +1 for reset swatch
        local sw_gap = 4
        local sw_sz = math.min(18, math.max(12, math.floor((bw - sw_gap * (total_slots - 1)) / total_slots)))

        for si, sc in ipairs(state.sws_colors) do
          if si > 1 then ImGui.SameLine(ctx, 0, sw_gap) end
          local sx, sy = ImGui.GetCursorScreenPos(ctx)
          if ImGui.InvisibleButton(ctx, "##sws_col_" .. si, sw_sz, sw_sz) then
            apply_sws_track_color(sc.r, sc.g, sc.b)
          end
          local sh = ImGui.IsItemHovered(ctx)
          local is_cur = (cur_r == sc.r and cur_g == sc.g and cur_b == sc.b)
          ImGui.DrawList_AddRectFilled(idl, sx, sy, sx + sw_sz, sy + sw_sz, sc.rgba, 3)
          if is_cur or sh then
            ImGui.DrawList_AddRect(idl, sx - 1, sy - 1, sx + sw_sz + 1, sy + sw_sz + 1, is_cur and C.text_primary or 0xFFFFFF99, 4, 0, 1.5)
          end
          if sh then ImGui.SetTooltip(ctx, string.format("SWS Color #%d  (#%02X%02X%02X)", si, sc.r, sc.g, sc.b)) end
        end

        -- Reset / default track color swatch
        ImGui.SameLine(ctx, 0, sw_gap)
        local rx, ry = ImGui.GetCursorScreenPos(ctx)
        if ImGui.InvisibleButton(ctx, "##sws_col_rst", sw_sz, sw_sz) then
          apply_sws_track_color(nil)
        end
        local rh = ImGui.IsItemHovered(ctx)
        ImGui.DrawList_AddRectFilled(idl, rx, ry, rx + sw_sz, ry + sw_sz, C.bg_elevated, 3)
        ImGui.DrawList_AddRect(idl, rx, ry, rx + sw_sz, ry + sw_sz, rh and C.text_primary or C.border, 3, 0, 1.0)
        ImGui.DrawList_AddLine(idl, rx + 3, ry + sw_sz - 3, rx + sw_sz - 3, ry + 3, C.text_muted, 1.2)
        if rh then ImGui.SetTooltip(ctx, "Reset to default track color") end

        -- 3. Track & Project Metadata
        ImGui.Dummy(ctx, 0, 2)
        local bpm = reaper.Master_GetTempo()
        local srate = math.floor(reaper.GetSetProjectInfo(0, "PROJECT_SRATE", 0, false))
        if srate <= 0 then srate = 48000 end
        local items_info = get_track_item_summary(tr)

        if font_small then ImGui.PushFont(ctx, font_small) end
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
        ImGui.Text(ctx, truncate_text("Items: " .. items_info, bw))
        ImGui.Text(ctx, truncate_text(string.format("Project: %.1f BPM  |  %d Hz", bpm, srate), bw))
        ImGui.PopStyleColor(ctx, 1)
        if font_small then ImGui.PopFont(ctx) end

        -- 4. Per-Track Notes (stored in track P_EXT:FXSidebar_Note)
        if state.note_tr ~= tr then
          state.note_tr = tr
          local _, ntxt = reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:FXSidebar_Note", "", false)
          state.note_buf = ntxt or ""
        end
        ImGui.Dummy(ctx, 0, 2)
        if font_small then ImGui.PushFont(ctx, font_small) end
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
        ImGui.Text(ctx, "Track Notes")
        ImGui.PopStyleColor(ctx, 1)
        if state.note_buf ~= "" then
          ImGui.SameLine(ctx, bw - 34)
          ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 4, 0)
          if ImGui.SmallButton(ctx, "Clear##clr_note") then
            state.note_buf = ""
            reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:FXSidebar_Note", "", true)
          end
          ImGui.PopStyleVar(ctx, 1)
        end
        if font_small then ImGui.PopFont(ctx) end

        local _, rem_h = ImGui.GetContentRegionAvail(ctx)
        local note_h = math.max(44, rem_h - 2)
        ImGui.PushStyleColor(ctx, ImGui.Col_FrameBg, C.bg_input)
        local nc, nv = ImGui.InputTextMultiline(ctx, "##tr_note", state.note_buf, bw, note_h)
        state.note_active = ImGui.IsItemActive(ctx)
        if state.note_active and ImGui.IsKeyPressed(ctx, ImGui.Key_Escape) then
          state.note_done = true
        end
        ImGui.PopStyleColor(ctx, 1)
        if nc then
          state.note_buf = nv
          reaper.GetSetMediaTrackInfo_String(tr, "P_EXT:FXSidebar_Note", nv, true)
        end
      end
    end

    ImGui.EndChild(ctx)
  end
  ImGui.PopStyleColor(ctx, 1)
  end

  -- Draggable horizontal splitter between track drawer and plugin browser
  ImGui.InvisibleButton(ctx, "##drawer_splitter", math.max(20, avail_w), 10)
  local sx, sy = ImGui.GetItemRectMin(ctx)
  local ex, ey = ImGui.GetItemRectMax(ctx)
  local ly = math.floor((sy + ey) * 0.5)
  local mx = (sx + ex) * 0.5
  local sp_hov = ImGui.IsItemHovered(ctx)
  local sp_act = ImGui.IsItemActive(ctx)

  if sp_hov or sp_act then
    ImGui.SetMouseCursor(ctx, ImGui.MouseCursor_ResizeNS)
  end

  if sp_hov and ImGui.IsMouseDoubleClicked(ctx, 0) then
    state.drawer_height = nil
    state.split_drag = nil
    reaper.DeleteExtState("FXSidebar", "drawer_height", true)
    set_toast("Drawer height reset to auto")
  else
    if ImGui.IsItemActivated(ctx) then
      local _, my = ImGui.GetMousePos(ctx)
      state.split_drag = {
        start_my = my,
        start_h = state.show_drawer and body_h or 0,
      }
    end
    if sp_act and state.split_drag and ImGui.IsMouseDragging(ctx, 0, 0.0) then
      local _, my = ImGui.GetMousePos(ctx)
      local target_h = state.split_drag.start_h + (my - state.split_drag.start_my)
      if not state.show_drawer then
        if target_h >= 20 then
          state.show_drawer = true
          state.drawer_height = math.max(36, math.min(max_h, target_h))
        end
      else
        state.drawer_height = math.max(36, math.min(max_h, target_h))
      end
    end
    if ImGui.IsItemDeactivated(ctx) then
      if state.drawer_height then
        reaper.SetExtState("FXSidebar", "drawer_height", tostring(math.floor(state.drawer_height + 0.5)), true)
      end
      state.split_drag = nil
    end
    if sp_hov and not sp_act then
      ImGui.SetTooltip(ctx, "Drag to resize  |  Double-click for auto height")
    end
  end

  if sp_hov or sp_act then
    ImGui.DrawList_AddLine(dl, sx, ly, ex, ly, C.accent, 2.0)
    ImGui.DrawList_AddRectFilled(dl, mx - 18, ly - 1.5, mx + 18, ly + 1.5, C.accent_text, 1.5)
  else
    ImGui.DrawList_AddLine(dl, sx, ly, ex, ly, C.border, 1.0)
    ImGui.DrawList_AddRectFilled(dl, mx - 14, ly - 1, mx + 14, ly + 1, C.text_muted, 1.0)
  end
end

--------------------------------------------------------------------------------
-- Main Loop
--------------------------------------------------------------------------------
local last_focus_release = 0
local function release_focus_to_arrange()
  if not reaper.JS_Window_SetFocus or not reaper.GetMainHwnd then return false end
  local now = reaper.time_precise()
  if now - last_focus_release < 0.05 then return true end
  last_focus_release = now
  local main = reaper.GetMainHwnd()
  local arrange = reaper.JS_Window_FindChildByID and reaper.JS_Window_FindChildByID(main, 1000) or nil
  reaper.JS_Window_SetFocus(arrange or main)
  return true
end

local function loop()
  state.loads_this_frame = 0
  state.hover_item = nil
  state.note_active = false
  state.note_done = false
  step_capture()

  local cur_proj = reaper.EnumProjects(-1, "")
  if cur_proj ~= state.last_proj then
    state.last_proj = cur_proj
    load_toolboxes()
  end

  push_theme()
  if font_main then ImGui.PushFont(ctx, font_main) end

  ImGui.SetNextWindowSize(ctx, 270, 740, ImGui.Cond_FirstUseEver)
  local visible, open = ImGui.Begin(ctx, "FX Sidebar", true, ImGui.WindowFlags_NoCollapse)
  if visible then
    local avail_w = ImGui.GetContentRegionAvail(ctx)
    local win_x, win_y = ImGui.GetWindowPos(ctx)
    local win_w, win_h = ImGui.GetWindowSize(ctx)

    -- 1. Selected Track Banner
    draw_track_banner()

    -- 1b. First-run Auto-Start Prompt Banner
    if state.autostart_prompt then
      ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, C.bg_surface)
      ImGui.PushStyleColor(ctx, ImGui.Col_Border, C.accent)
      if ImGui.BeginChild(ctx, "AutoStartPrompt", 0, 56, ImGui.ChildFlags_Border) then
        if font_small then ImGui.PushFont(ctx, font_small) end
        ImGui.Text(ctx, "Run FX Sidebar automatically on REAPER start?")
        if font_small then ImGui.PopFont(ctx) end

        ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.accent_soft)
        ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, C.accent_hov)
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.accent_text)
        if ImGui.SmallButton(ctx, "Yes, Auto-Start") then
          local ok, err = set_autostart_enabled(true)
          if ok then
            state.autostart_enabled = true
            set_toast("Added to REAPER startup")
          else
            set_toast(err or "Failed to update __startup.lua")
          end
          state.autostart_prompt = false
          reaper.SetExtState("FXSidebar", "autostart_prompted", "1", true)
        end
        ImGui.PopStyleColor(ctx, 3)

        ImGui.SameLine(ctx, 0, 6)
        ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.bg_elevated)
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_secondary)
        if ImGui.SmallButton(ctx, "Not Now") then
          state.autostart_prompt = false
          reaper.SetExtState("FXSidebar", "autostart_prompted", "1", true)
        end
        ImGui.PopStyleColor(ctx, 2)

        ImGui.EndChild(ctx)
      end
      ImGui.PopStyleColor(ctx, 2)
      ImGui.Dummy(ctx, 0, 3)
    end

    -- 2. Current Track FX & Info Drawer (top section)
    draw_bottom_drawer()

    -- 3. Recessed Search Input (DaVinci Resolve style)
    local search_w = avail_w - (state.search ~= "" and 26 or 0)
    ImGui.SetNextItemWidth(ctx, search_w)
    ImGui.PushStyleColor(ctx, ImGui.Col_FrameBg, C.bg_input)
    local sc, sv = ImGui.InputTextWithHint(ctx, "##sb_search", "Search effects & instruments...", state.search)
    local search_active = ImGui.IsItemActive(ctx)
    local search_done = search_active and (
      ImGui.IsKeyPressed(ctx, ImGui.Key_Enter) or
      ImGui.IsKeyPressed(ctx, ImGui.Key_KeypadEnter) or
      ImGui.IsKeyPressed(ctx, ImGui.Key_Escape)
    )
    ImGui.PopStyleColor(ctx, 1)
    if sc then state.search = sv end
    if state.search ~= "" then
      ImGui.SameLine(ctx, 0, 4)
      ImGui.PushStyleColor(ctx, ImGui.Col_Button, 0x00000000)
      if ImGui.Button(ctx, "x##clr", 22, 0) then state.search = "" end
      ImGui.PopStyleColor(ctx, 1)
    end

    -- 3. Segmented Category Tabs (All | FX | Inst | Fav)
    ImGui.Dummy(ctx, 0, 2)
    local tabs = {
      { id = "all",  label = "All"  },
      { id = "fx",   label = "FX"   },
      { id = "inst", label = "Inst" },
      { id = "fav",  label = "Fav"  },
    }
    local tab_w = (avail_w - 6 * (#tabs - 1)) / #tabs
    ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 0, 5)
    for i, t in ipairs(tabs) do
      if i > 1 then ImGui.SameLine(ctx, 0, 6) end
      local on = (state.tab == t.id)
      ImGui.PushStyleColor(ctx, ImGui.Col_Button,        on and C.accent_soft or C.bg_surface)
      ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, on and C.accent_hov or C.bg_hover)
      ImGui.PushStyleColor(ctx, ImGui.Col_Text,          on and C.accent_text or C.text_secondary)
      if ImGui.Button(ctx, t.label .. "##tab_" .. t.id, tab_w, 0) then
        state.tab = t.id
      end
      ImGui.PopStyleColor(ctx, 3)
    end
    ImGui.PopStyleVar(ctx, 1)

    -- 4. Toolbox Combo + List/Grid Toggle + Restart Script (R) + Actions Menu (...)
    ImGui.Dummy(ctx, 0, 2)
    local mode_w = 40
    local reload_w = 24
    local menu_w = 26
    local combo_w = avail_w - (mode_w + reload_w + menu_w + 15)
    ImGui.SetNextItemWidth(ctx, combo_w)
    local tb_preview = state.active_toolbox and ("Toolbox: " .. state.active_toolbox) or "Toolbox: All"
    if ImGui.BeginCombo(ctx, "##sb_tb", tb_preview) then
      if ImGui.Selectable(ctx, "All (Default)", state.active_toolbox == nil) then
        state.active_toolbox = nil
        reaper.SetProjExtState(0, "FXOrganizer", "toolbox", "")
      end
      for _, tb in ipairs(state.toolboxes) do
        if ImGui.Selectable(ctx, tb.name, state.active_toolbox == tb.name) then
          state.active_toolbox = tb.name
          reaper.SetProjExtState(0, "FXOrganizer", "toolbox", tb.name)
        end
      end
      ImGui.EndCombo(ctx)
    end

    ImGui.SameLine(ctx, 0, 5)
    local is_grid = (state.view_mode == "grid")
    ImGui.PushStyleColor(ctx, ImGui.Col_Button,        is_grid and C.accent_soft or C.bg_surface)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, is_grid and C.accent_hov or C.bg_hover)
    ImGui.PushStyleColor(ctx, ImGui.Col_Text,          is_grid and C.accent_text or C.text_secondary)
    if ImGui.Button(ctx, is_grid and "Grid" or "List", mode_w, 0) then
      state.view_mode = is_grid and "list" or "grid"
      reaper.SetExtState("FXSidebar", "view_mode", state.view_mode, true)
      if state.view_mode == "grid" then
        local kept = false
        for k, v in pairs(state.expanded) do
          if v and not kept then
            kept = true
          else
            state.expanded[k] = false
          end
        end
      end
    end
    if ImGui.IsItemHovered(ctx) then
      ImGui.SetTooltip(ctx, is_grid and "Switch to List View" or "Switch to Thumbnail Gallery")
    end
    ImGui.PopStyleColor(ctx, 3)

    ImGui.SameLine(ctx, 0, 5)
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.bg_surface)
    ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_secondary)
    if ImGui.Button(ctx, "##reload_script", reload_w, 0) then
      restart_script()
    end
    local r_hov = ImGui.IsItemHovered(ctx)
    if r_hov then
      ImGui.SetTooltip(ctx, "Reload FX Sidebar (restart script to apply updates)")
    end
    do
      local rx1, ry1 = ImGui.GetItemRectMin(ctx)
      local rx2, ry2 = ImGui.GetItemRectMax(ctx)
      local rcx, rcy = (rx1 + rx2) * 0.5, (ry1 + ry2) * 0.5
      local rdl = ImGui.GetWindowDrawList(ctx)
      local rcol = r_hov and C.text_primary or C.text_secondary
      local rad = 5.0
      ImGui.DrawList_PathClear(rdl)
      ImGui.DrawList_PathArcTo(rdl, rcx, rcy, rad, 0.45, 5.45, 16)
      ImGui.DrawList_PathStroke(rdl, rcol, 0, 1.6)
      local tip_a = 5.45
      local tx = rcx + math.cos(tip_a) * rad
      local ty = rcy + math.sin(tip_a) * rad
      ImGui.DrawList_AddTriangleFilled(rdl, tx + 2.2, ty + 1.8, tx - 3.0, ty + 0.5, tx + 0.2, ty - 3.2, rcol)
    end

    ImGui.SameLine(ctx, 0, 5)
    if ImGui.Button(ctx, "...##sb_menu", menu_w, 0) then
      ImGui.OpenPopup(ctx, "SidebarToolsMenu")
    end
    ImGui.PopStyleColor(ctx, 2)

    local active_tb = get_toolbox_by_name(state.active_toolbox)
    if ImGui.BeginPopup(ctx, "SidebarToolsMenu") then
      if ImGui.MenuItem(ctx, "Create Smart Folder...") then
        state.sf_edit = { orig_name = nil, name = "", query = "", open_req = true }
      end
      if ImGui.MenuItem(ctx, "Snapshot Track FX...") then
        open_snapshot_fx_dialog()
      end
      if ImGui.MenuItem(ctx, "Hover Preview in List", nil, state.hover_preview) then
        state.hover_preview = not state.hover_preview
        reaper.SetExtState("FXSidebar", "hover_preview", state.hover_preview and "1" or "0", true)
      end
      if ImGui.MenuItem(ctx, "Run on REAPER Startup", nil, state.autostart_enabled) then
        local target = not state.autostart_enabled
        local ok, err = set_autostart_enabled(target)
        if ok then
          state.autostart_enabled = target
          state.autostart_prompt = false
          reaper.SetExtState("FXSidebar", "autostart_prompted", "1", true)
          set_toast(target and "Added to REAPER startup" or "Removed from REAPER startup")
        else
          set_toast(err or "Failed to update __startup.lua")
        end
      end
      ImGui.Separator(ctx)
      if ImGui.MenuItem(ctx, "Capture Missing Thumbnails (Manual)...") then
        local missing = {}
        for _, p in ipairs(get_visible_list(active_tb)) do
          if not find_thumbnail_path(p) then missing[#missing + 1] = p end
        end
        queue_capture(missing, true)
      end
      if ImGui.MenuItem(ctx, "Capture Missing Thumbnails (Auto)") then
        local missing = {}
        for _, p in ipairs(get_visible_list(active_tb)) do
          if not find_thumbnail_path(p) then missing[#missing + 1] = p end
        end
        queue_capture(missing, false)
      end
      if ImGui.MenuItem(ctx, "Refresh Library") then
        load_library()
        set_toast("Refreshed library")
      end
      if ImGui.MenuItem(ctx, "Restart Script") then
        restart_script()
      end
      ImGui.Separator(ctx)
      if ImGui.MenuItem(ctx, "Open FX Organizer...") then
        launch_organizer()
      end
      ImGui.EndPopup(ctx)
    end

    ImGui.Dummy(ctx, 0, 3)
    ImGui.Separator(ctx)

    -- Compute bottom reserve height (toast / capture controls only; track drawer is at top)
    local has_toast = (state.status_msg ~= "" and reaper.time_precise() < state.status_timer)
    local bottom_reserve = 0
    if state.cap then
      bottom_reserve = state.cap.manual and 62 or 28
    elseif has_toast then
      bottom_reserve = 20
    end

    -- 5. Scrollable Browser Area (List Mode or Gallery Grid Mode)
    local q = trim(state.search):lower()

    if ImGui.BeginChild(ctx, "FXTree", 0, -bottom_reserve, 0) then
      if state.view_mode == "grid" then
        -- Gallery Mode: respects expanded folder or flat filtered view
        if q ~= "" then
          local hits = get_visible_list(active_tb)
          if #hits == 0 then
            ImGui.Dummy(ctx, 0, 12)
            ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
            ImGui.Text(ctx, "  No matching plugins")
            ImGui.PopStyleColor(ctx, 1)
          else
            draw_gallery_grid(hits)
          end
        else
          local shown_any_folder = false
          for sidx, sf in ipairs(state.smart_folders) do
            local sfitems = get_smart_folder_items(sf.query, active_tb)
            if #sfitems > 0 then
              shown_any_folder = true
              local key = "sf:" .. sf.name
              local is_open = state.expanded[key] == true
              if draw_folder_header("gsf_" .. sidx, sf.name, #sfitems, is_open, sfitems, sf) then
                for k in pairs(state.expanded) do state.expanded[k] = false end
                state.expanded[key] = not is_open
              end
              if is_open then
                draw_gallery_grid(sfitems)
                ImGui.Dummy(ctx, 0, 4)
              end
            end
          end

          for fidx, fld in ipairs(state.folders) do
            if not active_tb or active_tb.folder_set[fld.name] then
              local fitems = {}
              for _, p in ipairs(fld.items) do
                if matches_tab_and_tb(p, active_tb) then fitems[#fitems + 1] = p end
              end
              if #fitems > 0 then
                shown_any_folder = true
                local is_open = state.expanded[fld.name] == true
                if draw_folder_header("gf_" .. fidx, fld.name, #fitems, is_open, fitems) then
                  for k in pairs(state.expanded) do state.expanded[k] = false end
                  state.expanded[fld.name] = not is_open
                end
                if is_open then
                  draw_gallery_grid(fitems)
                  ImGui.Dummy(ctx, 0, 4)
                end
              end
            end
          end

          local all_vis = get_visible_list(active_tb)
          if #all_vis > 0 then
            if not shown_any_folder and state.expanded["__all"] == nil then
              state.expanded["__all"] = true
            end
            local is_open = state.expanded["__all"] == true
            local title = (state.tab == "inst" and "All Instruments") or (state.tab == "fx" and "All FX") or (state.tab == "fav" and "All Favorites") or "All Visible"
            if draw_folder_header("g_all", title, #all_vis, is_open, all_vis) then
              for k in pairs(state.expanded) do state.expanded[k] = false end
              state.expanded["__all"] = not is_open
            end
            if is_open then
              draw_gallery_grid(all_vis)
            end
          end
        end
      else
        -- List Mode
        if q ~= "" then
          local hits = get_visible_list(active_tb)
          if #hits == 0 then
            ImGui.Dummy(ctx, 0, 12)
            ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
            ImGui.Text(ctx, "  No matching plugins")
            ImGui.PopStyleColor(ctx, 1)
          else
            for idx, p in ipairs(hits) do
              draw_plugin_row("s_" .. idx, p, 4, true)
            end
          end
        else
          if #state.recent > 0 and state.tab == "all" then
            local rec_items = {}
            for _, id in ipairs(state.recent) do
              local p = state.by_ident[id]
              if p and matches_tab_and_tb(p, active_tb) then rec_items[#rec_items + 1] = p end
            end
            if #rec_items > 0 then
              local is_open = state.expanded["__recent"] == true
              if draw_folder_header("__recent", "Recent", #rec_items, is_open, rec_items) then
                state.expanded["__recent"] = not is_open
              end
              if is_open then
                for i, p in ipairs(rec_items) do
                  draw_plugin_row("rec_" .. i, p, 14, false)
                end
              end
            end
          end

          local shown_any_folder = false
          for sidx, sf in ipairs(state.smart_folders) do
            local sfitems = get_smart_folder_items(sf.query, active_tb)
            if #sfitems > 0 then
              shown_any_folder = true
              local key = "sf:" .. sf.name
              local is_open = state.expanded[key] == true
              if draw_folder_header("sf_" .. sidx, sf.name, #sfitems, is_open, sfitems, sf) then
                state.expanded[key] = not is_open
              end
              if is_open then
                for pidx, p in ipairs(sfitems) do
                  draw_plugin_row("sf" .. sidx .. "_" .. pidx, p, 14, false)
                end
              end
            end
          end

          for fidx, fld in ipairs(state.folders) do
            if not active_tb or active_tb.folder_set[fld.name] then
              local fitems = {}
              for _, p in ipairs(fld.items) do
                if matches_tab_and_tb(p, active_tb) then fitems[#fitems + 1] = p end
              end
              if #fitems > 0 then
                shown_any_folder = true
                local is_open = state.expanded[fld.name] == true
                if draw_folder_header("f_" .. fidx, fld.name, #fitems, is_open, fitems) then
                  state.expanded[fld.name] = not is_open
                end
                if is_open then
                  for pidx, p in ipairs(fitems) do
                    draw_plugin_row("f" .. fidx .. "_" .. pidx, p, 14, false)
                  end
                end
              end
            end
          end

          local all_vis = get_visible_list(active_tb)
          if #all_vis > 0 then
            if not shown_any_folder and state.expanded["__all"] == nil then
              state.expanded["__all"] = true
            end
            local is_open = state.expanded["__all"] == true
            local title = (state.tab == "inst" and "All Instruments") or (state.tab == "fx" and "All FX") or (state.tab == "fav" and "All Favorites") or "All Visible"
            if draw_folder_header("__all", title, #all_vis, is_open, all_vis) then
              state.expanded["__all"] = not is_open
            end
            if is_open then
              for idx, p in ipairs(all_vis) do
                draw_plugin_row("all_" .. idx, p, 14, false)
              end
            end
          end
        end
      end

      ImGui.EndChild(ctx)
    end

    -- 6. Toast / Capture Progress & Manual Capture Controls
    if state.cap then
      local cap = state.cap
      if cap.manual then
        local cur_p = cap.queue[math.min(cap.idx, #cap.queue)]
        local pname = cur_p and cur_p.name or "Plugin"
        ImGui.PushStyleColor(ctx, ImGui.Col_ChildBg, C.bg_elevated)
        ImGui.PushStyleColor(ctx, ImGui.Col_Border, C.accent)
        if ImGui.BeginChild(ctx, "ManualCapBar", 0, 58, ImGui.ChildFlags_Border, ImGui.WindowFlags_NoScrollbar | ImGui.WindowFlags_NoScrollWithMouse) then
          local cw = ImGui.GetContentRegionAvail(ctx)
          if font_small then ImGui.PushFont(ctx, font_small) end
          ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.gold)
          local hdr = (cap.phase == "manual_wait")
            and string.format("Ready (%d/%d): %s", math.min(cap.idx, #cap.queue), #cap.queue, pname)
            or  string.format("Capturing (%d/%d): %s...", math.min(cap.idx, #cap.queue), #cap.queue, pname)
          ImGui.Text(ctx, truncate_text(hdr, cw))
          ImGui.PopStyleColor(ctx, 1)

          ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 8, 3)
          local multi = (#cap.queue > 1)
          local cancel_w = 54
          local skip_w = multi and 44 or 0
          local now_w = math.max(70, cw - cancel_w - (multi and (skip_w + 8) or 4))

          ImGui.PushStyleColor(ctx, ImGui.Col_Button,        (cap.phase == "manual_wait") and C.accent or C.bg_surface)
          ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, (cap.phase == "manual_wait") and C.accent_hov or C.bg_surface)
          ImGui.PushStyleColor(ctx, ImGui.Col_Text,          C.text_primary)
          if ImGui.Button(ctx, (cap.phase == "manual_wait") and "Capture Now##cap_now" or "Wait...##cap_now", now_w, 0) then
            trigger_capture_now()
          end
          ImGui.PopStyleColor(ctx, 3)

          if multi then
            ImGui.SameLine(ctx, 0, 4)
            if ImGui.Button(ctx, "Skip##cap_skip", skip_w, 0) then
              skip_capture()
            end
          end

          ImGui.SameLine(ctx, 0, 4)
          if ImGui.Button(ctx, "Cancel##cap_cancel", cancel_w, 0) then
            cancel_capture()
          end
          ImGui.PopStyleVar(ctx, 1)
          if font_small then ImGui.PopFont(ctx) end
          ImGui.EndChild(ctx)
        end
        ImGui.PopStyleColor(ctx, 2)
      else
        if font_small then ImGui.PushFont(ctx, font_small) end
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.gold)
        ImGui.Text(ctx, string.format(" Capturing %d/%d...", math.min(cap.idx, #cap.queue), #cap.queue))
        ImGui.PopStyleColor(ctx, 1)
        ImGui.SameLine(ctx, 0, 8)
        ImGui.PushStyleVar(ctx, ImGui.StyleVar_FramePadding, 6, 2)
        if ImGui.SmallButton(ctx, "Cancel##cap_abort") then
          cancel_capture()
        end
        ImGui.PopStyleVar(ctx, 1)
        if font_small then ImGui.PopFont(ctx) end
      end
    elseif has_toast then
      if font_small then ImGui.PushFont(ctx, font_small) end
      ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.green)
      ImGui.Text(ctx, " " .. state.status_msg)
      ImGui.PopStyleColor(ctx, 1)
      if font_small then ImGui.PopFont(ctx) end
    end

    -- 7. Active Drag-and-Drop Tooltip & Drop Execution
    handle_drag_and_drop()

    -- 7b. Set Plugin Alias Popup
    if state.alias_edit then
      if state.alias_edit.open_req then
        ImGui.OpenPopup(ctx, "SetAliasPopup")
        state.alias_edit.open_req = false
      end
      if ImGui.BeginPopup(ctx, "SetAliasPopup") then
        ImGui.Text(ctx, "Alias for: " .. state.alias_edit.name)
        ImGui.SetNextItemWidth(ctx, 210)
        if ImGui.IsWindowAppearing and ImGui.IsWindowAppearing(ctx) then
          local skf = rawget(ImGui, "SetKeyboardFocusHere")
          if skf then skf(ctx, 0) end
        end
        local ac, av = ImGui.InputTextWithHint(ctx, "##alias_inp", "Custom display name...", state.alias_edit.buf or "")
        if ac then state.alias_edit.buf = av end
        local enter_hit = ImGui.IsKeyPressed(ctx, ImGui.Key_Enter) or ImGui.IsKeyPressed(ctx, ImGui.Key_KeypadEnter)
        if ImGui.Button(ctx, "Save", 64, 0) or enter_hit then
          local cleaned = trim(state.alias_edit.buf or "")
          if cleaned == "" or cleaned == state.alias_edit.name then
            state.aliases[state.alias_edit.ident] = nil
          else
            state.aliases[state.alias_edit.ident] = cleaned
          end
          save_meta()
          set_toast("Saved alias")
          state.alias_edit = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.SameLine(ctx, 0, 6)
        if ImGui.Button(ctx, "Clear", 64, 0) then
          state.aliases[state.alias_edit.ident] = nil
          save_meta()
          set_toast("Cleared alias")
          state.alias_edit = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.SameLine(ctx, 0, 6)
        if ImGui.Button(ctx, "Cancel", 64, 0) then
          state.alias_edit = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.EndPopup(ctx)
      else
        state.alias_edit = nil
      end
    end

    -- 7c. Smart Folder Create/Edit Popup
    if state.sf_edit then
      if state.sf_edit.open_req then
        ImGui.OpenPopup(ctx, "SmartFolderPopup")
        state.sf_edit.open_req = false
      end
      if ImGui.BeginPopup(ctx, "SmartFolderPopup") then
        ImGui.Text(ctx, state.sf_edit.orig_name and "Edit Smart Folder" or "New Smart Folder")
        ImGui.SetNextItemWidth(ctx, 230)
        local nc, nv = ImGui.InputTextWithHint(ctx, "##sf_name", "Folder name...", state.sf_edit.name or "")
        if nc then state.sf_edit.name = nv end
        ImGui.SetNextItemWidth(ctx, 230)
        local qc, qv = ImGui.InputTextWithHint(ctx, "##sf_query", "e.g. comp and not multi", state.sf_edit.query or "")
        if qc then state.sf_edit.query = qv end
        local hits = get_smart_folder_items(state.sf_edit.query, active_tb)
        if font_small then ImGui.PushFont(ctx, font_small) end
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, #hits > 0 and C.green or C.text_muted)
        ImGui.Text(ctx, string.format("Matches: %d plugins  (supports: and, or, not, ())", #hits))
        ImGui.PopStyleColor(ctx, 1)
        if font_small then ImGui.PopFont(ctx) end

        local enter_hit = ImGui.IsKeyPressed(ctx, ImGui.Key_Enter) or ImGui.IsKeyPressed(ctx, ImGui.Key_KeypadEnter)
        if ImGui.Button(ctx, "Save##sf_save", 64, 0) or enter_hit then
          local sn = trim(state.sf_edit.name or "")
          local sq = trim(state.sf_edit.query or "")
          if sn ~= "" and sq ~= "" then
            local replaced = false
            for _, sf in ipairs(state.smart_folders) do
              if sf.name == (state.sf_edit.orig_name or sn) then
                sf.name = sn
                sf.query = sq
                replaced = true
                break
              end
            end
            if not replaced then
              state.smart_folders[#state.smart_folders + 1] = { name = sn, query = sq }
            end
            table.sort(state.smart_folders, function(a, b) return a.name:lower() < b.name:lower() end)
            save_meta()
            set_toast("Saved smart folder: " .. sn)
            state.sf_edit = nil
            ImGui.CloseCurrentPopup(ctx)
          end
        end
        ImGui.SameLine(ctx, 0, 6)
        if state.sf_edit and state.sf_edit.orig_name then
          if ImGui.Button(ctx, "Delete##sf_del", 64, 0) then
            for i = #state.smart_folders, 1, -1 do
              if state.smart_folders[i].name == state.sf_edit.orig_name then
                table.remove(state.smart_folders, i)
              end
            end
            save_meta()
            set_toast("Deleted smart folder")
            state.sf_edit = nil
            ImGui.CloseCurrentPopup(ctx)
          end
          ImGui.SameLine(ctx, 0, 6)
        end
        if ImGui.Button(ctx, "Cancel##sf_can", 64, 0) then
          state.sf_edit = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.EndPopup(ctx)
      else
        state.sf_edit = nil
      end
    end

    -- 7d. Snapshot Track FX Popup
    if state.snap_fx_dlg then
      if state.snap_fx_dlg.open_req then
        ImGui.OpenPopup(ctx, "SnapshotFXPopup")
        state.snap_fx_dlg.open_req = false
      end
      if ImGui.BeginPopup(ctx, "SnapshotFXPopup") then
        ImGui.Text(ctx, "Snapshot Track FX")
        ImGui.Separator(ctx)
        for i, it in ipairs(state.snap_fx_dlg.items) do
          local c, v = ImGui.Checkbox(ctx, it.plugin.name .. "##snfx_" .. i, it.checked)
          if c then it.checked = v end
          ImGui.SameLine(ctx, 0, 8)
          if font_small then ImGui.PushFont(ctx, font_small) end
          ImGui.PushStyleColor(ctx, ImGui.Col_Text, it.has_img and C.green or C.gold)
          ImGui.Text(ctx, it.has_img and "[OK]" or "[Missing]")
          ImGui.PopStyleColor(ctx, 1)
          if font_small then ImGui.PopFont(ctx) end
        end
        ImGui.Separator(ctx)
        if ImGui.SmallButton(ctx, "Missing Only") then
          for _, it in ipairs(state.snap_fx_dlg.items) do it.checked = not it.has_img end
        end
        ImGui.SameLine(ctx, 0, 6)
        if ImGui.SmallButton(ctx, "All") then
          for _, it in ipairs(state.snap_fx_dlg.items) do it.checked = true end
        end
        ImGui.Dummy(ctx, 0, 2)
        local chosen = {}
        for _, it in ipairs(state.snap_fx_dlg.items) do
          if it.checked then chosen[#chosen + 1] = it end
        end
        if ImGui.Button(ctx, string.format("Snap Auto (%d)", #chosen), 95, 0) and #chosen > 0 then
          queue_track_capture(chosen, false)
          state.snap_fx_dlg = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.SameLine(ctx, 0, 6)
        if ImGui.Button(ctx, "Manual", 64, 0) and #chosen > 0 then
          queue_track_capture(chosen, true)
          state.snap_fx_dlg = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.SameLine(ctx, 0, 6)
        if ImGui.Button(ctx, "Cancel##sn_can", 60, 0) then
          state.snap_fx_dlg = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.EndPopup(ctx)
      else
        state.snap_fx_dlg = nil
      end
    end

    -- 7e. Capture Crash Recovery Popup
    if state.crash_recover then
      if state.crash_recover.open_req then
        ImGui.OpenPopup(ctx, "CrashRecoverPopup")
        state.crash_recover.open_req = false
      end
      if ImGui.BeginPopup(ctx, "CrashRecoverPopup") then
        ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.gold)
        ImGui.Text(ctx, "Previous thumbnail capture interrupted:")
        ImGui.PopStyleColor(ctx, 1)
        ImGui.Text(ctx, state.crash_recover.name)
        ImGui.Dummy(ctx, 0, 2)
        if ImGui.Button(ctx, "Skip in Bulk Auto", 126, 0) then
          state.cap_skip_set[state.crash_recover.ident] = true
          save_meta()
          set_toast("Marked skip: " .. state.crash_recover.name)
          state.crash_recover = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.SameLine(ctx, 0, 6)
        if ImGui.Button(ctx, "Ignore", 70, 0) then
          state.crash_recover = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.EndPopup(ctx)
      else
        state.crash_recover = nil
      end
    end

    -- 7f. Save Track FX Preset Popup
    if state.preset_save_dlg then
      if state.preset_save_dlg.open_req then
        ImGui.OpenPopup(ctx, "SavePresetPopup")
        state.preset_save_dlg.open_req = false
      end
      if ImGui.BeginPopup(ctx, "SavePresetPopup") then
        ImGui.Text(ctx, "Save FX Preset (.RfxChain)")
        ImGui.SetNextItemWidth(ctx, 220)
        local pc, pv = ImGui.InputTextWithHint(ctx, "##preset_name", "e.g. Woodchester Piano", state.preset_save_dlg.name or "")
        if pc then state.preset_save_dlg.name = pv end
        local enter_hit = ImGui.IsKeyPressed(ctx, ImGui.Key_Enter) or ImGui.IsKeyPressed(ctx, ImGui.Key_KeypadEnter)
        if ImGui.Button(ctx, "Save##pr_save", 68, 0) or enter_hit then
          local ok, res = save_track_fx_preset(state.preset_save_dlg.tr, state.preset_save_dlg.idx, state.preset_save_dlg.name)
          if ok then
            set_toast("Saved preset: " .. res)
          else
            set_toast(res or "Failed to save preset")
          end
          state.preset_save_dlg = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.SameLine(ctx, 0, 6)
        if ImGui.Button(ctx, "Cancel##pr_can", 68, 0) then
          state.preset_save_dlg = nil
          ImGui.CloseCurrentPopup(ctx)
        end
        ImGui.EndPopup(ctx)
      else
        state.preset_save_dlg = nil
      end
    end

    -- 8. Pass Space & REAPER shortcuts through whenever not typing in Search or Notes
    local popup_open = ImGui.IsPopupOpen(ctx, "", ImGui.PopupFlags_AnyPopupId)
    local win_focused = ImGui.IsWindowFocused(ctx, ImGui.FocusedFlags_RootAndChildWindows)
    local want_kbd = (search_active and not search_done) or (state.note_active and not state.note_done) or popup_open
    local want_kbd_fn = rawget(ImGui, "SetNextFrameWantCaptureKeyboard")
    if want_kbd_fn then
      want_kbd_fn(ctx, want_kbd)
    end

    local any_active = ImGui.IsAnyItemActive(ctx)
    local mouse_down = ImGui.IsAnyMouseDown(ctx)
    local grace_ok = reaper.time_precise() > (state.fx_focus_grace or 0)

    if search_done or state.note_done then
      release_focus_to_arrange()
    elseif win_focused and not want_kbd and not any_active and not mouse_down and not state.cap and grace_ok then
      if not release_focus_to_arrange() then
        if ImGui.IsKeyPressed(ctx, ImGui.Key_Space, false) then
          reaper.Main_OnCommand(40044, 0)
        end
      end
    end

    ImGui.End(ctx)

    -- 9. Side-anchored Non-Interactive List Hover Preview Window
    if state.hover_item and not state.drag_plugin and not state.drag_track_fx then
      local hp = state.hover_item.p
      local he = state.hover_item.entry
      local max_w, max_h = 260, 170
      local iw, ih = he.w, he.h
      local dw, dh = max_w, 140
      if iw > 0 and ih > 0 then
        local sc = math.min(max_w / iw, max_h / ih, 1.0)
        dw = math.max(96, math.floor(iw * sc))
        dh = math.max(60, math.floor(ih * sc))
      end
      ImGui.SetNextWindowPos(ctx, win_x + win_w + 8, math.max(win_y, state.hover_item.row_y - 24), ImGui.Cond_Always)
      ImGui.PushStyleColor(ctx, ImGui.Col_WindowBg, C.bg_elevated)
      ImGui.PushStyleColor(ctx, ImGui.Col_Border, C.accent)
      ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowBorderSize, 1)
      ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowRounding, 8)
      ImGui.PushStyleVar(ctx, ImGui.StyleVar_WindowPadding, 8, 8)
      local hflags = ImGui.WindowFlags_NoInputs
        | ImGui.WindowFlags_NoFocusOnAppearing
        | ImGui.WindowFlags_NoNav
        | ImGui.WindowFlags_NoTitleBar
        | ImGui.WindowFlags_NoResize
        | ImGui.WindowFlags_NoMove
        | ImGui.WindowFlags_NoSavedSettings
        | ImGui.WindowFlags_AlwaysAutoResize
      local hvis = ImGui.Begin(ctx, "##FXSidebarHoverPreview", nil, hflags)
      if hvis then
        local ix, iy = ImGui.GetCursorScreenPos(ctx)
        local pdl = ImGui.GetWindowDrawList(ctx)
        ImGui.DrawList_AddRectFilled(pdl, ix, iy, ix + dw, iy + dh, 0x121216FF, 4)
        ImGui.DrawList_AddImage(pdl, he.img, ix, iy, ix + dw, iy + dh)
        ImGui.Dummy(ctx, dw, dh)
        if font_small then ImGui.PushFont(ctx, font_small) end
        local hdname = get_display_name(hp)
        ImGui.Text(ctx, hdname ~= hp.name and (hdname .. " (" .. hp.name .. ")") or hp.name)
        if hp.developer ~= "" then
          ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.text_muted)
          ImGui.Text(ctx, hp.developer .. "  [" .. hp.format .. "]")
          ImGui.PopStyleColor(ctx, 1)
        end
        if font_small then ImGui.PopFont(ctx) end
        ImGui.End(ctx)
      end
      ImGui.PopStyleVar(ctx, 3)
      ImGui.PopStyleColor(ctx, 2)
    end
  end

  if font_main then ImGui.PopFont(ctx) end
  pop_theme()

  if open then
    reaper.defer(loop)
  else
    cleanup_capture_track()
  end
end

reaper.atexit(cleanup_capture_track)
reaper.defer(loop)
