-- CheaterPanel: LocalScript для StarterPlayer > StarterPlayerScripts
-- Режим "Админы против читеров". Тестовая версия: без команд, цели - все другие игроки.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
if not player then
	warn("CheaterPanel: нужен LocalScript в StarterPlayerScripts, а не Script")
	return
end
print("CheaterPanel: старт")
local playerGui = player:WaitForChild("PlayerGui")

local CONFIG = {
	MaxDistance = 500,          -- общий радиус для ESP и аимбота
	AimSmooth = 18,             -- чем больше, тем резче наводка
	MaxPitchDegrees = 30,       -- ограничение наклона камеры вверх/вниз (фикс задирания)
	Background = "",            -- "rbxassetid://ID" вашей аниме-картинки
	Accent = Color3.fromRGB(255, 150, 190),
	Enemy = Color3.fromRGB(255, 70, 100),
}

local espOn, aimOn = false, false
local records = {}
local lockedHumanoid = nil

local function create(className, props, parent)
	local object = Instance.new(className)
	for key, value in pairs(props) do
		object[key] = value
	end
	object.Parent = parent
	return object
end

local function parts(target)
	local character = target.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and humanoid and humanoid.Health > 0 then
		return character, root, humanoid
	end
	return nil
end

-- ФИКС: точка прицеливания — корпус, а не огромная голова/глаз конуса
local function getAimPosition(character, root)
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if torso and torso:IsA("BasePart") then
		return torso.Position
	end
	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		-- Для кастомных моделей (конус с глазом) берём только часть высоты головы
		local headOffset = head.Position.Y - root.Position.Y
		local safeOffset = math.clamp(headOffset * 0.35, 0.8, 2.2)
		return root.Position + Vector3.new(0, safeOffset, 0)
	end
	return root.Position + Vector3.new(0, 1.2, 0)
end

---------------------------------------------------------------------------
-- ESP (по всем другим игрокам)
---------------------------------------------------------------------------
local function removeEsp(target)
	local record = records[target]
	if record then
		record.board:Destroy()
		record.highlight:Destroy()
		records[target] = nil
	end
end

local function addEsp(target, character, root)
	local board = create("BillboardGui", {
		Adornee = root, AlwaysOnTop = true, ResetOnSpawn = false, LightInfluence = 0,
		Size = UDim2.new(4, 120, 5.4, 48),
	}, playerGui)
	local box = create("Frame", {
		Position = UDim2.fromOffset(60, 24), Size = UDim2.new(1, -120, 1, -48),
		BackgroundTransparency = 1,
	}, board)
	create("UIStroke", { Color = CONFIG.Enemy, Thickness = 1.5 }, box)
	local back = create("Frame", {
		Position = UDim2.fromOffset(51, 24), Size = UDim2.new(0, 5, 1, -48),
		BackgroundColor3 = Color3.fromRGB(40, 20, 30), BorderSizePixel = 0,
	}, board)
	local fill = create("Frame", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = CONFIG.Accent, BorderSizePixel = 0,
	}, back)
	local function label(position)
		return create("TextLabel", {
			BackgroundTransparency = 1, Position = position, Size = UDim2.new(1, 0, 0, 20),
			Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.new(1, 1, 1),
			TextStrokeTransparency = 0,
		}, board)
	end
	local name = label(UDim2.new())
	name.Text = target.DisplayName
	local highlight = create("Highlight", {
		Adornee = character, FillColor = CONFIG.Enemy, FillTransparency = 0.75,
		OutlineColor = CONFIG.Accent,
	}, character)
	records[target] = {
		root = root, board = board, highlight = highlight, fill = fill,
		distance = label(UDim2.new(0, 0, 1, -20)),
	}
end

---------------------------------------------------------------------------
-- МЕНЮ
---------------------------------------------------------------------------
local gui = create("ScreenGui", { Name = "CheaterPanel", ResetOnSpawn = false, DisplayOrder = 100 }, playerGui)
local holder = create("Frame", {
	Position = UDim2.fromOffset(20, 150), Size = UDim2.fromOffset(48, 48), BackgroundTransparency = 1,
}, gui)

