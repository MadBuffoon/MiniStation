-- internal version 1.1.2 | 2026-12-29 | Mass/Power/CPU level badges in preview; bigger paper doll
-- MiniStation: a compact window for switching battleframes.
-- The base code was inspired by SexySteak's original MiniStation (2013):
-- http://forums.firefallthegame.com/community/threads/minified-battleframe-station.2656821/
-- Renovated to work on ARES-35 by MadBuffoon, built with assistance from Grok Bot AI.

-- ARES-35 addons only get these libraries when they ask for them.
require "math";
require "string";
require "table";
require "lib/lib_WebCache"; -- asks the server for each battleframe's Mass/Power/CPU levels

local TERMINAL_FRAME = Component.GetFrame("Terminal_Frame");
local TITLE_TEXT = Component.GetWidget("TitleText");
local CLOSE_BUTTON = Component.GetWidget("Close");
local BODY = Component.GetWidget("Body");
local FOOTER = Component.GetWidget("FooterText");
local PREVIEW = Component.GetWidget("PreviewPanel");
local PREVIEW_NAME = Component.GetWidget("PreviewName");
local PREVIEW_CLASS = Component.GetWidget("PreviewClass");
local PREVIEW_IMAGE = Component.GetWidget("PreviewImage");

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


-- Mass / Power / CPU level badges ------------------------------------------
-- Same look and level colors as the MASS / PWR / CPU row in the inventory,
-- but the number is the battleframe's upgrade level out of 10.

local STAT_KEYS = { "mass", "power", "cpu" };
local STAT_LABELS = { mass = "MASS", power = "PWR", cpu = "CPU" };
-- The inventory's tech tier colors; level 10 uses the orange of legendary rings.
local TIER_COLORS = { none = "#555C63", low = "#C4BDAF", mid = "#9DB831", high = "#2E90BE", legendary = "#FF6630" };
local DOLL_WIDTH = 204;   -- paper doll width must be half its height
local DOLL_HEIGHT = 408;

local statWidgets = {};
for _, k in ipairs(STAT_KEYS) do
	statWidgets[k] = {
		ring = Component.GetWidget("MSConsRing_" .. k),
		icon = Component.GetWidget("MSConsIcon_" .. k),
		lbl = Component.GetWidget("MSConsLbl_" .. k),
		val = Component.GetWidget("MSConsVal_" .. k),
	};
end

local frameLevels = {};     -- [chassis id] = { mass=, power=, cpu= }
local levelSubs = {};       -- urls we already listen to
local previewEntry = nil;   -- the battleframe the preview is showing right now

local function TierColor(tier)
	tier = tonumber(tier);
	if ( tier == nil or tier <= 0 ) then return TIER_COLORS.none; end
	if ( tier <= 5 ) then return TIER_COLORS.low; end
	if ( tier <= 7 ) then return TIER_COLORS.mid; end
	if ( tier <= 9 ) then return TIER_COLORS.high; end
	return TIER_COLORS.legendary;
end

-- The chassis id of a loadout; levels are stored per battleframe type.
local function FrameSdb(entry)
	local items = type(entry) == "table" and type(entry.frame) == "table" and entry.frame.item_types or nil;
	local c = type(items) == "table" and tonumber(items.chassis) or nil;
	if ( c ~= nil and c > 0 ) then return c; end
	return nil;
end

local function CanUseWebCache()
	return WebCache ~= nil
		and type(WebCache.MakeUrl) == "function"
		and type(WebCache.Subscribe) == "function"
		and type(WebCache.Request) == "function";
end

-- Saves a constraint_levels answer: { mass = 0..10, power = 0..10, cpu = 0..10 }.
local function StoreLevels(frameSdb, resp)
	if ( frameSdb == nil or type(resp) ~= "table" ) then return false; end
	local t = {};
	local any = false;
	for _, k in ipairs(STAT_KEYS) do
		local v = resp[k] ~= nil and tonumber(resp[k]) or nil;
		if ( v ~= nil ) then
			v = math.floor(v);
			if ( v < 0 ) then v = 0; end
			if ( v > 10 ) then v = 10; end
			t[k] = v;
			any = true;
		end
	end
	if ( not any ) then return false; end
	frameLevels[tostring(frameSdb)] = t;
	return true;
end

local function ShowLevels(entry)
	local sdb = FrameSdb(entry);
	local levels = sdb ~= nil and frameLevels[tostring(sdb)] or nil;
	for _, k in ipairs(STAT_KEYS) do
		local tier = levels ~= nil and levels[k] or nil;
		local col = TierColor(tier);
		local w = statWidgets[k];
		w.ring:SetParam("tint", col);
		w.icon:SetParam("tint", col);
		w.lbl:SetTextColor(col);
		if ( tier ~= nil ) then
			w.val:SetText(tostring(tier) .. "/10");
			w.val:SetTextColor(col);
		else
			w.val:SetText("-");
			w.val:SetTextColor("#E6ECF2");
		end
	end
