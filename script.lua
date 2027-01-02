-- CheaterPanel: LocalScript для StarterPlayer > StarterPlayerScripts
-- Режим "Админы против читеров". Тестовая версия: без команд, цели - все другие игроки.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")

local player = Players.LocalPlayer
if not player then
	warn("CheaterPanel: нужен LocalScript в StarterPlayerScripts, а не Script")
	return
end
print("CheaterPanel: старт")
local playerGui = player:WaitForChild("PlayerGui")

local CONFIG = {
	MaxDistance = 500,          -- общий радиус для ESP и аимбота
	AimSmooth = 35,             -- чем больше, тем быстрее наводка
	AimPrediction = 0.05,       -- упреждение по движению цели (сек), 0 = выкл
	SwitchMargin = 15,          -- новая цель должна быть ближе на столько studs
	MaxPitchDegrees = 75,       -- ограничение наклона камеры вверх/вниз
	AimDownDegrees = 5,         -- насколько опустить камеру при аиме
	PetalCount = 35,            -- лепестков на экране (если лагает, поставь 20)
	Background = "",            -- "rbxassetid://ID" вашей аниме-картинки
	Accent = Color3.fromRGB(255, 150, 190),
	Enemy = Color3.fromRGB(255, 70, 100),
}

local espOn, aimOn, sakuraOn = false, false, true
local records = {}
local lockedHumanoid = nil
local aimTarget = nil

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

-- Точка прицеливания: корпус
local function getAimPosition(character, root)
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if torso and torso:IsA("BasePart") then
		return torso.Position
	end
	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		local headOffset = head.Position.Y - root.Position.Y
		local safeOffset = math.clamp(headOffset * 0.35, 0.8, 2.2)
		return root.Position + Vector3.new(0, safeOffset, 0)
	end
	return root.Position + Vector3.new(0, 1.2, 0)
end

---------------------------------------------------------------------------
-- САКУРА: лепестки создаются один раз и переиспользуются (без лагов)
---------------------------------------------------------------------------
local sakuraGui = create("ScreenGui", {
	Name = "Sakura", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 1,
}, playerGui)

local tint = create("ColorCorrectionEffect", {
	Name = "SakuraTint", TintColor = Color3.fromRGB(255, 228, 238), Saturation = 0.1,
}, Lighting)

local random = Random.new()
local petals = {}
local colors = {
	Color3.fromRGB(255, 183, 206),
	Color3.fromRGB(255, 208, 222),
	Color3.fromRGB(245, 155, 190),
}

local function resetPetal(petal, startY)
	petal.x = random:NextNumber(-0.1, 1)
	petal.y = startY or random:NextNumber(-0.2, -0.05)
	petal.speed = random:NextNumber(0.06, 0.14)
	petal.wind = random:NextNumber(0.01, 0.05)
	petal.sway = random:NextNumber(0.01, 0.03)
	petal.phase = random:NextNumber(0, math.pi * 2)
	petal.spin = random:NextNumber(-90, 90)
end

