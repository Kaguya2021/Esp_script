--!strict
-- ESPPlayer: LocalScript для StarterPlayer > StarterPlayerScripts

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

---------------------------------------------------------------------------
-- НАСТРОЙКИ
---------------------------------------------------------------------------
local CONFIG = {
	MaxDistance = 20,        -- радиус в studs
	UpdateInterval = 0.1,    -- обновление данных (10 раз в секунду)
	FadeTime = 0.25,         -- появление и исчезновение, секунды

	EnemyColor = Color3.fromRGB(255, 70, 90),
	TeamColor = Color3.fromRGB(60, 255, 150),
	TextColor = Color3.fromRGB(245, 245, 255),
	LowHealthColor = Color3.fromRGB(255, 60, 60),
	FullHealthColor = Color3.fromRGB(60, 255, 130),

	HighlightFill = 0.75,    -- прозрачность заливки (0..1)
	BoxFill = 0.92,          -- прозрачность фона рамки (0..1)

	BoxWidth = 4.5,          -- размер рамки в studs
	BoxHeight = 6,
}

local ACCENT_ON = Color3.fromRGB(0, 255, 170)
local ACCENT_OFF = Color3.fromRGB(110, 110, 135)
local BACKGROUND = Color3.fromRGB(16, 17, 26)

-- Поля вокруг рамки в пикселях, чтобы текст и HP не наезжали на неё
local MARGIN_X = 50
local MARGIN_Y = 24

type FadeItem = { object: Instance, property: string, base: number }
type Record = {
	character: Model,
	root: BasePart,
	humanoid: Humanoid,
	billboard: BillboardGui,
	highlight: Highlight,
	stroke: UIStroke,
	boxFill: Frame,
	nameLabel: TextLabel,
	infoLabel: TextLabel,
	healthFill: Frame,
	fadeItems: { FadeItem },
	alpha: number,
	target: number,
}

local records: { [Player]: Record } = {}
local playerConnections: { [Player]: RBXScriptConnection } = {}
local enabled = false
local renderConnection: RBXScriptConnection? = nil
local elapsed = 0

---------------------------------------------------------------------------
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
---------------------------------------------------------------------------
local function create(className: string, properties: { [string]: any }, parent: Instance?): any
	local object = Instance.new(className)
	for key, value in properties do
		(object :: any)[key] = value
	end
	object.Parent = parent
	return object
end

