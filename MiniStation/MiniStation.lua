-- internal version 1.1.0 | 2026-12-29 | ARES-35 renovation: text, errors, cleanup
-- MiniStation: a compact window for switching battleframes.
-- The base code was inspired by SexySteak's original MiniStation (2013):
-- http://forums.firefallthegame.com/community/threads/minified-battleframe-station.2656821/
-- Renovated to work on ARES-35 by MadBuffoon, built with assistance from Grok Bot AI.

local TERMINAL_FRAME = Component.GetFrame("Terminal_Frame");
local TITLE_TEXT = Component.GetWidget("TitleText");
local CLOSE_BUTTON = Component.GetWidget("Close");
local BODY = Component.GetWidget("Body");
local FOOTER = Component.GetWidget("FooterText");
local PREVIEW = Component.GetWidget("PreviewPanel");
local PREVIEW_NAME = Component.GetWidget("PreviewName");
local PREVIEW_CLASS = Component.GetWidget("PreviewClass");

-- The game's internal names, and the names ARES-35 shows to players.
local ARCHTYPES = { "guardian", "berzerker", "medic", "bunker", "recon" };
local ARCH_NAMES = {
	guardian = "Dreadnaught",
	berzerker = "Assault",
	medic = "Biotech",
	bunker = "Engineer",
	recon = "Recon",
	other = "Other",
};

local WINDOW_WIDTH = 340;
local WINDOW_HEIGHT = 540;
local LIST_WIDTH = WINDOW_WIDTH - 24;
local DEFAULT_FOOTER = "Click to switch. Blue = equipped.";

local w_Groups = {};
local bOpened = false;
local openCount = 0;      -- lets an old timer know the window was closed or reopened
local previewActive = false;
local hoveredButton = nil;

-- Paper doll preview ------------------------------------------------------

local function CanPreview()
	return Paperdoll ~= nil
		and type(Paperdoll.Create) == "function"
		and type(Paperdoll.Release) == "function"
		and type(Paperdoll.ApplyPlayerCharacterInfo) == "function"
		and type(Paperdoll.SetEquipment) == "function";
end

local function HidePreview()
	PREVIEW:Show(false);
	if ( previewActive ) then
		previewActive = false;
		Paperdoll.Release();
	end
end

-- Shows any of the player's loadouts, without equipping it.
-- The stock Battleframe Station uses the same Paperdoll calls.
local function ShowPreview(entry)
	local items = entry.frame.item_types;
	if ( not CanPreview() or type(items) ~= "table" or items.chassis == nil ) then
		HidePreview();
		return;
	end

	-- The game only has one paper doll picture, which this window shares with the stock station.
	-- On the first hover, replace the hidden stock station's picture with our own.
	local ok = pcall(function()
		local needsCreate = not previewActive;
		if ( not needsCreate and type(Paperdoll.GetDims) == "function" ) then
			needsCreate = not Paperdoll.GetDims();
		end
		if ( needsCreate ) then
			Paperdoll.Release();
			previewActive = true;
			Paperdoll.Create(192, 384); -- width must be half the height
			if ( type(Paperdoll.SetSpin) == "function" ) then
				Paperdoll.SetSpin(0);
			end
			Paperdoll.ApplyPlayerCharacterInfo();
		end
		Paperdoll.SetEquipment({
			chassisTypeId = items.chassis,
			backpackTypeId = items.backpack,
			weapon1TypeId = items.primary_weapon,
			weapon2TypeId = items.secondary_weapon,
			chassis_visuals = entry.frame.chassis_visuals,
			weapon_a_visuals = entry.frame.weapon_a_visuals,
			weapon_n_visuals = entry.frame.weapon_b_visuals,
		});
	end);

	if ( not ok ) then
		HidePreview(); -- the selector still works without a preview
		return;
	end

	PREVIEW_NAME:SetText(entry.name);
	PREVIEW_CLASS:SetText(entry.className .. (entry.equipped and " (equipped)" or ""));
	PREVIEW:Show(true);
end

-- Building the buttons ----------------------------------------------------

function FreeButtons()
	for i = 1, #w_Groups do
		Component.RemoveWidget(w_Groups[i]);
	end
	w_Groups = {};
end

