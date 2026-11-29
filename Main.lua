---@class addon
local addon = select(2, ...)
addon.shortName = "BlizzardBars"

--@debug@
_G["BBM"] = addon
--@end-debug@

-- Lua API
-----------------------------------------------------------
-- Up-value any lua functions used here.
local ipairs = ipairs

-- WoW API
-----------------------------------------------------------
-- Up-value any WoW functions used here.
local C_TimerAfter = _G.C_Timer.After
---@type Frame
local QuickKeybindFrame = _G["QuickKeybindFrame"]
---@type Frame
local EditModeManagerFrame = _G["EditModeManagerFrame"]
---@type Frame
local SpellFlyout = _G["SpellFlyout"]
---@type Frame
local GameMenuFrame = _G["GameMenuFrame"]
---@type function
local Settings_OpenToCategory = Settings.OpenToCategory

-- Constants
-----------------------------------------------------------
-- 11.2.7 renamed MainMenuBar to MainActionBar.
local MAIN_BAR = "MainActionBar" -- or "MainMenuBar"
addon.MAIN_BAR = MAIN_BAR
local PET_BAR = "PetActionBar"
addon.PET_BAR = PET_BAR
local PET_ACTION_BUTTON = "PetActionButton"
addon.PET_ACTION_BUTTON = PET_ACTION_BUTTON
-- Shaman totem bar, only present in Forever
local TOTEM_BAR = "MultiCastActionBarFrame"
addon.TOTEM_BAR = TOTEM_BAR

-- Addon Tables
-----------------------------------------------------------

--- Map for created timers. Keys should be the bar names.
---@type table<string, Timer>
addon.timers = {}
--- Map for current bar alpha values. Keys are bar names.
addon.fades = {}
--- Reference map for all bars enumerated in `bar_names`.
addon.bars = {}
--- Reference map for all bar buttons enumerated in `button_names`.
addon.buttons = {}
addon.bar_names = {
	MAIN_BAR,
	"MultiBarBottomLeft",
	"MultiBarBottomRight",
	"MultiBarRight",
	"MultiBarLeft",
	"MultiBar5",
	"MultiBar6",
	"MultiBar7",
	"StanceBar",
	PET_BAR,
}
addon.button_names = {
	"ActionButton",
	"MultiBarBottomLeftButton",
	"MultiBarBottomRightButton",
	"MultiBarRightButton",
	"MultiBarLeftButton",
	"MultiBar5Button",
	"MultiBar6Button",
	"MultiBar7Button",
	"StanceButton",
	PET_ACTION_BUTTON,
}

--- Reference map for frame containers (like BagsBar)
addon.frame_containers = {
	"BagsBar", -- Alpha applied to this container only
}

--- Reference map for frame buttons organized by container
addon.frame_buttons = {
	BagsBar = {
		"MainMenuBarBackpackButton",
		"BagBarExpandToggle",
		"CharacterBag0Slot",
		"CharacterBag1Slot",
		"CharacterBag2Slot",
		"CharacterBag3Slot",
		"CharacterReagentBag0Slot",
	},
	MicroButtons = {
		"CharacterMicroButton",
		"ProfessionMicroButton",
		"PlayerSpellsMicroButton",
		"SpellbookMicroButton", -- Forever
		"TalentMicroButton", -- Forever
		"LegacyMicroButton", -- Forever
		"AchievementMicroButton",
		"QuestLogMicroButton",
		"HousingMicroButton",
		"GuildMicroButton",
		"LFDMicroButton", -- Looking for Group
		"EJMicroButton", -- Adventure Guide
		"CollectionsMicroButton",
		"HelpMicroButton", -- Forever
		"StoreMicroButton",
		"MainMenuMicroButton",
		"QuickJoinToastButton", -- Friends list / Quick Join button (lower left)
		-- "QueueStatusButton", -- LFG status, don't hide
	},
}

--- Reference map for all containers and buttons
addon.containers = {}
addon.frame_button_refs = {}
--- Micro menu background textures, only present in Forever
addon.micro_menu_art = {}
--- Reference map for aura frames (BuffFrame, DebuffFrame)
addon.aura_frames = {}
--- Reference map for aura buttons (the individual aura icons)
addon.aura_buttons = {}
--- Status bars keyed by setting name. Each status bar container has its own instance of every bar.
---@type table<string, Frame[]>
addon.status_bars = {}

-- these are bypasses and control hover callbacks
--- Global hover bypass
addon.enabled = true
--- Skyriding hover bypass
addon.skyriding = false
--- Combat hover bypass
addon.combat = false
--- Generic bypass, currently in use for flyouts
---@type string|nil
addon.bypass = nil
--- Set when another addon controls the action bars; nothing gets hooked
addon.blocked = false

-- Addon Core
-----------------------------------------------------------

