-- Temporary game settings only. Per-character storage keeps pending restores
-- outside the account files exchanged by Desktop and the local launcher.
local WC = _G.WowCompanion
local settings = {}
WC.sessionSettings = settings
local allowed = {
    GamePadEnable = true, InputDeviceInterfaceStyle = true, gxCursor = true, chatStyle = true,
    autoRangedCombat = true, SoftTargetIconGameObject = true, SoftTargetInteractArc = true,
    SoftTargetInteractRange = true, SoftTargetInteract = true,
}

local function valueKey(name, value)
    if type(value) ~= "string" then return nil end
    if name == "chatStyle" then
        local style = value:lower()
        if style == "im" or style == "classic" then return style end
        return nil
    end
    return tonumber(value)
end

local function read(name)
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if name == "autoRangedCombat" then get = (C_CVar and C_CVar.GetCVarBool) or GetCVarBool end
    local ok, v = pcall(get, name)
    if name == "chatStyle" and (not ok or v == nil) and C_CVar then
        ok, v = pcall(C_CVar.GetCVarInfo, name)
    end
    if (name == "gxCursor" or name == "InputDeviceInterfaceStyle" or name == "GamePadEnable") and get ~= GetCVar
        and (not ok or v == nil) then
        ok, v = pcall(GetCVar, name)
    end
    if not ok or (WC.isPlain and not WC.isPlain(v)) then return nil end
    if type(v) == "boolean" then return v and "1" or "0" end
    if valueKey(name, v) then return v end
    return nil
end
settings.read = read

local function write(name, value)
    pcall((C_CVar and C_CVar.SetCVar) or SetCVar, name, value)
    return read(name)
end

local function valid(name, entry)
    return type(entry) == "table" and valueKey(name, entry.original) and valueKey(name, entry.applied)
end

local function storage()
    if rawget(_G, "WowCompanionSessionDB") == nil then WowCompanionSessionDB = {} end
    if type(WowCompanionSessionDB) == "table" then return WowCompanionSessionDB end
end
settings.storage = storage

-- A visible frame may already be translucent or hidden by another add-on.
-- Only undo our zero, and only on the same frame we actually hid.
local hidden = setmetatable({}, { __mode = "k" })
function settings.alpha(frame, target)
    if not frame then return target end
    local ok, current = pcall(frame.GetAlpha, frame)
    if not ok or type(current) ~= "number" or (WC.isPlain and not WC.isPlain(current)) then return target end
    if target == 0 then
        if hidden[frame] == nil then hidden[frame] = current end
    elseif hidden[frame] ~= nil then
        local original = hidden[frame]
        hidden[frame] = nil
        return current == 0 and original or current
    end
    return target
end

-- Nameplates have their own combat and target rules. Keep their outstanding
-- records in the same character-local journal without changing their format.
function settings.transferPlates(account, saving)
    if type(account) ~= "table" then return end
    local db = storage()
    if not db or (db.plates ~= nil and type(db.plates) ~= "table") then return end
    local journal = db.plates or {}
    local src, dst = account, journal
    if not saving then src, dst = dst, src end
    for _, name in ipairs({ "npEnemies", "npFriends", "npFriendsOff" }) do
        if src[name] and not dst[name] then dst[name], src[name] = src[name], nil end
    end
    db.plates = next(journal) and journal or nil
end

function settings.apply(name, value)
    if WC.pcIdle or not allowed[name] or not valueKey(name, value) then return false end
    local current = read(name)
    if not current then return false end
    local db = storage()
    if not db then return false end
    local previous = db[name]
    -- If the player changed it, subsequent requests must leave it alone too.
    if previous and (not valid(name, previous) or valueKey(name, current) ~= valueKey(name, previous.applied)) then return false end
    if previous then previous.releasing = nil end
    if valueKey(name, current) == valueKey(name, value) then return true end
    db[name] = { original = previous and previous.original or current, applied = value }
    local after = write(name, value)
    -- Interface changes may only become readable after the client reloads.
    if name ~= "InputDeviceInterfaceStyle" and valueKey(name, after) == valueKey(name, current) then db[name] = previous end
    return valueKey(name, after) == valueKey(name, value)