local function SetColors(button, border, fade, duration)
	local plate = button:GetChild("plate");
	local edge = button:GetChild("border");
	local shade = button:GetChild("fade");
	if ( duration ) then
		plate:ParamTo("tint", border, duration);
		edge:ParamTo("tint", border, duration);
		shade:ParamTo("tint", fade, duration);
	else
		plate:SetParam("tint", border);
		edge:SetParam("tint", border);
		shade:SetParam("tint", fade);
	end
end

-- Collect the player's loadouts into groups. Missing data never stops the window.
local function ReadLoadouts()
	local lists = { other = {} };
	for i = 1, #ARCHTYPES do
		lists[ARCHTYPES[i]] = {};
	end

	local loadouts = Player.GetLoadoutList();
	if ( type(loadouts) ~= "table" ) then
		return lists;
	end

	local currentId = tonumber(Player.GetCurrentLoadoutId());
	for _, frame in ipairs(loadouts) do
		local id = type(frame) == "table" and tonumber(frame.id) or nil;
		if ( id ~= nil ) then
			local arch = type(frame.archtype) == "string" and string.lower(frame.archtype) or "";
			if ( arch == "other" or lists[arch] == nil ) then
				arch = "other"; -- unknown types go into their own "Other" section
			end

			local items = type(frame.item_types) == "table" and frame.item_types or nil;
			local info = nil;
			if ( items and items.chassis ~= nil ) then
				info = Game.GetItemInfoByType(items.chassis);
			end
			if ( type(info) ~= "table" ) then
				info = {};
			end

			local className = ARCH_NAMES[arch];
			local name = info.name;
			if ( name == nil or tostring(name) == "" ) then
				name = frame.name;
			end
			if ( name == nil or tostring(name) == "" ) then
				name = className .. " battleframe";
			end

			table.insert(lists[arch], {
				id = id,
				frame = frame,
				arch = arch,
				className = className,
				name = tostring(name),
				icon = info.web_icon,
				equipped = (id == currentId),
			});
		end
	end

	for _, list in pairs(lists) do
		table.sort(list, function(a, b) return a.id < b.id; end);
	end
	return lists;
end

local function CreateButton(parent, entry, left, size)
	local button = Component.CreateWidget("Button", parent);
	button:SetDims("left:" .. left .. "; width:" .. size .. "; top:0; height:" .. size);
	local box = button:GetChild("box");

	if ( type(entry.icon) == "string" and entry.icon ~= "" ) then
		button:GetChild("icon"):SetUrl(entry.icon);
	else
		-- Use the game's class icon when the item picture is missing.
		local fallback = button:GetChild("fallback");
		button:GetChild("icon"):Show(false);
		if ( entry.arch ~= "other" ) then
			fallback:SetRegion(entry.arch);
		end
		fallback:Show(true);
	end

	if ( entry.equipped ) then
		SetColors(button, "2277AA", "002244");
	end

	box:BindEvent("OnMouseEnter", function()
		if ( not bOpened ) then return; end
		hoveredButton = button;
		if ( not entry.equipped ) then
			SetColors(button, "BB7722", "442200", 0.1);
		end
		FOOTER:SetText(entry.name .. (entry.equipped and " (equipped)" or ""));
		ShowPreview(entry);
	end);

	box:BindEvent("OnMouseLeave", function()
		if ( not entry.equipped ) then
			SetColors(button, "50575D", "1C2023", 0.1);
		end
		-- Only clear the preview if another button hasn't taken over already.
		if ( hoveredButton == button ) then
			hoveredButton = nil;
			FOOTER:SetText(DEFAULT_FOOTER);
			PREVIEW:Show(false);
		end
	end);

	box:BindEvent("OnMouseUp", function()
		if ( not bOpened ) then return; end
		if ( not entry.equipped ) then
			Player.EquipLoadout(entry.id);
		end
		OnClose();
	end);
end

