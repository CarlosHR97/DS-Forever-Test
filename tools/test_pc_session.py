"""Exercise PC login, reconnection, combat and logout with the actual add-on set."""
from pathlib import Path

import wowstub as ws

blocks = ws.addon_blocks()
order = [key for name in sorted(blocks) for key in blocks[name]]

pre = """
SlashCmdList = {}
WowCompanionDB, WowCompanionSpellsDB = {}, {}
LOGIN_WRITE = false
function geterrorhandler() return error end
LOG = {}
C_Log = {LogMessage=function(line) LOG[#LOG + 1] = line; return true end}
local newTicker = C_Timer.NewTicker
function C_Timer.NewTicker(s, fn)
    local ticker = newTicker(s, fn)
    function ticker:Cancel() self.fn = function() end; self.cancelled = true end
    return ticker
end
function running()
    local n = 0
    for _, t in ipairs(TICKERS) do if not t.cancelled then n = n + 1 end end
    return n
end
SpokenEnv = {Addon={db={
    profile={Frame={Style="subtitle"}, Minimap={LibDBIcon={hide=false}}},
    global={Welcomed=false},
}}}
function SpokenEnv.Addon:SetPlayerStyle(style) self.db.profile.Frame.Style = style end
DialogueUI_DB = {InputDevice=1}
C_CVar = {
    GetCVarInfo=function(key) if key == "chatStyle" then return "im", "classic" end end,
    GetCVar=function(key) if key == "gxCursor" or key == "advancedCombatLogging" then return "1" end end,
    SetCVar=function(key) LOGIN_WRITE = key end,
}
"""
lua, errors = ws.boot_world(order, pre=pre)
assert not errors, errors
lua.execute(Path(__file__).with_suffix(".lua").read_text(encoding="utf-8"))

scale, errors = ws.boot_world(order, pre=pre + """
local base = { useUiScale="0", uiScale="0.75" }
TEMP, writes, refuse, blockRemoval = {}, 0, false, false
local get = C_CVar.GetCVar
C_CVar.GetCVar = function(k) return TEMP[k] or base[k] or get(k) end
C_CVar.SetTempCVar = function(k,v)
    assert(base[k])
    writes = writes + 1
    if refuse and k == "uiScale" then return false end
    TEMP[k] = v
end
C_CVar.RemoveTempCVar = function(k)
    if blockRemoval then return false end
    TEMP[k] = nil
end
""")
assert not errors, errors
scale.execute("""
local WC = WowCompanion
local function start()
    SlashCmdList.DSFSESSION("on")
    advance(1)
    assert(WC.pad.scaleButtons and WC.pad.scaleButtons[1]:IsShown())
end
local function send(a,b,c,check)
    for i,d in ipairs({a,b,c,check}) do
        local btn = WC.pad.scaleButtons[(i-1)*18+d+1]
        btn:GetScript("OnClick")(btn)
    end
end
assert(not WC.pad.scaleButtons)
start()
assert(table.concat(LOG):find('"type":"scale_request"', 1, true))
COMBAT = true
send(11,2,0,13)
COMBAT = false
assert(writes == 0, "no application in combat")
send(11,2,0,0)
assert(writes == 0, "bad checksum")
send(11,2,0,13) -- 6400 + 11*324 + 2*18 = 10000
assert(TEMP.useUiScale == "1" and tonumber(TEMP.uiScale) == 1)
blockRemoval = true
SlashCmdList.DSFSESSION("off")
blockRemoval = false
advance(2)
assert(not next(TEMP) and not WC.pad.scaleButtons[1]:IsShown())
start()
refuse = true
send(11,2,0,13)
assert(not next(TEMP), "rollback partial scale")
refuse = false
advance(2)
send(2,3,9,14) -- 0.7111
assert(tonumber(TEMP.uiScale) == 0.7111)
fire("PLAYER_LOGOUT")
assert(not next(TEMP))
print("PASS live scale")
""")

timeout, errors = ws.boot_world(order, pre=pre + """
C_CVar.SetTempCVar = function() error("no scale requested") end
C_CVar.RemoveTempCVar = function() error("no scale applied") end
""")
assert not errors, errors
timeout.execute("""
SlashCmdList.DSFSESSION("on")
for i=1,10 do advance(1) end
local _, count = table.concat(LOG):gsub('"type":"scale_request"', "")
assert(count == 3 and not WowCompanion.pad.scaleButtons[1]:IsShown())
print("PASS bounded scale requests")
""")