end

local function OnLevelsAnswer(frameSdb, resp, err)
	if ( err ) then return; end
	if ( StoreLevels(frameSdb, resp) and previewEntry ~= nil and FrameSdb(previewEntry) == frameSdb ) then
		ShowLevels(previewEntry); -- the answer arrived while this frame is being previewed
	end
end

-- Asks the same server address the inventory and Battleframe Garage use.
local function RequestLevels(frameSdb, force)
	if ( frameSdb == nil or not CanUseWebCache() ) then return; end
	if ( type(Player.GetCharacterId) ~= "function" ) then return; end
	local charId = Player.GetCharacterId();
	if ( charId == nil ) then return; end
	local url = WebCache.MakeUrl("constraint_levels", charId, frameSdb);
	if ( not levelSubs[url] ) then
		WebCache.Subscribe(url, function(resp, err) OnLevelsAnswer(frameSdb, resp, err); end, false);
		levelSubs[url] = true;
	end
	-- Use an answer that is already saved, if there is one.
	if ( type(WebCache.GetCache) == "function" ) then
		local cache = WebCache.GetCache(url);
		if ( type(cache) == "table" ) then
			StoreLevels(frameSdb, cache);
		end
	end
	if ( force or frameLevels[tostring(frameSdb)] == nil ) then
		WebCache.Request(url, force == true);
	end
end

-- Paper doll preview ------------------------------------------------------

local function CanPreview()
	return Paperdoll ~= nil
		and type(Paperdoll.Create) == "function"
		and type(Paperdoll.Release) == "function"
		and type(Paperdoll.ApplyPlayerCharacterInfo) == "function"
		and type(Paperdoll.SetEquipment) == "function";
end

local function HidePreview()
	previewEntry = nil;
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
	do
		local needsCreate = not previewActive;
		if ( not needsCreate and type(Paperdoll.GetDims) == "function" ) then
			needsCreate = not Paperdoll.GetDims();
		end
		if ( needsCreate ) then
			Paperdoll.Release();
			previewActive = true;
			Paperdoll.Create(DOLL_WIDTH, DOLL_HEIGHT); -- width must be half the height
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
	end

	PREVIEW_NAME:SetText(entry.name);
	PREVIEW_CLASS:SetText(entry.className .. (entry.equipped and " (equipped)" or ""));

	-- Level badges for this battleframe (any loadout, not only the equipped one).
	previewEntry = entry;
	local sdb = FrameSdb(entry);
	RequestLevels(sdb, false);
	ShowLevels(entry);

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
			previewEntry = nil;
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
		-- Ask for fresh Mass/Power/CPU levels, so upgrades show up right away.
		if ( type(Player.GetLoadoutList) == "function" ) then
			local all = Player.GetLoadoutList();
			if ( type(all) == "table" ) then
				local asked = {};
				for _, frame in ipairs(all) do
					local sdb = FrameSdb({ frame = frame });
					if ( sdb ~= nil and not asked[sdb] ) then
						asked[sdb] = true;
						RequestLevels(sdb, true);
					end
				end
			end
		end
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
	PREVIEW_IMAGE:SetDims("center-x:50%; top:80; width:" .. DOLL_WIDTH .. "; height:" .. DOLL_HEIGHT);
	for _, k in ipairs(STAT_KEYS) do
		statWidgets[k].lbl:SetText(STAT_LABELS[k]);
	end
	ShowLevels(nil);
	PREVIEW:Show(false);

	-- ARES-35 puts the whole stock station inside this Framework group.
	-- Moving it into an invisible group hides it while MiniStation is enabled.
	local hook = Component.CreateWidget('<Group dimensions="dock:fill;"/>', TERMINAL_FRAME);
	hook:SetParam("alpha", 0);
	Component.FosterWidget("BattleFrameTerminal:Terminal_Frame.Framework", hook);

	TERMINAL_FRAME:SetDims("center-x:50%; center-y:50%; width:1; height:1");
	TERMINAL_FRAME:SetParam("alpha", 0);

	local x = CLOSE_BUTTON:GetChild("X");
	CLOSE_BUTTON:BindEvent("OnMouseEnter", function() x:ParamTo("exposure", 1, 0.15); end);
	CLOSE_BUTTON:BindEvent("OnMouseLeave", function() x:ParamTo("exposure", 0, 0.15); end);
end