function CreateButtons(count)
	-- Ignore this timer if the window closed or reopened before it finished.
	if ( not bOpened or count ~= openCount ) then
		return;
	end
	FreeButtons();
	hoveredButton = nil;
	FOOTER:SetText(DEFAULT_FOOTER);

	local lists = ReadLoadouts();
	local sections = {};
	for i = 1, #ARCHTYPES do
		table.insert(sections, ARCHTYPES[i]);
	end
	if ( #lists.other > 0 ) then
		table.insert(sections, "other");
	end

	-- Share the space evenly so every section fits above the footer.
	local bodyHeight = WINDOW_HEIGHT - 42;
	local sectionHeight = math.floor((bodyHeight - 12 - 44) / #sections);

	for i = 1, #sections do
		local arch = sections[i];
		local list = lists[arch];
		local group = Component.CreateWidget("FramesGroup", BODY);
		group:SetDims("left:12; width:" .. LIST_WIDTH .. "; top:" .. (12 + (i - 1) * sectionHeight) .. "; height:" .. (sectionHeight - 4));
		group:GetChild("Archtype"):SetText(ARCH_NAMES[arch]);
		group:GetChild("Empty"):SetText(#list == 0 and "No battleframes" or "");
		table.insert(w_Groups, group);

		-- Make smaller buttons only if there are too many to fit in the row.
		local gap = 10;
		local size = math.min(48, sectionHeight - 33);
		if ( #list > 0 ) then
			size = math.min(size, math.floor((LIST_WIDTH - gap * (#list - 1)) / #list));
			size = math.max(size, 1);
		end

		local buttons = group:GetChild("Buttons");
		buttons:SetDims("left:0; width:100%; top:29; height:" .. size);
		for j = 1, #list do
			CreateButton(buttons, list[j], (j - 1) * (size + gap), size);
		end
	end

	-- Make sure the mouse cursor is showing, even if the hidden stock station changed it.
	Component.SetInputMode("cursor");
end

-- Opening and closing -----------------------------------------------------

function OnTerminalAuthorized(args)
	if ( type(args) ~= "table" ) then
		return;
	end
	if ( args.terminal_type == "LOADOUT_SELECTOR" ) then
		openCount = openCount + 1;
		bOpened = true;
		FreeButtons();
		HidePreview();
		hoveredButton = nil;
		TITLE_TEXT:SetText("BATTLEFRAME STATION");
		FOOTER:SetText(DEFAULT_FOOTER);

		TERMINAL_FRAME:Show(true);
		TERMINAL_FRAME:ParamTo("alpha", 1, 0.3);
		TERMINAL_FRAME:MoveTo("center-x:50%; center-y:50%; width:" .. WINDOW_WIDTH .. "; height:" .. WINDOW_HEIGHT, 0.3, 0, "ease-in");
		Component.SetInputMode("cursor");
		callback(CreateButtons, openCount, 0.3);
	elseif ( bOpened ) then
		OnClose();
	end
end

function OnClose()
	if ( not bOpened ) then
		return;
	end
	bOpened = false;
	hoveredButton = nil;
	HidePreview();
	FreeButtons();

	TERMINAL_FRAME:MoveTo("center-x:50%; center-y:50%; width:1; height:1", 0.1);
	TERMINAL_FRAME:ParamTo("alpha", 0, 0.1);
	TERMINAL_FRAME:Hide(true, 0.1);

	-- Close the stock Battleframe Station too, so both stay in sync.
	Component.GenerateEvent("MY_BATTLEFRAME_TERMINAL", {show = false});
	-- Give mouse control back to the game, like the stock panels do.
	Component.SetInputMode(nil);
end

function OnComponentLoad()
	TITLE_TEXT:SetText("BATTLEFRAME STATION");
	FOOTER:SetText(DEFAULT_FOOTER);
	PREVIEW_NAME:SetText("");
	PREVIEW_CLASS:SetText("");
	PREVIEW:Show(false);

	-- ARES-35 puts the whole stock station inside this Framework group.
	-- Moving it into an invisible group hides it while MiniStation is enabled.
	local hook = Component.CreateWidget('<Group dimensions="dock:fill;"/>', TERMINAL_FRAME);
	hook:SetParam("alpha", 0);
	local ok = pcall(function()
		Component.FosterWidget("BattleFrameTerminal:Terminal_Frame.Framework", hook);
	end);
	if ( not ok ) then
		log("MiniStation: could not hide the stock Battleframe Station.");
	end

	TERMINAL_FRAME:SetDims("center-x:50%; center-y:50%; width:1; height:1");
	TERMINAL_FRAME:SetParam("alpha", 0);

	local x = CLOSE_BUTTON:GetChild("X");
	CLOSE_BUTTON:BindEvent("OnMouseEnter", function() x:ParamTo("exposure", 1, 0.15); end);
	CLOSE_BUTTON:BindEvent("OnMouseLeave", function() x:ParamTo("exposure", 0, 0.15); end);
end