fallback, errors = ws.boot_world(order, pre=pre)
assert not errors, errors
fallback.execute("""
local WC = WowCompanion
assert(WC.pcIdle and not WC.driven and WC.pad.rows.keytest.cells[0]:IsShown())
WC.pad.rows.keytest.handler(nil, 0)
assert(not WC.pcIdle and WC.driven and WC.drive.via == "keytest")
assert(GetBindingAction("F12"):find("WowCompanionReloadButton"))
SlashCmdList.DSFSESSION("off")
assert(WC.pcIdle and not WC.driven and next(BIND) == nil)
""")

local, errors = ws.boot_world(order, pre=pre + """
C_AddOns = { GetAddOnMetadata = function(addon, key)
    if addon == "WowCompanion" and key == "X-DSF-Execution" then return "Local" end
end }
""")
assert not errors, errors
local.execute("""
local WC = WowCompanion
assert(WC.executionMode == "local" and WC.sessionState() == "active")
assert(running() > 0 and table.concat(LOG):find('"type":"full"', 1, true))
assert(WC.uf.target and WC.uf.party and GetBindingAction("F12"):find("WowCompanionReloadButton"))
WC.padMap.singleSet(true)
WC.padMap.singleSet(false)
assert(WC.sessionState() == "active")
print("PASS local session")
""")

recovery, errors = ws.boot_world(order, pre=pre + """
WowCompanionSessionDB = {
    plates = { npEnemies = { orig = "0" } },
    SoftTargetInteractRange = { original = "10", applied = "30" },
    autoRangedCombat = { original = "0", applied = "1" },
    chatStyle = { original = "0", applied = "1" },
}
local values = { SoftTargetInteractRange = "30", chatStyle = "1", nameplateShowEnemies = "1" }
C_CVar.GetCVar = function(name) return values[name] end
C_CVar.SetCVar = function(name, value) values[name] = value end
""")
assert not errors, errors
recovery.execute("""
assert(WowCompanion.pcIdle)
assert(C_CVar.GetCVar("SoftTargetInteractRange") == "10")
assert(C_CVar.GetCVar("chatStyle") == "1")
assert(C_CVar.GetCVar("nameplateShowEnemies") == "0" and not WowCompanionSessionDB.plates)
assert(WowCompanionSessionDB.autoRangedCombat.releasing)
print("PASS recovery after reload")
""")