end

function settings.restore(name)
    local db = WowCompanionSessionDB
    if not allowed[name] or type(db) ~= "table" or not valid(name, db[name]) then return end
    local entry = db[name]
    entry.releasing = true
    local current = read(name)
    if not current then return end
    if valueKey(name, current) == valueKey(name, entry.applied) and valueKey(name, current) ~= valueKey(name, entry.original) then
        if valueKey(name, write(name, entry.original)) ~= valueKey(name, entry.original) then return end
    end
    db[name] = nil
end

-- Keep references only in memory. Restore before SavedVariables are written,
-- including on a reload, without copying profiles into our own saved data.
local function override(changes, object, key, value, setter)
    if type(object) ~= "table" or object[key] == value then return end
    local original = object[key]
    local function put(v)
        if setter then setter(v) else object[key] = v end
    end
    changes[#changes + 1] = function()
        if object[key] == value then put(original) end
    end
    put(value)
end

local function release(changes)
    for i = #changes, 1, -1 do pcall(changes[i]) end
end

local spoken, dialogueChanges
local function refresh(env)
    for _, key in ipairs({ "PlayerFrame", "Transcript" }) do
        local view = env[key]
        if view and type(view.RefreshConfig) == "function" then pcall(view.RefreshConfig, view) end
    end
end

local function hideWelcome(saved)
    if spoken ~= saved then return end
    local welcome = rawget(_G, "SpokenWelcomeFrame")
    if welcome and welcome:IsShown() then
        saved.welcome = welcome
        welcome:Hide()
    end
end

local function spokenStyle(on, logout)
    local env = rawget(_G, "SpokenEnv")
    local addon = env and env.Addon
    local profile = addon and addon.db and addon.db.profile
    local frame = profile and profile.Frame
    if on then
        if spoken or not frame or type(frame.Style) ~= "string" then return end
        local icon = profile.Minimap and profile.Minimap.LibDBIcon
        local saved = { profile = profile, icon = icon }
        spoken = saved
        override(saved, frame, "Style", "none", function(value)
            if addon.db.profile.Frame == frame and type(addon.SetPlayerStyle) == "function" then
                addon:SetPlayerStyle(value)
            else
                frame.Style = value
            end
        end)
        override(saved, frame, "HidePortrait", true)
        override(saved, addon.db.global, "Welcomed", true)
        override(saved, icon, "hide", true)
        local lib = rawget(_G, "LibStub")
        if lib and icon then
            local ok, icons = pcall(lib, "LibDBIcon-1.0", true)
            if ok and icons then
                saved.icons = icons
                pcall(icons.Hide, icons, "Spoken")
            end
        end
        refresh(env)
        -- Spoken may already have scheduled its first-login window.
        C_Timer.After(3, function() pcall(hideWelcome, saved) end)
        hideWelcome(saved)
    elseif spoken then
        local saved = spoken
        spoken = nil
        release(saved)
        if not logout and saved.profile == profile then
            if saved.icons then pcall(saved.icons.Refresh, saved.icons, "Spoken", saved.icon) end
            refresh(env)
            if saved.welcome then saved.welcome:Show() end
        end
    end
end

local function dialogue(on)
    local db = rawget(_G, "DialogueUI_DB")
    if on then
        if dialogueChanges or type(db) ~= "table" or type(db.InputDevice) ~= "number" then return end
        dialogueChanges = {}
        override(dialogueChanges, db, "SplashScreen_Gamepad", true)
        override(dialogueChanges, db, "InputDevice", 2, function(value)
            -- DialogueUI keeps its setting dispatcher private. Its option mixin
            -- also refreshes hotkeys and glyphs; a DB write alone does not.
            local mixin = rawget(_G, "DUIDialogSettingsDropdownButtonMixin")
            if mixin and rawget(_G, "DialogueUI_DB") == db then
                local parent = { OnEnter = function() end }
                pcall(mixin.SelectChoiceByIndex, {
                    dbKey = "InputDevice", choices = { { dbValue = value } },
                    SetValueTextByID = function() end, GetParent = function() return parent end,
                }, 1)
            end
            if db.InputDevice ~= value then db.InputDevice = value end
        end)
    elseif dialogueChanges then
        release(dialogueChanges)
        dialogueChanges = nil
    end
end

local function restoreAll(retryOnly)
    if type(rawget(_G, "WowCompanionSessionDB")) ~= "table" then return end
    for name, entry in pairs(WowCompanionSessionDB) do
        if name ~= "InputDeviceInterfaceStyle" and (not retryOnly or (valid(name, entry) and entry.releasing)) then
            settings.restore(name)
        end
    end
end

-- Release only overrides this session installed. A readback is necessary:
-- a successful call can still leave the previous value in place.
local scaleOverrides = {}
local function releaseScale()
    for i = #scaleOverrides, 1, -1 do
        local item = scaleOverrides[i]
        local value = tonumber(read(item.name))
        if value == item.applied or not value then
            pcall(C_CVar.RemoveTempCVar, item.name)
            value = tonumber(read(item.name))
        end
        if value and value ~= item.applied then table.remove(scaleOverrides, i) end
    end
    return #scaleOverrides == 0
end

function settings.applyScale(ticks)
    if WC.executionMode ~= "streaming" or WC.sessionState() ~= "active" or InCombatLockdown()
        or ticks < 6400 or ticks > 11500 or not releaseScale() then return false end
    local use, size = tonumber(read("useUiScale")), tonumber(read("uiScale"))
    if not use or not size then return false end
    local function apply(name, before, target)
        if math.abs(before - target) < 0.00005 then return true end
        local ok, result = pcall(C_CVar.SetTempCVar, name, tostring(target))
        local after = tonumber(read(name))
        if before ~= after then
            scaleOverrides[#scaleOverrides + 1] = { name = name, applied = after or target }
        end
        return ok and result ~= false and after and math.abs(after - target) < 0.00005
    end
    if apply("useUiScale", use, 1) and apply("uiScale", size, ticks / 10000) then return true end
    releaseScale()
    return false
end

local function retryRelease(attempt)
    if releaseScale() then return end
    if attempt == 3 then
        print("DS Forever: could not confirm UI scale restoration. Check your UI settings.")
        return
    end
    local owner = scaleOverrides
    C_Timer.After(1, function()
        if owner == scaleOverrides and WC.pcIdle then retryRelease(attempt + 1) end
    end)
end

if WC.onSession then
    WC.onSession(function(on, logout)
        pcall(spokenStyle, on, logout)
        pcall(dialogue, on)
        if not on then
            retryRelease(1)
            restoreAll(false)
            -- Changing interface style reloads the UI. Never reverse it while
            -- unloading; Session decides whether to resume on world entry.
            if not logout then settings.restore("InputDeviceInterfaceStyle") end
        else
            if releaseScale() then scaleOverrides = {} end
            settings.apply("GamePadEnable", "1")
            settings.apply("chatStyle", "classic")
            settings.apply("gxCursor", "0")
            local db = storage()
            if not db or not db.InputDeviceInterfaceStyle then
                settings.apply("InputDeviceInterfaceStyle", "1")
            end
        end
    end)
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_LOGIN")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("ADDON_LOADED")
    frame:SetScript("OnEvent", function(_, event, addon)
        if event == "ADDON_LOADED" then
            if not WC.pcIdle then
                if addon == "Spoken" then pcall(spokenStyle, true)
                elseif addon == "DialogueUI" then pcall(dialogue, true) end
            end
            return
        end
        restoreAll(event == "PLAYER_REGEN_ENABLED")
        if event == "PLAYER_REGEN_ENABLED" and WC.pcIdle then settings.restore("InputDeviceInterfaceStyle") end
    end)
end