for i = 1, CONFIG.PetalCount do
	local size = random:NextInteger(8, 15)
	local frame = create("Frame", {
		Size = UDim2.fromOffset(size, size * 0.65), BorderSizePixel = 0,
		BackgroundColor3 = colors[random:NextInteger(1, #colors)],
		BackgroundTransparency = random:NextNumber(0.1, 0.35),
	}, sakuraGui)
	create("UICorner", { CornerRadius = UDim.new(1, 0) }, frame)
	local petal = { frame = frame }
	resetPetal(petal, random:NextNumber(-0.2, 1))
	petals[i] = petal
end

RunService.RenderStepped:Connect(function(dt)
	if not sakuraOn then
		return
	end
	local now = os.clock()
	for _, petal in ipairs(petals) do
		petal.y += petal.speed * dt
		petal.x += petal.wind * dt
		if petal.y > 1.05 or petal.x > 1.1 then
			resetPetal(petal)
		end
		local swing = math.sin(now * 1.5 + petal.phase)
		petal.frame.Position = UDim2.fromScale(petal.x + swing * petal.sway, petal.y)
		petal.frame.Rotation = (petal.frame.Rotation + petal.spin * dt) % 360
	end
end)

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

local openButton = styledButton({ Size = UDim2.fromScale(1, 1), Text = "🌸", TextSize = 25 }, holder, UDim.new(1, 0))

local menu = create("ImageLabel", {
	Size = UDim2.fromOffset(210, 214), Visible = false, Active = true,
	BackgroundColor3 = Color3.new(1, 1, 1), Image = CONFIG.Background,
	ScaleType = Enum.ScaleType.Crop,
}, holder)
create("UICorner", { CornerRadius = UDim.new(0, 14) }, menu)
create("UIStroke", { Color = CONFIG.Accent, Thickness = 2 }, menu)
create("UIGradient", {
	Color = ColorSequence.new(Color3.fromRGB(190, 90, 140), Color3.fromRGB(45, 22, 50)),
	Rotation = 60,
}, menu)
local menuScale = create("UIScale", { Scale = 0.8 }, menu)

create("TextLabel", {
	Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Text = "✿ SAKURA MENU ✿",
	Font = Enum.Font.GothamBlack, TextSize = 15, TextColor3 = Color3.new(1, 1, 1),
	TextStrokeTransparency = 0.3,
}, menu)

local function toggle(y)
	return styledButton({
		Position = UDim2.fromOffset(15, y), Size = UDim2.fromOffset(180, 44),
		BackgroundTransparency = 0.15,
	}, menu, UDim.new(0, 10))
end
local espButton, aimButton, sakuraButton = toggle(48), toggle(102), toggle(156)

local function refresh()
	local function paint(button, text, on)
		button.Text = text .. (on and ": ON" or ": OFF")
		button.TextColor3 = on and CONFIG.Accent or Color3.new(1, 1, 1)
	end
	paint(espButton, "ESP", espOn)
	paint(aimButton, "AIM BOT", aimOn)
	paint(sakuraButton, "SAKURA", sakuraOn)
	sakuraGui.Enabled = sakuraOn
	tint.Enabled = sakuraOn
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
sakuraButton.Activated:Connect(function()
	sakuraOn = not sakuraOn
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
	aimTarget = nil
	if lockedHumanoid then
		lockedHumanoid.AutoRotate = true
		lockedHumanoid = nil
	end
end

RunService:BindToRenderStep("CheaterPanel", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local _, myRoot, myHumanoid = parts(player)
	local nearest, best = nil, CONFIG.MaxDistance
	local currentDistance = nil

	for _, target in ipairs(Players:GetPlayers()) do
		local character, root, humanoid = parts(target)
		local distance = root and myRoot and (root.Position - myRoot.Position).Magnitude
		local valid = target ~= player
			and distance and distance <= CONFIG.MaxDistance

		if valid then
			if distance <= best then
				nearest, best = target, distance
			end
			if target == aimTarget then
				currentDistance = distance
			end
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

	if not aimOn or not nearest or not myRoot then
		releaseAim()
		return
	end

	-- Держим цель, чтобы прицел не дёргался между игроками
	if not currentDistance or best < currentDistance - CONFIG.SwitchMargin then
		aimTarget = nearest
	end
	local character, root = parts(aimTarget)
	local camera = Workspace.CurrentCamera
	if not character or not camera then
		releaseAim()
		return
	end

	local aimPos = getAimPosition(character, root)
	local velocity = root.AssemblyLinearVelocity
	aimPos += Vector3.new(velocity.X, 0, velocity.Z) * CONFIG.AimPrediction

	local camPos = camera.CFrame.Position
	local dir = aimPos - camPos
	if dir.Magnitude < 0.05 then
		return
	end

	local flatDir = Vector3.new(dir.X, 0, dir.Z)
	local yaw = math.atan2(-dir.X, -dir.Z)
	local pitch = 0
	if flatDir.Magnitude > 0.01 then
		pitch = math.atan2(dir.Y, flatDir.Magnitude)
	end
	local maxPitch = math.rad(CONFIG.MaxPitchDegrees)
	pitch = math.clamp(pitch, -maxPitch, maxPitch)
	pitch -= math.rad(CONFIG.AimDownDegrees)

	local targetCameraCF = CFrame.new(camPos)
		* CFrame.Angles(0, yaw, 0)
		* CFrame.Angles(pitch, 0, 0)

	local alpha = 1 - math.exp(-CONFIG.AimSmooth * dt)
	camera.CFrame = camera.CFrame:Lerp(targetCameraCF, alpha)

	-- Поворот персонажа только по Y
	if not myHumanoid.Sit then
		local look = Vector3.new(aimPos.X - myRoot.Position.X, 0, aimPos.Z - myRoot.Position.Z)
		if look.Magnitude > 0.5 then
			lockedHumanoid = myHumanoid
			myHumanoid.AutoRotate = false
			local bodyYaw = math.atan2(-look.X, -look.Z)
			local targetRootCF = CFrame.new(myRoot.Position) * CFrame.Angles(0, bodyYaw, 0)
			myRoot.CFrame = myRoot.CFrame:Lerp(targetRootCF, alpha)
		end
	end
end)

Players.PlayerRemoving:Connect(removeEsp)
print("CheaterPanel: кнопка 🌸 создана")

do -- SakuraFX: небо, розовый экран, сердце
local Debris = game:GetService("Debris")
local terrain = Workspace:WaitForChild("Terrain")

---------------------------------------------------------------------------
-- НЕБО И РОЗОВЫЙ ЭКРАН
---------------------------------------------------------------------------
local saved, added = {}, {}
local oldClock
local active = false

local function skyOn()
	-- прячем старые небо, атмосферу и облака (вернём при выключении)
	for _, container in ipairs({ Lighting, terrain }) do
		for _, object in ipairs(container:GetChildren()) do
			if object:IsA("Sky") or object:IsA("Atmosphere") or object:IsA("Clouds") then
				table.insert(saved, { object, container })
				object.Parent = nil
			end
		end
	end
	oldClock = Lighting.ClockTime
	Lighting.ClockTime = 17.6 -- закат

	table.insert(added, create("Atmosphere", {
		Density = 0.28, Offset = 0.25, Haze = 1, Glare = 0.4,
		Color = Color3.fromRGB(255, 185, 210),
		Decay = Color3.fromRGB(170, 110, 180),
	}, Lighting))
	table.insert(added, create("Clouds", {
		Cover = 0.6, Density = 0.45, Color = Color3.fromRGB(255, 195, 220),
	}, terrain))
	table.insert(added, create("BloomEffect", {
		Intensity = 0.4, Size = 24, Threshold = 1.5,
	}, Lighting))
	table.insert(added, create("SunRaysEffect", { Intensity = 0.08, Spread = 0.8 }, Lighting))

	-- мягкая розовая дымка сверху и снизу экрана
	local overlay = create("ScreenGui", {
		Name = "SakuraOverlay", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 0,
	}, playerGui)
	for _, side in ipairs({ 0, 1 }) do
		local frame = create("Frame", {
			AnchorPoint = Vector2.new(0, side), Position = UDim2.fromScale(0, side),
			Size = UDim2.fromScale(1, 0.3), BorderSizePixel = 0,
			BackgroundColor3 = Color3.fromRGB(255, 140, 190),
		}, overlay)
		create("UIGradient", {
			Rotation = side == 0 and 90 or -90,
			Transparency = NumberSequence.new(0.65, 1),
		}, frame)
	end
	table.insert(added, overlay)
end

local function skyOff()
	for _, object in ipairs(added) do
		object:Destroy()
	end
	for _, entry in ipairs(saved) do
		entry[1].Parent = entry[2]
	end
	saved, added = {}, {}
	Lighting.ClockTime = oldClock
end

local function sync()
	if sakuraGui.Enabled == active then
		return
	end
	active = sakuraGui.Enabled
	if active then
		skyOn()
	else
		skyOff()
	end
end
sakuraGui:GetPropertyChangedSignal("Enabled"):Connect(sync)
sync()

---------------------------------------------------------------------------
-- СЕРДЦЕ НА МЕСТЕ СМЕРТИ
---------------------------------------------------------------------------
local function heartText(parent, size, color)
	return create("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(size, size), BackgroundTransparency = 1,
		Text = "♥", TextScaled = true, Font = Enum.Font.GothamBlack,
		TextColor3 = color, TextStrokeColor3 = Color3.new(1, 1, 1), TextStrokeTransparency = 0.4,
	}, parent)
end

local function explodeHeart(position)
	local anchor = create("Part", {
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
		Transparency = 1, Size = Vector3.new(1, 1, 1), Position = position + Vector3.new(0, 2, 0),
	}, Workspace)
	local board = create("BillboardGui", {
		Size = UDim2.fromScale(24, 24), AlwaysOnTop = true, LightInfluence = 0,
	}, anchor)
	Debris:AddItem(anchor, 3)

	-- большое сердце появляется и растёт
	local heart = heartText(board, 0, Color3.fromRGB(255, 60, 130))
	TweenService:Create(heart, TweenInfo.new(0.5, Enum.EasingStyle.Back), {
		Size = UDim2.fromScale(0.5, 0.5),
	}):Play()

	task.delay(0.9, function()
		if not board.Parent then
			return
		end
		heart:Destroy()
		-- взрыв на маленькие сердечки
		for i = 1, 24 do
			local angle = i / 24 * math.pi * 2
			local radius = i % 2 == 0 and 0.45 or 0.28
			local small = heartText(board, 0.16, Color3.fromRGB(255, math.random(80, 180), 190))
			TweenService:Create(small, TweenInfo.new(1.1, Enum.EasingStyle.Quart), {
				Position = UDim2.fromScale(0.5 + math.cos(angle) * radius, 0.5 + math.sin(angle) * radius),
				Size = UDim2.fromScale(0.06, 0.06),
				Rotation = math.random(-90, 90),
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			}):Play()
		end
	end)
end

local function watchCharacter(character)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid then
		return
	end
	local done = false
	local function onDeath()
		if done then
			return
		end
		done = true
		explodeHeart(character:GetPivot().Position)
	end
	humanoid.Died:Connect(onDeath)
	humanoid.HealthChanged:Connect(function(health)
		if health <= 0 then
			onDeath()
		end
	end)
end

local function watchPlayer(target)
	target.CharacterAdded:Connect(watchCharacter)
	if target.Character then
		task.spawn(watchCharacter, target.Character)
	end
end

Players.PlayerAdded:Connect(watchPlayer)
for _, target in ipairs(Players:GetPlayers()) do
	watchPlayer(target)
end
end