-- Your event handler.
-- Any events you add should be handled here.
--- @param event FrameEvent The name of the event that fired.
--- @param ... unknown Any payloads passed by the event handlers.
function addon:OnEvent(event, ...)
	if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_CAN_GLIDE_CHANGED" then self:Skyriding(event, ...) end
	if
		event == "PLAYER_ENTERING_WORLD"
		or event == "UNIT_ENTERED_VEHICLE"
		or event == "UNIT_EXITED_VEHICLE"
		or event == "VEHICLE_UPDATE"
		or event == "UPDATE_BONUS_ACTIONBAR"
	then
		self:Vehicle(event, ...)
	end

	if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
		self:Combat(event == "PLAYER_REGEN_DISABLED")
	end

	if event == "ACTIONBAR_SHOWGRID" then
		self:ShowBars()
	elseif event == "ACTIONBAR_HIDEGRID" then
		self:HideBars()
	end
end

-- Your chat command handler.
---@param editBox table|frame The editbox the command was entered into.
---@param command string The name of the slash command type in.
---@param ... string Any additional arguments passed to your command, all as strings.
function addon:OnChatCommand(editBox, command, ...)
	local function PrintCommands()
		addon:Print([[Available commands:
        - |cff24acf2/bbm|r: Opens the configuration panel
        - |cff24acf2/bbm config|r: Opens the configuration panel
        - |cff24acf2/bbm toggle|r: Make all bars visible temporarily (until /reload or the next toggle)
        - |cff24acf2/bbm help|r: Displays a list of commands
        ]])
	end

	local arg1 = ...
	if not arg1 or arg1 == "" then
		Settings_OpenToCategory(addon.category)
	elseif arg1 == "config" then
		Settings_OpenToCategory(addon.category)
	elseif arg1 == "toggle" then
		if self.blocked then
			self:PrintBlocked()
		else
			self:ToggleBars()
		end
	elseif arg1 == "help" then
		PrintCommands()
	else
		self:Print("Command not recognized.")
		PrintCommands()
	end
end

function addon:PrintBlocked()
	self:Print(self.L["EllesmereUI Action Bars is controlling your action bars, so BlizzardBars_Mouseover is disabled. Disable the EllesmereUI Action Bars addon to use mouseover bars."])
end

-- Initialization.
-- This fires when the addon and its settings are loaded.
function addon:OnInit()
	-- we can access Actions Bars via _G[bar]
	-- populate bar references
	for _, barName in ipairs(self.bar_names) do
		self.bars[barName] = _G[barName]
	end
	-- populate button references
	for i, button_name in ipairs(self.button_names) do
		self.buttons[self.bar_names[i]] = {}
		if i <= 8 then
			-- multi action bars 1 through 8 have 12 buttons
			for j = 1, 12 do
				self.buttons[self.bar_names[i]][j] = _G[button_name .. j]
			end
		else
			-- pet and stance bar only have 10
			for j = 1, 10 do
				self.buttons[self.bar_names[i]][j] = _G[button_name .. j]
			end
		end
	end
	-- if we're always showing the exit vehicle button, skip this
	if not addon.db.Vehicle then
		-- this needs a manual insert, since otherwise this button is never visible
		-- it is a child of the MainMenuBar but isn't enumerated like the regular action buttons
		table.insert(self.buttons[MAIN_BAR], _G["MainMenuBarVehicleLeaveButton"])
	end

	local totemBar = _G[TOTEM_BAR]
	if totemBar then
		table.insert(self.bar_names, TOTEM_BAR)
		self.bars[TOTEM_BAR] = totemBar
		local buttons = {
			_G["MultiCastSummonSpellButton"],
			_G["MultiCastRecallSpellButton"],
			_G["MultiCastFlyoutFrameOpenButton"],
			_G["MultiCastFlyoutFrameCloseButton"],
		}
		for i = 1, 4 do
			table.insert(buttons, _G["MultiCastSlotButton" .. i])
		end
		for i = 1, 12 do
			table.insert(buttons, _G["MultiCastActionButton" .. i])
		end
		self.buttons[TOTEM_BAR] = buttons
	end

	-- populate frame container references
	for _, containerName in ipairs(self.frame_containers) do
		self.containers[containerName] = _G[containerName]
	end

	-- populate frame button references
	for containerName, buttonList in pairs(self.frame_buttons) do
		self.frame_button_refs[containerName] = {}
		for _, buttonName in ipairs(buttonList) do
			local button = _G[buttonName]
			if button then table.insert(self.frame_button_refs[containerName], button) end
		end
	end

	-- BorderArt and BackgroundArt only exist in Forever
	---@type table?
	local microMenu = _G["MicroMenu"]
	if microMenu then
		table.insert(self.micro_menu_art, microMenu.BorderArt)
		table.insert(self.micro_menu_art, microMenu.BackgroundArt)
	end

	-- populate aura frame references
	self.aura_frames["BuffFrame"] = _G["BuffFrame"]
	self.aura_frames["DebuffFrame"] = _G["DebuffFrame"]
	self.aura_frames["TotemFrame"] = _G["TotemFrame"]
	-- aura buttons are created by Blizzard in AuraFrame_OnLoad
	if self.aura_frames["BuffFrame"] and self.aura_frames["BuffFrame"].auraFrames then
		self.aura_buttons["BuffFrame"] = self.aura_frames["BuffFrame"].auraFrames
	end
	if self.aura_frames["DebuffFrame"] and self.aura_frames["DebuffFrame"].auraFrames then
		self.aura_buttons["DebuffFrame"] = self.aura_frames["DebuffFrame"].auraFrames
	end

	local statusBarManager = _G["StatusTrackingBarManager"]
	if statusBarManager then
		local indices = {
			ExperienceBar = StatusTrackingBarInfo.BarsEnum.Experience,
			ReputationBar = StatusTrackingBarInfo.BarsEnum.Reputation,
		}
		for key, index in pairs(indices) do
			self.status_bars[key] = {}
			for _, container in ipairs(statusBarManager.barContainers) do
				table.insert(self.status_bars[key], container.bars[index])
			end
		end
	end

	-- Chat commands
	self:RegisterChatCommand("bbm")
