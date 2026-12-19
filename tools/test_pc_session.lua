-- Run after login with the full add-on set and tools/wowstub.py's GAME + STRICT.
local WC = WowCompanion
assert(not LOGIN_WRITE, LOGIN_WRITE)
local db = SpokenEnv.Addon.db
assert(db.profile.Frame.Style == "subtitle" and db.profile.Frame.HidePortrait == nil)
assert(db.profile.Minimap.LibDBIcon.hide == false and db.global.Welcomed == false)
local function tap(col) WC.pad.rows.ui.handler(nil, col) end
local function pc()
    assert(WC.pcIdle and not WC.uf.target and not WC.uf.party and not WC.compass.wanted())
    assert(GetBindingAction("F12") == "")
    assert(next(BIND) == nil, "unexpected override in PC mode")
    local allowed = { ui = { [34]=true }, keytest = { [0]=true }, padtab = { [39]=true, [38]=true, [0]=true, [1]=true } }
    for name, row in pairs(WC.pad.rows) do
        for col, btn in pairs(row.cells) do
            assert(btn:IsShown() == (allowed[name] and allowed[name][col] or false), name .. ":" .. col)
        end
    end
    assert(WC.pad.rows.ui.cells[34]:IsShown())
    local idle = WC.pad.describe().idle
    assert(#idle.ui == 1 and idle.ui[1] == 34 and idle.keytest[1] == 0 and not idle.uisw)
    assert(table.concat(idle.padtab, ",") == "39,38,0,1")
end
pc()
assert(not next(WC.pad.rows.party.cells) and not next(WC.pad.rows.qact.cells))
assert(not WC.pad.rows.padtab.cells[14])
WC.pad.rows.padtab.handler(nil, 1)
tap(31)
WC.pad.rows.uisw.handler(nil, 15)
assert(WC.pcIdle)
assert(WC.executionMode == "streaming" and WC.sessionState() == "inactive")
local function quiet()
    assert(running() == 0, "idle timers: " .. running())
    LOG = {}
    local encode, encoded = WC.encode, 0
    WC.encode = function(...) encoded = encoded + 1; return encode(...) end
    fire("PLAYER_EQUIPMENT_CHANGED")
    local swingNote = WC.swingNote
    WC.swingNote = function() error("idle swing processing") end
    fire("PLAYER_SWING", 1, 0)
    WC.swingNote = swingNote
    fire("SPELL_UPDATE_COOLDOWN")
    fire("UNIT_ATTACK_SPEED", "player")
    fire("BAG_UPDATE_DELAYED")
    fire("GROUP_ROSTER_UPDATE")
    fire("QUEST_LOG_UPDATE")
    fire("PLAYER_REGEN_DISABLED")
    fire("PLAYER_REGEN_ENABLED")
    WC.snapshot("heartbeat")
    WC.probeLineLengths()
    WC.emit({ type = "pos" })
    WC.flush()
    advance(60)
    WC.encode = encode
    assert(encoded == 0, "idle encodes: " .. encoded)
    assert(not WC.slotGate.ticking, "idle action bar retry")
    assert(#LOG == 0, "idle writes: " .. #LOG)
    -- World entry is the discovery exception: Android needs the fallback grid even without Hub.
    fire("PLAYER_ENTERING_WORLD", false, false)
    local drive = table.concat(LOG)
    assert(drive:find('"type":"drive"', 1, true) and drive:find('"on":false', 1, true))
    assert(drive:find('"keytest"', 1, true) and not drive:find('"type":"full"', 1, true))
    assert(WC.pcIdle and not WC.driven and next(BIND) == nil)
    assert(#ERRS == 0, ERRS[1])
end
local function discovery()
    pc()
    local doc = table.concat(LOG)
    assert(doc:find('"type":"hub"', 1, true), "missing discovery")
    assert(doc:find('"ui"', 1, true))
    assert(not doc:find('"type":"full"', 1, true))
    assert(not doc:find('"type":"pos"', 1, true))
    assert(not doc:find('"type":"chat"', 1, true))
end
discovery()
quiet()
local cursor, scale, y = GetCursorPosition, UIParent.GetEffectiveScale, 100
UIParent.GetEffectiveScale = function() return 1 end
GetCursorPosition = function() return 20, y end
WC.pad.calPress()
y = 200
WC.pad.calPress()
GetCursorPosition, UIParent.GetEffectiveScale = cursor, scale
discovery()
assert(WC.pad.cal.n == 2 and table.concat(LOG):find('"calib":', 1, true))
quiet()
local bursts = WC.flushes
fire("GAME_PAD_CONNECTED", 1)
advance(1)
discovery()
assert(WC.flushes == bursts + 1 and not LOGIN_WRITE)
quiet()
bursts = WC.flushes
fire("DISPLAY_SIZE_CHANGED")
fire("GAME_PAD_CONNECTED", 2)
advance(1)
discovery()
assert(WC.flushes == bursts + 1 and not LOGIN_WRITE)
quiet()
local shot = false
C_CVar = {
    GetCVarBool = function(key) if key == "autoRangedCombat" then return shot end end,
    SetCVar = function(key, value) if key == "autoRangedCombat" then shot = value == "1" end end,
}
local starts, stops = 0, 0
local frame, hits = CreateFrame("Frame"), 0
frame:SetScript("OnEvent", function() hits = hits + 1 end)
WC.sessionEvents(frame, { "TEST_SESSION" })
fire("TEST_SESSION")
assert(hits == 0 and not WC.sessionTimers.After(0, function() error("idle timer") end))
WC.onSession(function(on)
    if on then starts = starts + 1 else stops = stops + 1 end
end)
tap(34)
advance(1)
assert(running() > 0 and table.concat(LOG):find('"type":"full"', 1, true))
local activeCount = running()
fire("TEST_SESSION")
assert(hits == 1)
local collect, collects = WC.collectBags, 0
WC.collectBags = function(...) collects = collects + 1; return collect(...) end
fire("BAG_UPDATE_DELAYED")
fire("BAG_UPDATE_DELAYED")
advance(0.1)
assert(collects == 1, "bag refreshes after idle: " .. collects)
WC.collectBags = collect
assert(not WC.pcIdle and WC.uf.target and WC.uf.party and WC.compass.wanted())
assert(not WC.pad.describe().idle)
assert(WC.pad.rows.party.cells[0] and WC.pad.rows.qact.cells[0]:IsShown())
assert(GetBindingAction("F12"):find("WowCompanionReloadButton"))
WC.pad.rows.uisw.handler(nil, 15)
assert(shot)
tap(33)
assert(starts == 1 and running() == activeCount)
local key = WC.charKey() or "test"
local layouts = { [key] = { mask = 31 } }
WowCompanionDB.hubLy = layouts
COMBAT = true
SlashCmdList.DSFSESSION("off")
assert(not WC.pcIdle and stops == 0)
assert(WC.sessionState() == "restoring")
COMBAT = false
fire("PLAYER_REGEN_ENABLED")
pc()
assert(stops == 1 and not shot)
fire("TEST_SESSION")
assert(hits == 1)
quiet()
assert(WowCompanionDB.hubLy == layouts and layouts[key].mask == 31)
tap(34)
pc()
WC.pad.rows.keytest.handler(nil, 0)
pc()
fire("GAME_PAD_CONNECTED", 2)
pc()
COMBAT = true
tap(34)
pc()
COMBAT = false
fire("PLAYER_REGEN_ENABLED")
assert(starts == 2 and WC.hub.want == 31)
fire("TEST_SESSION")
assert(hits == 2)
advance(1)
assert(table.concat(LOG):find('"type":"full"', 1, true))
WC.pad.rows.uisw.handler(nil, 15)
shot = false
WC.pad.rows.uisw.handler(nil, 15)
assert(not shot, "preserve a manual change")
local stale = false
WC.sessionTimers.After(0, function() stale = true end)
fire("BAG_UPDATE_DELAYED")
WC.heartbeatStaged("zone")
SlashCmdList.DSFSESSION("off")
pc()
fire("GAME_PAD_CONNECTED", 3)
for _, col in ipairs({39, 38, 0, 1}) do WC.pad.rows.padtab.handler(nil, col) end
assert(WC.sessionState() == "active" and WC.padMap.single())
SlashCmdList.DSFSESSION("off")
assert(not WC.padMap.single())
pc()
SlashCmdList.DSFSESSION("on")
advance(1)
assert(not stale and not WC.zoneStaging)
collects = 0
WC.collectBags = function(...) collects = collects + 1; return collect(...) end
fire("BAG_UPDATE_DELAYED")
advance(0.1)
assert(collects == 1, "bag queue blocked after immediate reconnect")
WC.collectBags = collect
local cv = { SoftTargetIconGameObject = "0", SoftTargetInteractArc = "1", SoftTargetInteractRange = "12", SoftTargetInteract = "1" }
local blocked = false
C_CVar.GetCVar = function(name) return cv[name] end
C_CVar.SetCVar = function(name, value)
    if blocked then error("refused") end
    cv[name] = value
end
WC.mmp.setOpt(4)
assert(cv.SoftTargetInteractRange == "30" and cv.SoftTargetInteractArc == "2")
tap(31)
assert(WowCompanionSessionDB.SoftTargetInteractRange.original == "12")
assert(WowCompanionSessionDB.SoftTargetInteract == nil)
cv.SoftTargetInteractArc = "3"
blocked = true
LOG = {}
fire("PLAYER_LOGOUT")
assert(table.concat(LOG):find('"type":"bye"', 1, true))
assert(WC.pcIdle and starts == 4 and stops == 4)
assert(WowCompanionSessionDB.SoftTargetInteractRange.releasing)
assert(WowCompanionSessionDB.SoftTargetInteractArc == nil and cv.SoftTargetInteractArc == "3")
blocked = false
fire("PLAYER_REGEN_ENABLED")
assert(cv.SoftTargetInteractRange == "12" and cv.SoftTargetIconGameObject == "0")
assert(WowCompanionSessionDB.resume == true)
for key in pairs(WowCompanionSessionDB) do assert(key == "resume", key) end
WowCompanionDB.npEnemies = { orig = "0" }
cv.nameplateShowEnemies = "1"
blocked = true
fire("PLAYER_LOGOUT")
assert(WowCompanionSessionDB.plates.npEnemies.orig == "0" and not WowCompanionDB.npEnemies)
assert(#ERRS == 0, ERRS[1])
print("PASS PC session")