local function styledButton(props, parent, radius)
	local base = {
		BackgroundColor3 = Color3.fromRGB(28, 18, 34), AutoButtonColor = false,
		Font = Enum.Font.GothamBlack, TextColor3 = Color3.new(1, 1, 1), TextSize = 16,
	}
	for key, value in pairs(props) do
		base[key] = value
	end
	local button = create("TextButton", base, parent)
	create("UICorner", { CornerRadius = radius }, button)
	create("UIStroke", {
		Color = CONFIG.Accent, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, button)
	return button
end

local openButton = styledButton({ Size = UDim2.fromScale(1, 1), Text = "K", TextSize = 25 }, holder, UDim.new(1, 0))

local menu = create("ImageLabel", {
	Size = UDim2.fromOffset(210, 160), Visible = false, Active = true,
	BackgroundColor3 = Color3.new(1, 1, 1), Image = CONFIG.Background,
	ScaleType = Enum.ScaleType.Crop,
}, holder)
create("UICorner", { CornerRadius = UDim.new(0, 14) }, menu)
create("UIStroke", { Color = CONFIG.Accent, Thickness = 2 }, menu)
-- Фон, если картинка не задана
create("UIGradient", {
	Color = ColorSequence.new(Color3.fromRGB(110, 50, 110), Color3.fromRGB(25, 18, 45)),
	Rotation = 60,
}, menu)
local menuScale = create("UIScale", { Scale = 0.8 }, menu)

create("TextLabel", {
	Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Text = "✿ CHEATER MENU ✿",
	Font = Enum.Font.GothamBlack, TextSize = 15, TextColor3 = Color3.new(1, 1, 1),
	TextStrokeTransparency = 0.3,
}, menu)

local function toggle(y)
	return styledButton({
		Position = UDim2.fromOffset(15, y), Size = UDim2.fromOffset(180, 44),
		BackgroundTransparency = 0.15,
	}, menu, UDim.new(0, 10))
end
local espButton, aimButton = toggle(48), toggle(102)

local function refresh()
	espButton.Text = "ESP: " .. (espOn and "ON" or "OFF")
	aimButton.Text = "AIM BOT: " .. (aimOn and "ON" or "OFF")
	espButton.TextColor3 = espOn and CONFIG.Accent or Color3.new(1, 1, 1)
	aimButton.TextColor3 = aimOn and CONFIG.Accent or Color3.new(1, 1, 1)
end
refresh()

espButton.Activated:Connect(function()
	espOn = not espOn
	refresh()
end)
aimButton.Activated:Connect(function()
	aimOn = not aimOn
	refresh()
end)

-- Перетаскивание кнопки и открытие меню
local dragInput, startPointer, startPosition
local moved = false

openButton.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragInput, startPointer, moved = input, input.Position, false
		startPosition = holder.Position
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if not dragInput then
		return
	end
	if input == dragInput or (dragInput.UserInputType == Enum.UserInputType.MouseButton1
		and input.UserInputType == Enum.UserInputType.MouseMovement) then
		local delta = input.Position - startPointer
		if moved or delta.Magnitude >= 8 then
			moved = true
			menu.Visible = false
			holder.Position = UDim2.fromOffset(
				math.clamp(startPosition.X.Offset + delta.X, 0, math.max(gui.AbsoluteSize.X - 48, 0)),
				math.clamp(startPosition.Y.Offset + delta.Y, 0, math.max(gui.AbsoluteSize.Y - 48, 0))
			)
		end
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if dragInput and input.UserInputType == dragInput.UserInputType then
		dragInput = nil
	end
end)
openButton.Activated:Connect(function()
	if moved then
		return
	end
	menu.Visible = not menu.Visible
	if menu.Visible then
		-- Меню открывается в сторону, где есть место
		local right = holder.Position.X.Offset > gui.AbsoluteSize.X / 2
		menu.Position = UDim2.fromOffset(right and -220 or 58, 0)
		menuScale.Scale = 0.8
		TweenService:Create(menuScale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
end)

---------------------------------------------------------------------------
-- ОБНОВЛЕНИЕ: ESP + AIM
---------------------------------------------------------------------------
local function releaseAim()
	if lockedHumanoid then
		lockedHumanoid.AutoRotate = true
		lockedHumanoid = nil
	end
end

RunService:BindToRenderStep("CheaterPanel", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local _, myRoot, myHumanoid = parts(player)
	local nearest, nearestRoot, best = nil, nil, CONFIG.MaxDistance

	for _, target in ipairs(Players:GetPlayers()) do
		local character, root, humanoid = parts(target)
		local distance = root and myRoot and (root.Position - myRoot.Position).Magnitude
		local valid = target ~= player
			and distance and distance <= CONFIG.MaxDistance

		if valid and distance <= best then
			nearest, nearestRoot, best = character, root, distance
		end

		local record = records[target]
		if record and (not espOn or not valid or record.root ~= root) then
			removeEsp(target)
			record = nil
		end
		if espOn and valid then
			if not record then
				addEsp(target, character, root)
				record = records[target]
			end
			record.fill.Size = UDim2.fromScale(1, math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1))
			record.distance.Text = string.format("%.1f studs", distance)
		end
	end

	-- Аимбот: цель в корпус (фикс задирания камеры вверх)
	if not aimOn or not nearest or not myRoot then
		releaseAim()
		return
	end

	local aimPos = getAimPosition(nearest, nearestRoot)

	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	local camPos = camera.CFrame.Position
	local dir = aimPos - camPos
	if dir.Magnitude < 0.05 then
		return
	end

	-- Считаем yaw/pitch и ограничиваем вертикальный угол
	local flatDir = Vector3.new(dir.X, 0, dir.Z)
	local yaw = math.atan2(-dir.X, -dir.Z)
	local pitch = 0
	if flatDir.Magnitude > 0.01 then
		pitch = math.atan2(dir.Y, flatDir.Magnitude)
	end
	local maxPitch = math.rad(CONFIG.MaxPitchDegrees)
	pitch = math.clamp(pitch, -maxPitch, maxPitch)

	local targetCameraCF = CFrame.new(camPos)
		* CFrame.Angles(0, yaw, 0)
		* CFrame.Angles(pitch, 0, 0)

	local alpha = 1 - math.exp(-CONFIG.AimSmooth * dt)
	camera.CFrame = camera.CFrame:Lerp(targetCameraCF, alpha)

	-- Поворот персонажа ТОЛЬКО по Y и плавно, чтобы модель не перекашивало
	if myRoot and not myHumanoid.Sit then
		local flat = Vector3.new(aimPos.X, myRoot.Position.Y, aimPos.Z)
		local look = flat - myRoot.Position
		if look.Magnitude > 0.5 then
			lockedHumanoid = myHumanoid
			myHumanoid.AutoRotate = false
			local bodyYaw = math.atan2(-look.X, -look.Z)
			local targetRootCF = CFrame.new(myRoot.Position) * CFrame.Angles(0, bodyYaw, 0)
			myRoot.CFrame = myRoot.CFrame:Lerp(targetRootCF, math.clamp(alpha * 1.5, 0, 1))
		end
	end
end)

Players.PlayerRemoving:Connect(removeEsp)
print("CheaterPanel: кнопка K создана")