game = """
CV = {InputDeviceInterfaceStyle="0", GamePadEnable="0", gxCursor="1", chatStyle="IM"}
C_CVar.GetCVar = function(name) return CV[name] end
C_CVar.SetCVar = function(name, value) CV[name] = value end
SpokenWelcomeFrame = CreateFrame("Frame")
SpokenWelcomeFrame:Show()
SpokenIcon = CreateFrame("Frame")
SpokenIcon:Show()
function LibStub(name)
    if name ~= "LibDBIcon-1.0" then return end
    return {
        Hide=function(_, key) if key == "Spoken" then SpokenIcon:Hide() end end,
        Refresh=function(_, key, db) if key == "Spoken" and not db.hide then SpokenIcon:Show() end end,
    }
end
DUIDialogSettingsDropdownButtonMixin = {
    SelectChoiceByIndex=function(self, id)
        DialogueUI_DB[self.dbKey] = self.choices[id].dbValue
        GLYPHS = DialogueUI_DB.InputDevice
    end
}
LevelSmithFrame = CreateFrame("Frame")
LevelSmithFrame:Show()
LevelSmithAPI = {WindowOpen=function() return true end, Refresh=function() LevelSmithFrame:Show() end}
DamageMeter = CreateFrame("Frame")
DamageMeter:SetAlpha(0.6)
TargetFrame = CreateFrame("Frame")
TargetFrame:SetAlpha(0.75)
GamepadPersistentInputLegend = CreateFrame("Frame")
GamepadPersistentInputLegend:SetAlpha(0.8)
ObjectiveTrackerFrame = CreateFrame("Frame")
ObjectiveTrackerFrame:SetAlpha(0.85)
MinimapCluster = CreateFrame("Frame")
MinimapCluster:SetAlpha(0.65)
ShardTransferImminentFrame = CreateFrame("Frame")
ShardTransferImminentFrame:Show()
"""
hot, errors = ws.boot_world(order, pre=pre + game)
assert not errors, errors
hot.execute("""
local WC, frame = WowCompanion, SpokenEnv.Addon.db.profile.Frame
assert(LevelSmithFrame:IsShown() and LevelSmithAPI.WindowOpen())
assert(ShardTransferImminentFrame:GetAlpha() == 1 and SpokenWelcomeFrame:IsShown())
assert(not WC.capture.take("test", {press=function() end}))
local chat, lockdown = DEFAULT_CHAT_FRAME, InCombatLockdown
local messages = {}
DEFAULT_CHAT_FRAME = {AddMessage=function(_, text) messages[#messages+1] = text end}
local function blocked()
    InCombatLockdown = function() return true end
    fire("ADDON_ACTION_BLOCKED", "Spoken_Places", "Button:SetPassThroughButtons()")
    InCombatLockdown = lockdown
end
blocked()
assert(#messages == 0, messages[1])
WC.pad.rows.ui.handler(nil, 34)
blocked()
assert(messages[#messages]:find("/wci blocked: ADDON_ACTION_BLOCKED Spoken_Places", 1, true))
DEFAULT_CHAT_FRAME = chat
assert(CV.InputDeviceInterfaceStyle == "1" and CV.gxCursor == "0")
assert(CV.GamePadEnable == "1" and CV.chatStyle == "classic")
assert(frame.Style == "none" and frame.HidePortrait)
assert(not SpokenWelcomeFrame:IsShown() and SpokenEnv.Addon.db.global.Welcomed)
assert(not SpokenIcon:IsShown() and SpokenEnv.Addon.db.profile.Minimap.LibDBIcon.hide)
assert(DialogueUI_DB.SplashScreen_Gamepad and DialogueUI_DB.InputDevice == 2 and GLYPHS == 2)
assert(not LevelSmithFrame:IsShown() and not LevelSmithAPI.WindowOpen())
assert(ShardTransferImminentFrame:GetAlpha() == 0)
WC.meters.cell(0)
assert(DamageMeter:GetAlpha() == 0)
fire("PLAYER_LOGOUT")
assert(WowCompanionSessionDB.resume and WowCompanionSessionDB.InputDeviceInterfaceStyle.original == "0")
assert(CV.InputDeviceInterfaceStyle == "1" and CV.gxCursor == "1")
assert(CV.GamePadEnable == "0" and CV.chatStyle == "IM")
assert(frame.Style == "subtitle" and frame.HidePortrait == nil)
assert(SpokenEnv.Addon.db.global.Welcomed == false and SpokenEnv.Addon.db.profile.Minimap.LibDBIcon.hide == false)
assert(not DialogueUI_DB.SplashScreen_Gamepad and DialogueUI_DB.InputDevice == 1 and GLYPHS == 1)
""")
saved = """
CV.InputDeviceInterfaceStyle = "1"
WowCompanionSessionDB = {resume=true, InputDeviceInterfaceStyle={original="0", applied="1"}}
"""
reload_login = ws.LOGIN.replace("true, false", "false, true")
resumed, errors = ws.boot_world(order, pre=pre + game + saved, login=reload_login)
assert not errors, errors
resumed.execute("""
local WC, frame = WowCompanion, SpokenEnv.Addon.db.profile.Frame
assert(not WC.pcIdle and CV.InputDeviceInterfaceStyle == "1" and frame.Style == "none")
assert(WC.hub.rstDoc().n > 0)
WC.meters.cell(0)
WC.hudHide()
assert(WC.hideMinimap() and WC.trackerElement.hide())
assert(MinimapCluster:GetAlpha() == 0 and ObjectiveTrackerFrame:GetAlpha() == 0)
ObjectiveTrackerFrame:SetAlpha(0.45)
assert(TargetFrame:GetAlpha() == 0 and GamepadPersistentInputLegend:GetAlpha() == 0)
frame.Style = "classic"
DialogueUI_DB.InputDevice = 3
CV.chatStyle = "im"
SlashCmdList.DSFSESSION("off")
assert(CV.InputDeviceInterfaceStyle == "0" and CV.gxCursor == "1")
assert(frame.Style == "classic" and DialogueUI_DB.InputDevice == 3)
assert(CV.chatStyle == "im" and CV.GamePadEnable == "0")
assert(frame.HidePortrait == nil and SpokenWelcomeFrame:IsShown() and SpokenIcon:IsShown())
assert(LevelSmithFrame:IsShown() and LevelSmithAPI.WindowOpen())
assert(ShardTransferImminentFrame:GetAlpha() == 1 and DamageMeter:GetAlpha() == 0.6)
assert(TargetFrame:GetAlpha() == 0.75 and GamepadPersistentInputLegend:GetAlpha() == 0.8)
assert(MinimapCluster:GetAlpha() == 0.65 and ObjectiveTrackerFrame:GetAlpha() == 0.45)
fire("PLAYER_REGEN_ENABLED")
advance(5)
assert(DamageMeter:GetAlpha() == 0.6 and SpokenWelcomeFrame:IsShown())
fire("PLAYER_LOGOUT")
assert(WowCompanionSessionDB.manualOff and not WowCompanionSessionDB.resume)
""")
off, errors = ws.boot_world(order, pre=pre + game + "WowCompanionSessionDB={manualOff=true}", login=reload_login)
assert not errors, errors
off.execute("""
WowCompanion.pad.rows.ui.handler(nil, 34)
assert(WowCompanion.pcIdle and CV.InputDeviceInterfaceStyle == "0" and running() == 0)
SlashCmdList.DSFSESSION("on")
assert(not WowCompanion.pcIdle and CV.InputDeviceInterfaceStyle == "1")
""")
cold, errors = ws.boot_world(order, pre=pre + game + saved)
assert not errors, errors
cold.execute("""
assert(WowCompanion.pcIdle and CV.InputDeviceInterfaceStyle == "0" and running() == 0)
assert(not WowCompanionSessionDB.resume and not WowCompanionSessionDB.InputDeviceInterfaceStyle)
print("PASS hot attach, UI reload, manual off and fresh login")
""")

