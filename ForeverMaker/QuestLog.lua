-- Our quest log. Leatrix only resizes Blizzard's QuestLogFrame, so this window is drawn here.
-- Left list, right page, goal counts, and the story. Close.
-- List rows are plain buttons. Forever has no QuestLogTitleButtonTemplate, and inheriting it
-- stops the redraw after a save. See README.md.
-- The companion writes accepted quests into the inbox. This window only shows them.

ForeverMaker = ForeverMaker or {}

local log
local listButtons = {}
local goalLines = {}
local ROW_H = 16
local LIST_W = 220
local LIST_H = 364
local ICON = 18
local ICON_GAP = 6

local function AllDone(quest)
	return ForeverMaker.GoalsComplete(quest)
end

local function CompletionText(completed)
	if type(completed) ~= "table" or type(completed.character) ~= "string" or type(completed.level) ~= "number" or type(completed.at) ~= "number" then
		return nil
	end
	local who = completed.character
	if type(completed.realm) == "string" and completed.realm ~= "" then
		who = who .. " " .. completed.realm
	end
	local whenText = completed.at
	if date then
		whenText = date("%B %d, %Y, %I:%M %p", completed.at)
	end
	return "Completed by " .. who .. " at level " .. completed.level .. ".\n" .. whenText
end

local function SelectedQuest()
	local id = ForeverMaker.selectedId
	if id and ForeverMakerDB and ForeverMakerDB.quests and ForeverMakerDB.quests[id] then
		return ForeverMakerDB.quests[id]
	end
	return nil
end