local function tween(object: Instance, duration: number, goal: { [string]: any })
	TweenService:Create(object, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
end

local function getCharacterParts(player: Player): (Model?, BasePart?, Humanoid?)
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil, nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil, nil, nil
	end
	return character, root, humanoid
end

local function getColor(player: Player): Color3
	if not player.Neutral and player.Team ~= nil and player.Team == localPlayer.Team then
		return CONFIG.TeamColor
	end
	return CONFIG.EnemyColor
end

---------------------------------------------------------------------------
-- СОЗДАНИЕ И УДАЛЕНИЕ ESP
---------------------------------------------------------------------------
local highlightFolder: Folder? = nil

local function getHighlightFolder(): Folder
	if not highlightFolder or not highlightFolder.Parent then
		highlightFolder = create("Folder", { Name = "ESP_Highlights" }, Workspace)
	end
	return highlightFolder :: Folder
end

local function applyAlpha(record: Record)
	for _, item in record.fadeItems do
		-- alpha 0 = невидимо, alpha 1 = базовая прозрачность
		(item.object :: any)[item.property] = 1 - (1 - item.base) * record.alpha
	end
end

local function destroyRecord(player: Player)
	local record = records[player]
	if record then
		record.billboard:Destroy()
		record.highlight:Destroy()
		records[player] = nil
	end
end

local function createLabel(parent: Instance, position: UDim2, font: Enum.Font, textSize: number): TextLabel
	return create("TextLabel", {
		BackgroundTransparency = 1,
		Position = position,
		Size = UDim2.new(1, 0, 0, MARGIN_Y - 4),
		Font = font,
		TextSize = textSize,
		TextColor3 = CONFIG.TextColor,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.35,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, parent)
end

local function createRecord(player: Player, character: Model, root: BasePart, humanoid: Humanoid): Record
	local billboard: BillboardGui = create("BillboardGui", {
		Name = "ESP_" .. player.UserId,
		Adornee = root,
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		-- Scale = studs, Offset = пиксельные поля для текста
		Size = UDim2.new(CONFIG.BoxWidth, MARGIN_X * 2, CONFIG.BoxHeight, MARGIN_Y * 2),
	}, playerGui)

	local boxFill: Frame = create("Frame", {
		Position = UDim2.fromOffset(MARGIN_X, MARGIN_Y),
		Size = UDim2.new(1, -MARGIN_X * 2, 1, -MARGIN_Y * 2),
		BorderSizePixel = 0,
	}, billboard)
	create("UICorner", { CornerRadius = UDim.new(0, 4) }, boxFill)
	local stroke: UIStroke = create("UIStroke", { Thickness = 1.5 }, boxFill)

	local nameLabel = createLabel(billboard, UDim2.fromOffset(0, 0), Enum.Font.GothamBold, 14)
	nameLabel.Text = player.DisplayName
	local infoLabel = createLabel(billboard, UDim2.new(0, 0, 1, -MARGIN_Y + 4), Enum.Font.GothamMedium, 12)

	local healthBack: Frame = create("Frame", {
		Position = UDim2.fromOffset(MARGIN_X - 10, MARGIN_Y),
		Size = UDim2.new(0, 5, 1, -MARGIN_Y * 2),
		BackgroundColor3 = BACKGROUND,
		BorderSizePixel = 0,
	}, billboard)
	local healthFill: Frame = create("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 0,
	}, healthBack)

	local highlight: Highlight = create("Highlight", {
		Adornee = character,
		DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
	}, getHighlightFolder())

	local record: Record = {
		character = character,
		root = root,
		humanoid = humanoid,
		billboard = billboard,
		highlight = highlight,
		stroke = stroke,
		boxFill = boxFill,
		nameLabel = nameLabel,
		infoLabel = infoLabel,
		healthFill = healthFill,
		fadeItems = {
			{ object = boxFill, property = "BackgroundTransparency", base = CONFIG.BoxFill },
			{ object = stroke, property = "Transparency", base = 0 },
			{ object = nameLabel, property = "TextTransparency", base = 0 },
			{ object = nameLabel, property = "TextStrokeTransparency", base = 0.35 },
			{ object = infoLabel, property = "TextTransparency", base = 0 },
			{ object = infoLabel, property = "TextStrokeTransparency", base = 0.35 },
			{ object = healthBack, property = "BackgroundTransparency", base = 0.25 },
			{ object = healthFill, property = "BackgroundTransparency", base = 0 },
			{ object = highlight, property = "FillTransparency", base = CONFIG.HighlightFill },
			{ object = highlight, property = "OutlineTransparency", base = 0 },
		},
		alpha = 0,
		target = 1,
	}
	applyAlpha(record)
	records[player] = record
	return record
end

---------------------------------------------------------------------------
-- ОБНОВЛЕНИЕ
---------------------------------------------------------------------------
local function updatePlayer(player: Player, myRoot: BasePart?)
	if player == localPlayer then
		return
	end

	local record = records[player]
	local character, root, humanoid = getCharacterParts(player)

	-- Умер, исчез или возродился: старый ESP удаляется
	if record and (record.character ~= character or record.root ~= root) then
		destroyRecord(player)
		record = nil
	end

	if not character or not root or not humanoid then
		return
	end

	local distance = if myRoot then (root.Position - myRoot.Position).Magnitude else math.huge
	local inRange = enabled and distance <= CONFIG.MaxDistance

	if inRange and not record then
		record = createRecord(player, character, root, humanoid)
	end
	if not record then
		return
	end

	record.target = if inRange then 1 else 0
	if not inRange then
		return
	end

	local color = getColor(player)
	record.stroke.Color = color
	record.boxFill.BackgroundColor3 = color
	record.highlight.FillColor = color
	record.highlight.OutlineColor = color

	local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
	record.healthFill.BackgroundColor3 = CONFIG.LowHealthColor:Lerp(CONFIG.FullHealthColor, ratio)
	tween(record.healthFill, CONFIG.UpdateInterval, { Size = UDim2.fromScale(1, ratio) })
	record.infoLabel.Text = string.format("%.1f studs | %d HP", distance, math.ceil(humanoid.Health))
end

local function updateAll()
	local _, myRoot = getCharacterParts(localPlayer)
	for _, player in Players:GetPlayers() do
		updatePlayer(player, myRoot)
	end
end

local function onRender(deltaTime: number)
	elapsed += deltaTime
	if elapsed >= CONFIG.UpdateInterval then
		elapsed = 0
		updateAll()
	end

	local step = deltaTime / CONFIG.FadeTime
	for player, record in records do
		local newAlpha = if record.target > record.alpha
			then math.min(record.alpha + step, record.target)
			else math.max(record.alpha - step, record.target)

		if newAlpha ~= record.alpha then
			record.alpha = newAlpha
			applyAlpha(record)
		end
		if record.alpha <= 0 and record.target == 0 then
			destroyRecord(player)
		end
	end

	-- После выключения и затухания полностью останавливаем цикл
	if not enabled and next(records) == nil then
		if renderConnection then
			renderConnection:Disconnect()
			renderConnection = nil
		end
		if highlightFolder then
			highlightFolder:Destroy()
			highlightFolder = nil
		end
	end
end

local function setEnabled(value: boolean)
	enabled = value
	if enabled then
		if not renderConnection then
			renderConnection = RunService.RenderStepped:Connect(onRender)
		end
		updateAll()
	else
		for _, record in records do
			record.target = 0
		end
	end
end

---------------------------------------------------------------------------
-- ИГРОКИ
---------------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	if player == localPlayer or playerConnections[player] then
		return
	end
	-- Новый персонаж подхватывается в updatePlayer автоматически
	playerConnections[player] = player.CharacterRemoving:Connect(function()
		destroyRecord(player)
	end)
end

local function onPlayerRemoving(player: Player)
	destroyRecord(player)
	local connection = playerConnections[player]
	if connection then
		connection:Disconnect()
		playerConnections[player] = nil
	end
end

---------------------------------------------------------------------------
-- ИНТЕРФЕЙС
---------------------------------------------------------------------------
local function makeDraggable(handle: GuiObject, window: GuiObject, screenGui: ScreenGui)
	local activeInput: InputObject? = nil
	local startPointer = Vector3.zero
	local startPosition = Vector2.zero

	handle.InputBegan:Connect(function(input)
		if activeInput then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			activeInput = input
			startPointer = input.Position
			startPosition = window.AbsolutePosition - screenGui.AbsolutePosition
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not activeInput then
			return
		end
		local isMouse = activeInput.UserInputType == Enum.UserInputType.MouseButton1
			and input.UserInputType == Enum.UserInputType.MouseMovement
		if isMouse or input == activeInput then
			local delta = input.Position - startPointer
			local limit = screenGui.AbsoluteSize - window.AbsoluteSize
			window.Position = UDim2.fromOffset(
				math.clamp(startPosition.X + delta.X, 0, math.max(limit.X, 0)),
				math.clamp(startPosition.Y + delta.Y, 0, math.max(limit.Y, 0))
			)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if activeInput and (input == activeInput or input.UserInputType == activeInput.UserInputType
			and input.UserInputType == Enum.UserInputType.MouseButton1) then
			activeInput = nil
		end
	end)
end

local function createMenu()
	local screenGui: ScreenGui = create("ScreenGui", {
		Name = "ESPMenu",
		ResetOnSpawn = false,
		DisplayOrder = 10,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	local window: Frame = create("Frame", {
		Position = UDim2.fromOffset(20, 120),
		Size = UDim2.fromOffset(200, 112),
		BackgroundColor3 = BACKGROUND,
		BackgroundTransparency = 0.08,
		Active = true,
	}, screenGui)
	create("UICorner", { CornerRadius = UDim.new(0, 14) }, window)
	local windowStroke: UIStroke = create("UIStroke", { Color = ACCENT_OFF, Thickness = 1.5 }, window)

	local title: TextLabel = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Active = true,
		Font = Enum.Font.GothamBold,
		Text = "≡  PLAYER ESP",
		TextSize = 14,
		TextColor3 = CONFIG.TextColor,
	}, window)

	local button: TextButton = create("TextButton", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 73),
		Size = UDim2.new(1, -24, 0, 50),
		BackgroundColor3 = Color3.fromRGB(34, 35, 50),
		AutoButtonColor = false,
		Font = Enum.Font.GothamBlack,
		Text = "ESP: OFF",
		TextSize = 18,
		TextColor3 = ACCENT_OFF,
	}, window)
	create("UICorner", { CornerRadius = UDim.new(0, 10) }, button)
	local buttonStroke: UIStroke = create("UIStroke", {
		Color = ACCENT_OFF,
		Thickness = 1.5,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, button)
	local scale: UIScale = create("UIScale", {}, button)

	-- Анимация нажатия
	button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			tween(scale, 0.08, { Scale = 0.93 })
		end
	end)
	button.InputEnded:Connect(function()
		tween(scale, 0.15, { Scale = 1 })
	end)

	button.Activated:Connect(function()
		setEnabled(not enabled)
		local accent = if enabled then ACCENT_ON else ACCENT_OFF
		button.Text = if enabled then "ESP: ON" else "ESP: OFF"
		tween(button, 0.25, {
			TextColor3 = accent,
			BackgroundColor3 = if enabled then Color3.fromRGB(14, 52, 46) else Color3.fromRGB(34, 35, 50),
		})
		tween(buttonStroke, 0.25, { Color = accent })
		tween(windowStroke, 0.25, { Color = accent })
	end)

	makeDraggable(title, window, screenGui)
end

---------------------------------------------------------------------------
-- ЗАПУСК
---------------------------------------------------------------------------
createMenu()
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end