profiles, errors = ws.boot_world(order, pre=pre + game + """
CV.GamePadEnable, CV.InputDeviceInterfaceStyle, CV.gxCursor, CV.chatStyle = "1", "1", "0", "classic"
DialogueUI_DB = {InputDevice=4, SplashScreen_Gamepad=true}
SpokenEnv.Addon.db.profile.Frame.Style = "none"
SpokenEnv.Addon.db.profile.Minimap.LibDBIcon.hide = true
SpokenIcon:Hide()
""")
assert not errors, errors
profiles.execute("""
local WC, db = WowCompanion, SpokenEnv.Addon.db
local first = db.profile
SlashCmdList.DSFSESSION("on")
assert(first.Frame.HidePortrait and GLYPHS == 2)
assert(not WowCompanionSessionDB.InputDeviceInterfaceStyle and not WowCompanionSessionDB.chatStyle)
db.profile = {Frame={Style="minimal"}, Minimap={LibDBIcon={hide=false}}}
SlashCmdList.DSFSESSION("off")
assert(first.Frame.Style == "none" and first.Frame.HidePortrait == nil and first.Minimap.LibDBIcon.hide)
assert(db.profile.Frame.Style == "minimal" and not db.profile.Minimap.LibDBIcon.hide)
assert(DialogueUI_DB.InputDevice == 4 and DialogueUI_DB.SplashScreen_Gamepad and GLYPHS == 4)
assert(CV.GamePadEnable == "1" and CV.InputDeviceInterfaceStyle == "1" and CV.chatStyle == "classic" and CV.gxCursor == "0")
assert(#ERRS == 0, ERRS[1])
print("PASS existing controller settings and Spoken profile change")
""")

refused, errors = ws.boot_world(order, pre=pre + game)
assert not errors, errors
refused.execute("""
local WC = WowCompanion
local write = C_CVar.SetCVar
SlashCmdList.DSFSESSION("on")
C_CVar.SetCVar = function(name, value)
    if name == "chatStyle" or name == "InputDeviceInterfaceStyle" then error("refused") end
    write(name, value)
end
SlashCmdList.DSFSESSION("off")
assert(WC.pcIdle and WowCompanionSessionDB.chatStyle.releasing)
assert(WowCompanionSessionDB.InputDeviceInterfaceStyle.releasing and CV.gxCursor == "1")
WC.pad.rows.ui.handler(nil, 34)
assert(WC.pcIdle)
C_CVar.SetCVar = write
fire("PLAYER_REGEN_ENABLED")
assert(CV.chatStyle == "IM" and CV.InputDeviceInterfaceStyle == "0")
assert(not WowCompanionSessionDB.chatStyle and not WowCompanionSessionDB.InputDeviceInterfaceStyle)
assert(#ERRS == 0, ERRS[1])
print("PASS refused restores retried without reactivation")
""")

