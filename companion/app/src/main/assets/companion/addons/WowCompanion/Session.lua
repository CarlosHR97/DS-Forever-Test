local WC = _G.WowCompanion
local listeners, pending, queued = {}, nil, {}
local manualOff = false
local detachUntil
WC.pcIdle = true
WC.driven = false
-- The local installer declares its environment. Display layout and device model
-- are independent of whether the game is running on the client or on a PC.
local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local ok, mode = pcall(metadata, "WowCompanion", "X-DSF-Execution")
WC.executionMode = ok and mode == "Local" and "local" or "streaming"

function WC.sessionState()
    if pending == false then return "restoring" end
    if pending == true then return "starting" end
    return WC.pcIdle and "inactive" or "active"
end

function WC.onSession(fn)
    listeners[#listeners + 1] = fn
end

-- Own only the listed events. Login, discovery and cleanup can stay registered
-- on the same frame. Some clients reject individual event names.
function WC.sessionEvents(frame, names, onMissing)
    local function sync(on)
        local missing = {}
        for _, name in ipairs(names) do
            if on then
                local ok, registered = pcall(frame.RegisterEvent, frame, name)
                if not ok or registered == false then missing[#missing + 1] = name end
            else
                pcall(frame.UnregisterEvent, frame, name)
            end
        end
        if on and onMissing then onMissing(missing) end
    end
    WC.onSession(sync)
    if not WC.pcIdle then sync(true) end
end

-- Only for our own persistent drivers. An inactive driver should cost no
-- per-frame dispatch, even if its frame also handles recovery events.
function WC.sessionDriver(frame)
    local update = frame:GetScript("OnUpdate")
    if WC.pcIdle then frame:SetScript("OnUpdate", nil) end
    WC.onSession(function(on)
        frame:SetScript("OnUpdate", on and update or nil)
    end)
end

-- Only companion tickers participate. Never patch the game's timer API.
local tickers = {}
local function resume(t)
    if not t.handle then t.handle = C_Timer.NewTicker(t.interval, t.run) end
end
local function pause(t)
    if t.handle then t.handle:Cancel(); t.handle = nil end
end
WC.sessionTimers = {}
-- C_Timer.After has no cancel handle. An old callback must not run even
-- when the next session has already started by the time it fires.
local generation = 0
function WC.sessionTimers.After(delay, fn)
    if WC.pcIdle then return false end
    local owner = generation
    C_Timer.After(delay, function()
        if owner == generation then fn() end
    end)
    return true
end

function WC.sessionTimers.NewTicker(interval, fn)
    local t = { interval = interval, run = fn }
    function t:Cancel()
        tickers[self] = nil
        pause(self)
    end
    function t:IsCancelled() return not tickers[self] end
    tickers[t] = true
    if not WC.pcIdle then resume(t) end
    return t
end
WC.onSession(function(on)
    for t in pairs(tickers) do
        if on then resume(t) else pause(t) end
    end
end)

local function invoke(fn, ...)
    local success, err = pcall(fn, ...)
    if not success then geterrorhandler()(err) end
end

-- Keep Android's live-input gate current while combat delays the first snapshot.
local discovery
local function waitingForCombat(waiting)
    if waiting and not discovery then
        if WC.executionMode ~= "streaming" or not (WC.hub and WC.hub.advertise) then return end
        WC.pad.syncDetach()
        discovery = C_Timer.NewTicker(15, WC.hub.advertise)
        WC.hub.advertise()
    elseif not waiting and discovery then
        discovery:Cancel()
        discovery = nil
        WC.pad.syncDetach()
    end
end

-- A reconnect must not take a second snapshot of settings we already changed.
local pendingVia
local function switch(on, logout, via)
    pending = nil
    pendingVia = nil
    if not on then queued = {} end
    local active = not WC.pcIdle
    if active ~= on and not logout and InCombatLockdown() then
        pending = on
        pendingVia = via
    end
    invoke(waitingForCombat, pending == true)
    if active == on or pending ~= nil then return end
    if logout and WC.sessionBye then invoke(WC.sessionBye) end
    generation = generation + 1
    WC.pcIdle = not on
    if on then WC.hello(via or "session") else WC.driven = false end
    for _, fn in ipairs(listeners) do invoke(fn, on, logout) end
    if on and WC.hub and WC.hub.memRestore then invoke(WC.hub.memRestore) end
    local work = queued
    queued = {}
    for _, fn in ipairs(work) do invoke(fn, true) end
end

-- An explicit companion command, never the presence of a controller.
function WC.sessionCommand(fn, via)
    if manualOff or pending == false then return end
    if detachUntil and GetTime() < detachUntil then return end
    local activating = WC.pcIdle
    switch(true, false, via)
    if fn then
        if WC.pcIdle then queued[#queued + 1] = fn else fn(activating) end
    end
end

-- Acknowledge receipt before the style change can reload the UI. A combat
-- deferral is not a completed restore. Ignore in-flight layout taps on exit.
function WC.detachSession(boot)
    local state = WC.sessionState()
    if WC.executionMode ~= "streaming" or (state ~= "active" and state ~= "starting") then return end
    detachUntil = GetTime() + 8
    invoke(WC.ackDetach, boot, state == "active" and InCombatLockdown() == true)
    switch(false)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_LOGOUT")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("GAME_PAD_CONNECTED")
events:SetScript("OnEvent", function(_, event, initial, reload)
    if event == "PLAYER_LOGOUT" then
        -- The client reports whether this was a reload only in the next UI.
        local db = WC.sessionSettings.storage()
        if db then
            db.resume = not manualOff and pending ~= false and (pending == true or not WC.pcIdle) or nil
            db.manualOff = manualOff or nil
            db.detachUntil = detachUntil
        end
        switch(false, true)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not initial and not reload then return end
        events:UnregisterEvent(event)
        local db = WC.sessionSettings.storage()
        manualOff = reload and db and db.manualOff == true or false
        local resume = reload and db and db.resume == true
        if reload and db and type(db.detachUntil) == "number" then detachUntil = math.min(GetTime() + 8, db.detachUntil) end
        if db then db.resume, db.manualOff, db.detachUntil = nil, nil, nil end
        if not manualOff and (resume or WC.executionMode == "local") then switch(true)
        elseif WC.pcIdle then WC.sessionSettings.restore("InputDeviceInterfaceStyle") end
    elseif event == "GAME_PAD_CONNECTED" then
        -- Permit a new handshake, but never start a session from a device event.
        manualOff, detachUntil = false, nil
    elseif pending ~= nil then switch(pending, false, pendingVia) end
end)

SLASH_DSFSESSION1 = "/dsf"
SlashCmdList.DSFSESSION = function(arg)
    local cmd = (arg or ""):lower():match("^%s*(%w+)%s*$")
    if cmd == "on" or cmd == "off" then
        manualOff = cmd == "off"
        if not manualOff then detachUntil = nil end
        switch(not manualOff)
    end
    print("DS Forever: " .. WC.executionMode .. ", " .. WC.sessionState() .. " (/dsf on, /dsf off)")
end