end

-- Enabling.
-- This fires when most of the user interface has been loaded
-- and most data is available to the user.
function addon:OnEnable()
	-- EllesmereUI's action bar module replaces the Blizzard bars this addon fades
	self.blocked = C_AddOns.IsAddOnLoaded("EllesmereUIActionBars")
	if self.blocked then
		self:PrintBlocked()
		return
	end

	-- Skyriding events
	self:RegisterEvent("PLAYER_ENTERING_WORLD")
	self:RegisterEvent("PLAYER_CAN_GLIDE_CHANGED")

	-- Vehicle events
	self:RegisterEvent("UNIT_ENTERED_VEHICLE")
	self:RegisterEvent("UNIT_EXITED_VEHICLE")
	self:RegisterEvent("VEHICLE_UPDATE")
	self:RegisterEvent("UPDATE_BONUS_ACTIONBAR")

	self:RegisterEvent("PLAYER_REGEN_DISABLED")
	self:RegisterEvent("PLAYER_REGEN_ENABLED")

	-- These get called when we're dragging a spell
	self:RegisterEvent("ACTIONBAR_SHOWGRID")
	self:RegisterEvent("ACTIONBAR_HIDEGRID")

	-- in Quick Keybind mode, we wanna show bars
	-- https://www.townlong-yak.com/framexml/live/BindingUtil.lua#164
	QuickKeybindFrame:HookScript("OnShow", function() addon:ShowBars() end)
	QuickKeybindFrame:HookScript("OnHide", function() addon:HideBars() end)

	-- Same thing for Edit Mode
	-- These cause a small hicup if we call it instantly. So a tiny delay fixes that
	EditModeManagerFrame:HookScript("OnShow", function()
		C_TimerAfter(0.05, function() addon:ShowBars(true) end)
	end)
	EditModeManagerFrame:HookScript("OnHide", function()
		-- Use longer delays than OnShow (0.05s) to guarantee execution order
		C_TimerAfter(0.10, function() addon:HideBars(true) end)
		-- Secondary refresh to catch programmatic show/hide from addons like BetterCooldownManager
		-- that open and immediately close the EditMode frame, which could cause race conditions
		C_TimerAfter(0.20, function() addon:RefreshAlpha() end)
	end)

	-- Flyouts are more complicated, but we wanna show the parent bar while they're open
	SpellFlyout:HookScript("OnShow", function() addon:HandleFlyoutShow(addon:GetFlyoutParent()) end)
	SpellFlyout:HookScript("OnHide", function() addon:HandleFlyoutHide() end)
	local totemFlyout = _G["MultiCastFlyoutFrame"]
	if totemFlyout then
		totemFlyout:HookScript("OnShow", function() addon:HandleFlyoutShow(TOTEM_BAR) end)
		totemFlyout:HookScript("OnHide", function() addon:HandleFlyoutHide() end)
	end

	-- Game options menu affects micro button alpha - restore our settings when it closes
	GameMenuFrame:HookScript("OnShow", function() addon:HandleGameMenuShow() end)
	GameMenuFrame:HookScript("OnHide", function() addon:HandleGameMenuHide() end)

	addon:Skyriding()
	addon:HookBars()
	addon:HookMicroMenu()
	addon:HookFrameContainers()
	addon:HookAuraFrame("BuffFrame")
	addon:HookAuraFrame("DebuffFrame")
	addon:HookTotemFrame()
	addon:HookStatusBars()
end