detach, errors = ws.boot_world(order, pre=pre + game)
assert not errors, errors
detach.execute("""
local WC = WowCompanion
assert(not WC.pad.detach)
COMBAT = true
LOG = {}
WC.pad.rows.ui.handler(nil, 34)
assert(WC.sessionState() == "starting" and WC.pad.detach:IsShown())
assert(table.concat(LOG):find('"detach":', 1, true))
LOG = {}
advance(16)
tick(15)
assert(table.concat(LOG):find('"detach":', 1, true))
WC.pad.detach:GetScript("OnClick")()
assert(table.concat(LOG):find('"type":"detachack"', 1, true))
assert(WC.sessionState() == "inactive" and not WC.pad.detach:IsShown())
COMBAT = false
fire("PLAYER_REGEN_ENABLED")
advance(16)
assert(WC.pcIdle and running() == 0 and WC.hub.rstDoc().n == 0 and next(BIND) == nil)
assert(CV.GamePadEnable == "0" and CV.InputDeviceInterfaceStyle == "0")
COMBAT = true
for _, col in ipairs({39, 38, 0, 1}) do WC.pad.rows.padtab.handler(nil, col) end
assert(WC.sessionState() == "starting")
WC.pad.detach:GetScript("OnClick")()
COMBAT = false
fire("PLAYER_REGEN_ENABLED")
advance(9)
assert(WC.pcIdle and running() == 0)
local ran = 0
WC.slotGate.safe = function() return true end
WC.slotGate.later("test", function() ran = ran + 1 end)
advance(1)
assert(ran == 0)
LOG = {}
WC.pad.rows.ui.handler(nil, 34)
assert(WC.hub.rstDoc().n == 1, "restore duplicated on activation")
assert(not WC.padMap.single(), "cancelled single-screen command ran on reconnect")
local _, replies = table.concat(LOG):gsub('"type":"hub"', "")
assert(replies == 1, "expected one immediate restore reply, got " .. replies)
WC.pad.rows.ui.handler(nil, 34)
assert(WC.hub.rstDoc().n == 2, "explicit restore skipped")
advance(1)
assert(ran == 1 and WC.pad.detach:IsShown())
assert(table.concat(LOG):find('"detach":', 1, true))
LOG = {}
COMBAT = true
WC.pad.detach:GetScript("OnClick")()
assert(WC.sessionState() == "restoring" and CV.InputDeviceInterfaceStyle == "1")
assert(table.concat(LOG):find('"type":"detachack"', 1, true))
COMBAT = false
fire("PLAYER_REGEN_ENABLED")
assert(WC.pcIdle and not WC.pad.detach:IsShown() and CV.InputDeviceInterfaceStyle == "0")
WC.pad.rows.ui.handler(nil, 34)
assert(WC.pcIdle)
fire("GAME_PAD_CONNECTED", 2)
assert(WC.pcIdle)
local before = WC.hub.rstDoc().n
local send, discovery = WC.advertiseControls
WC.advertiseControls = function(doc) discovery = doc; send(doc) end
advance(1)
assert(before > 0 and discovery.rst.n == 0 and not discovery.rst.q, "reconnect must request a new restore")
COMBAT = true
WC.pad.rows.ui.handler(nil, 34)
assert(WC.sessionState() == "starting" and discovery.rst.q and discovery.pad.detach)
COMBAT = false
fire("PLAYER_REGEN_ENABLED")
assert(not WC.pcIdle and WC.hub.rstDoc().n == before + 1)
WC.pad.detach:GetScript("OnClick")()
assert(WC.pcIdle and not WowCompanionSessionDB.InputDeviceInterfaceStyle)
assert(#ERRS == 0, ERRS[1])
print("PASS streamed detach, combat deferral and reconnect")
""")

polestar, errors = ws.boot_world(order, pre=pre + game + """
options = {["behavior.autoAccept"]=true, ["behavior.autoTurnin"]=false,
           ["qol.sellJunk"]=true, ["qol.buyGoals"]=false, ["qol.autoRepair"]=false}
writes = 0
Polestar = {Get=function(k) return options[k] end,
            Set=function(k,v) options[k] = v; writes = writes+1 end}
""")
assert not errors, errors
polestar.execute("""
assert(writes == 0)
local WC = WowCompanion
SlashCmdList.DSFSESSION("on")
assert(not options["behavior.autoAccept"] and not options["qol.sellJunk"])
WC.pqol.choose(4)
assert(options["qol.autoRepair"])
options["qol.buyGoals"] = true
WC.pqol.apply()
assert(options["qol.buyGoals"])
SlashCmdList.DSFSESSION("off")
assert(options["behavior.autoAccept"] and not options["behavior.autoTurnin"])
assert(options["qol.sellJunk"] and options["qol.buyGoals"] and not options["qol.autoRepair"])
assert(#ERRS == 0, ERRS[1])
print("PASS Polestar session ownership")
""")