local function TextHeight(fs, text)
	local height = fs:GetStringHeight()
	if height and height >= 14 then
		return height
	end
	local perLine = 40
	local lines = math.ceil((text and #text or 0) / perLine)
	if lines < 1 then
		lines = 1
	end
	return lines * 14
end

-- A wrapped title is taller than one row. Measure it so the next quest starts below it.
local function ListRowHeight(fs, text)
	local height = fs:GetStringHeight() or 0
	local lines = 0
	if fs.GetNumLines then
		lines = fs:GetNumLines() or 0
	end
	local fromLines = 0
	if lines > 1 then
		fromLines = lines * ROW_H
	end
	if height >= 12 or fromLines > 0 then
		if fromLines > height then
			height = fromLines
		end
		return height + 4
	end
	local width = fs:GetWidth()
	if not width or width < 40 then
		width = LIST_W - 32
	end
	local plain = (text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local perLine = math.floor(width / 8)
	if perLine < 8 then
		perLine = 8
	end
	lines = math.ceil(#plain / perLine)
	if lines < 1 then
		lines = 1
	end
	return lines * ROW_H + 4
end

local function Place(fs, anchor, y)
	fs:ClearAllPoints()
	fs:SetPoint("TOPLEFT", anchor, "TOPLEFT", 12, y)
	fs:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -28, y)
end

-- have and acquire goals name an item. kill and quest goals do not.
local function GoalItemId(goal)
	if type(goal) ~= "table" or goal.idType ~= "item" or type(goal.gameId) ~= "number" then
		return nil
	end
	if goal.gameId < 1 then
		return nil
	end
	return goal.gameId
end

-- Ask once. A cache event redraws the page, and asking again from that redraw would loop.
local itemAsked = {}

local function AskForItem(itemId)
	if itemAsked[itemId] then
		return
	end
	itemAsked[itemId] = true
	if C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then
		pcall(C_Item.RequestLoadItemDataByID, itemId)
	elseif type(GetItemInfo) == "function" then
		pcall(GetItemInfo, itemId)
	end
end

-- The icon file is often ready before the tooltip text.
local function ItemTexture(itemId)
	local texture
	if C_Item and type(C_Item.GetItemIconByID) == "function" then
		local ok, icon = pcall(C_Item.GetItemIconByID, itemId)
		if ok and icon and icon ~= 0 and icon ~= "" then
			texture = icon
		end
	end
	if not texture and type(GetItemIcon) == "function" then
		local ok, icon = pcall(GetItemIcon, itemId)
		if ok and icon and icon ~= 0 and icon ~= "" then
			texture = icon
		end
	end
	if not texture and type(GetItemInfo) == "function" then
		local ok, _, _, _, _, _, _, _, _, _, icon = pcall(GetItemInfo, itemId)
		if ok and icon and icon ~= 0 and icon ~= "" then
			texture = icon
		end
	end
	AskForItem(itemId)
	return texture
end

local function HideItemTooltip()
	if GameTooltip and GameTooltip.Hide then
		pcall(function()
			GameTooltip:Hide()
		end)
	end
end

local function ShowItemTooltip(owner, itemId)
	if not GameTooltip or type(itemId) ~= "number" then
		return
	end
	local placed = pcall(function()
		GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	end)
	if not placed then
		return
	end
	if type(GameTooltip.SetItemByID) == "function" then
		pcall(GameTooltip.SetItemByID, GameTooltip, itemId)
	end
	if type(GameTooltip.SetHyperlink) == "function" then
		pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. itemId)
	end
	if GameTooltip.Show then
		pcall(function()
			GameTooltip:Show()
		end)
	end
end

local function OurTooltip()
	if not GameTooltip or type(GameTooltip.GetOwner) ~= "function" then
		return nil
	end
	local ok, owner = pcall(GameTooltip.GetOwner, GameTooltip)
	if not ok or not owner then
		return nil
	end
	for i = 1, #goalLines do
		if goalLines[i].icon == owner then
			return owner
		end
	end
	return nil
end

-- A cache event can arrive while the cursor is still on the icon. Refresh that tip, and leave every other tip alone.
local function SyncItemTooltip()
	local owner = OurTooltip()
	if not owner then
		return
	end
	local row = owner:GetParent()
	if row and row.itemId and owner:IsShown() then
		ShowItemTooltip(owner, row.itemId)
	else
		HideItemTooltip()
	end
end

local function PlaceGoal(row, anchor, y, textLeft)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", anchor, "TOPLEFT", 12, y)
	row:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -28, y)
	row.label:ClearAllPoints()
	row.label:SetPoint("TOPLEFT", row, "TOPLEFT", textLeft, 0)
	row.label:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
end

function ForeverMaker.RefreshLog()
	if not log then
		return
	end
	ForeverMaker.EnsureDB()
	local order = ForeverMakerDB.order
	if ForeverMaker.selectedId == nil and order[1] then
		ForeverMaker.selectedId = order[1]
	end
	if ForeverMaker.selectedId and not ForeverMakerDB.quests[ForeverMaker.selectedId] then
		ForeverMaker.selectedId = order[1]
	end

	local listChild = log.listChild
	local listY = 0
	for i, id in ipairs(order) do
		local button = listButtons[i]
		if not button then
			-- Forever has no Classic QuestLogTitleButtonTemplate. Inheriting it errors
			-- after Save, so the quest is stored and the list stays at zero.
			button = CreateFrame("Button", nil, listChild)
			button:SetWidth(LIST_W - 8)
			button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
			local bar = button:GetHighlightTexture()
			if bar then
				bar:SetBlendMode("ADD")
				bar:SetVertexColor(1, 0.82, 0)
			end
			button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			button.label:SetPoint("TOPLEFT", 4, -2)
			button.label:SetWidth(LIST_W - 32)
			button.label:SetJustifyH("LEFT")
			button.label:SetJustifyV("TOP")
			if button.label.SetWordWrap then
				button.label:SetWordWrap(true)
			end
			button.check = button:CreateTexture(nil, "OVERLAY")
			button.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
			button.check:SetSize(16, 16)
			button.check:SetPoint("RIGHT", -2, 0)
			button.check:Hide()
			button:SetScript("OnClick", function(self)
				ForeverMaker.selectedId = self.questId
				ForeverMaker.RefreshLog()
			end)
			listButtons[i] = button
		end
		local quest = ForeverMakerDB.quests[id]
		button.questId = id
		local title = quest.title or ""
		local limitText = ForeverMaker.LevelLimitText(quest)
		local past = limitText and UnitLevel and not ForeverMaker.MeetsLevelLimit(quest, UnitLevel("player"))
		if past then
			title = "|cffff4040Past " .. limitText .. "|r  " .. title
		elseif limitText then
			title = "|cffffd100" .. limitText .. "|r  " .. title
		end
		button.label:SetText(title)
		local rowH = math.max(ROW_H, ListRowHeight(button.label, title))
		button:SetHeight(rowH)
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", listChild, "TOPLEFT", 0, -listY)
		listY = listY + rowH
		if id == ForeverMaker.selectedId then
			button:LockHighlight()
		else
			button:UnlockHighlight()
		end
		if button.check then
			button.check:SetShown(AllDone(quest))
		end
		button:Show()
	end
	listChild:SetHeight(math.max(listY, 1))
	for i = #order + 1, #listButtons do
		listButtons[i]:Hide()
	end
	log.count:SetText("Quests: " .. #order)

	local quest = SelectedQuest()
	local showPage = quest ~= nil
	log.empty:SetShown(not showPage)
	log.detail:SetShown(showPage)
	if not quest then
		if OurTooltip() then
			HideItemTooltip()
		end
		return
	end

	local child = log.detailChild
	log.title:SetText(quest.title or "")
	local y = -12 - TextHeight(log.title, quest.title) - 10
	local limitText = ForeverMaker.LevelLimitText(quest)
	if limitText then
		log.constraintHeader:Show()
		log.constraintNote:Show()
		log.constraintLine:Show()
		local past = UnitLevel and not ForeverMaker.MeetsLevelLimit(quest, UnitLevel("player"))
		if past then
			log.constraintLine:SetText("|cffff4040" .. limitText .. " — you are past this limit|r")
		else
			log.constraintLine:SetText("|cffffd100" .. limitText .. "|r")
		end
		Place(log.constraintHeader, child, y)
		y = y - TextHeight(log.constraintHeader, "Constraints") - 4
		Place(log.constraintNote, child, y)
		y = y - TextHeight(log.constraintNote, "Keep within these limits while completing the quest.") - 4
		Place(log.constraintLine, child, y)
		y = y - TextHeight(log.constraintLine, limitText) - 10
	else
		log.constraintHeader:Hide()
		log.constraintNote:Hide()
		log.constraintLine:Hide()
	end
	for i = 1, 20 do
		local row = goalLines[i]
		local goal = quest.goals[i]
		if goal then
			local text = goal.name .. ": " .. goal.count .. "/" .. goal.quantity
			local itemId = GoalItemId(goal)
			row.itemId = itemId
			local textLeft = 0
			if itemId then
				local texture = ItemTexture(itemId) or "Interface\\Icons\\INV_Misc_QuestionMark"
				pcall(function()
					row.icon.texture:SetTexture(texture)
					row.icon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
				end)
				row.icon:Show()
				textLeft = ICON + ICON_GAP
			else
				row.icon:Hide()
			end
			row.label:SetText(text)
			row:Show()
			PlaceGoal(row, child, y, textLeft)
			local height = TextHeight(row.label, text)
			if itemId and height < ICON then
				height = ICON
			end
			row:SetHeight(height)
			y = y - height - 6
		else
			row.itemId = nil
			row.icon:Hide()
			row:Hide()
		end
	end
	SyncItemTooltip()
	if quest.desc and quest.desc ~= "" then
		log.descHeader:Show()
		log.desc:Show()
		Place(log.descHeader, child, y - 8)
		y = y - 8 - TextHeight(log.descHeader, "Description") - 6
		log.desc:SetText(quest.desc)
		Place(log.desc, child, y)
		y = y - TextHeight(log.desc, quest.desc) - 12
	else
		log.descHeader:Hide()
		log.desc:Hide()
	end
	local doneText = CompletionText(quest.completed)
	if doneText then
		log.completed:SetText(doneText)
		log.completed:Show()
		Place(log.completed, child, y - 8)
		y = y - 8 - TextHeight(log.completed, doneText) - 8
	else
		log.completed:Hide()
	end
	child:SetHeight(math.max(20 - y, log.detail:GetHeight()))
end

local function BuildLog()
	local frame = CreateFrame("Frame", "ForeverMakerQuestLog", UIParent, "BackdropTemplate")
	frame:SetSize(680, 440)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("MEDIUM")
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true,
		tileSize = 32,
		edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 },
	})
	frame:SetBackdropColor(1, 1, 1, 1)
	frame:Hide()
	tinsert(UISpecialFrames, "ForeverMakerQuestLog")

	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOP", 0, -16)
	title:SetText("Quest Log")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	local count = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	count:SetPoint("TOPRIGHT", -40, -40)
	count:SetText("Quests: 0")

	local listWell = frame:CreateTexture(nil, "BACKGROUND")
	listWell:SetPoint("TOPLEFT", 16, -66)
	listWell:SetPoint("BOTTOMLEFT", 16, 48)
	listWell:SetWidth(236)
	listWell:SetColorTexture(0.05, 0.04, 0.03, 1)

	local list = CreateFrame("ScrollFrame", nil, frame)
	list:SetPoint("TOPLEFT", listWell, "TOPLEFT", 4, -4)
	list:SetPoint("BOTTOMRIGHT", listWell, "BOTTOMRIGHT", -4, 4)
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(self, delta)
		local step = ROW_H * 3
		local nextScroll = self:GetVerticalScroll() - (delta * step)
		if nextScroll < 0 then
			nextScroll = 0
		end
		local maxScroll = self:GetVerticalScrollRange()
		if nextScroll > maxScroll then
			nextScroll = maxScroll
		end
		self:SetVerticalScroll(nextScroll)
	end)
	local listChild = CreateFrame("Frame", nil, list)
	listChild:SetSize(220, LIST_H)
	list:SetScrollChild(listChild)

	local parchment = frame:CreateTexture(nil, "BACKGROUND")
	parchment:SetPoint("TOPLEFT", listWell, "TOPRIGHT", 8, 0)
	parchment:SetPoint("BOTTOMRIGHT", -16, 48)
	parchment:SetTexture("Interface\\QuestFrame\\QuestBG")
	parchment:SetTexCoord(0.09, 0.50, 0.08, 0.56)

	local detail = CreateFrame("ScrollFrame", "ForeverMakerQuestDetail", frame, "UIPanelScrollFrameTemplate")
	detail:SetPoint("TOPLEFT", parchment, "TOPLEFT", 12, -8)
	detail:SetPoint("BOTTOMRIGHT", parchment, "BOTTOMRIGHT", -26, 8)
	local scrollBgLeft = _G["ForeverMakerQuestDetailScrollBackgroundTopLeft"]
	local scrollBgRight = _G["ForeverMakerQuestDetailScrollBackgroundBottomRight"]
	if scrollBgLeft then
		scrollBgLeft:Hide()
	end
	if scrollBgRight then
		scrollBgRight:Hide()
	end
	local detailChild = CreateFrame("Frame", nil, detail)
	detailChild:SetSize(400, 330)
	detail:SetScrollChild(detailChild)

	local pageTitle = detailChild:CreateFontString(nil, "OVERLAY", "QuestTitleFont")
	pageTitle:SetPoint("TOPLEFT", 12, -12)
	pageTitle:SetPoint("RIGHT", -28, 0)
	pageTitle:SetJustifyH("LEFT")

	for i = 1, 20 do
		-- A plain button, not ItemButtonTemplate. Forever is missing other Blizzard templates,
		-- and a missing template here would stop the whole page from drawing.
		local row = CreateFrame("Frame", nil, detailChild)
		row:SetHeight(ICON)
		local icon = CreateFrame("Button", nil, row)
		icon:SetSize(ICON, ICON)
		icon:SetPoint("TOPLEFT", 0, 0)
		local texture = icon:CreateTexture(nil, "ARTWORK")
		texture:SetAllPoints()
		icon.texture = texture
		icon:SetScript("OnEnter", function(self)
			local itemId = self:GetParent().itemId
			if itemId then
				ShowItemTooltip(self, itemId)
			end
		end)
		icon:SetScript("OnLeave", HideItemTooltip)
		icon:Hide()
		row.icon = icon
		local line = row:CreateFontString(nil, "OVERLAY", "QuestFontNormalSmall")
		line:SetJustifyH("LEFT")
		line:SetJustifyV("TOP")
		row.label = line
		row:Hide()
		goalLines[i] = row
	end

	local constraintHeader = detailChild:CreateFontString(nil, "OVERLAY", "QuestTitleFont")
	constraintHeader:SetJustifyH("LEFT")
	constraintHeader:SetText("Constraints")
	constraintHeader:Hide()
	local constraintNote = detailChild:CreateFontString(nil, "OVERLAY", "QuestFont")
	constraintNote:SetJustifyH("LEFT")
	constraintNote:SetText("Keep within these limits while completing the quest.")
	constraintNote:Hide()
	local constraintLine = detailChild:CreateFontString(nil, "OVERLAY", "QuestFont")
	constraintLine:SetJustifyH("LEFT")
	constraintLine:Hide()

	local descHeader = detailChild:CreateFontString(nil, "OVERLAY", "QuestTitleFont")
	descHeader:SetJustifyH("LEFT")
	descHeader:SetText("Description")
	descHeader:Hide()
	local desc = detailChild:CreateFontString(nil, "OVERLAY", "QuestFont")
	desc:SetJustifyH("LEFT")
	desc:SetJustifyV("TOP")
	desc:Hide()
	local completed = detailChild:CreateFontString(nil, "OVERLAY", "QuestFont")
	completed:SetJustifyH("LEFT")
	completed:SetJustifyV("TOP")
	completed:Hide()

	local empty = frame:CreateFontString(nil, "OVERLAY", "QuestFont")
	empty:SetPoint("LEFT", detail, "LEFT", 24, 0)
	empty:SetPoint("RIGHT", detail, "RIGHT", -36, 0)
	empty:SetJustifyH("CENTER")
	empty:SetText("Accepted quests show up here after a reload.")

	local closeButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	closeButton:SetSize(80, 22)
	closeButton:SetPoint("BOTTOMRIGHT", -18, 16)
	closeButton:SetText("Close")
	closeButton:SetScript("OnClick", function()
		frame:Hide()
	end)

	frame.listChild = listChild
	frame.detail = detail
	frame.detailChild = detailChild
	frame.title = pageTitle
	frame.constraintHeader = constraintHeader
	frame.constraintNote = constraintNote
	frame.constraintLine = constraintLine
	frame.descHeader = descHeader
	frame.desc = desc
	frame.completed = completed
	frame.empty = empty
	frame.count = count
	frame:SetScript("OnShow", ForeverMaker.RefreshLog)
	log = frame
	frame:SetScript("OnHide", function()
		if OurTooltip() then
			HideItemTooltip()
		end
	end)
	frame:SetScript("OnEvent", function()
		if frame:IsShown() then
			ForeverMaker.RefreshLog()
		end
	end)
	local function Listen(event)
		pcall(function()
			frame:RegisterEvent(event)
		end)
	end
	Listen("GET_ITEM_INFO_RECEIVED")
	Listen("ITEM_DATA_LOAD_RESULT")
end

function ForeverMaker.ToggleLog()
	if not log then
		return
	end
	if log:IsShown() then
		log:Hide()
	else
		log:Show()
	end
end

function ForeverMaker.BuildFrames()
	if log then
		return
	end
	BuildLog()
end
