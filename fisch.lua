--!nolint BuiltinGlobalWrite
--!optimize 2
--!native

local PreloadConstants = {
	PlaceVersionSupport = 4000,
	BypassVersion = "V3",
}

local Success, Error = pcall(function()
	Start = os.clock()
	local NO_HOOKING = false

	local Version = 1.3
	local SubVersion = "beta"
	local Debugging = true
	local Title = "Sasware"

	local HttpService = game:GetService("HttpService")
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local TweenService = game:GetService("TweenService")
	local VirtualInputManager = Instance.new("VirtualInputManager")
	local VirtualUser = game:GetService("VirtualUser")
	local StarterGui = game:GetService("StarterGui")
	local CoreGui = game:GetService("CoreGui")
	local GuiService = game:GetService("GuiService")
	local CollectionService = game:GetService("CollectionService")
	local UserInputService = game:GetService("UserInputService")
	local Lighting = game:GetService("Lighting")
	local CorePackages = game:GetService("CorePackages")
	local VeryImportantPart = Instance.new("Part") -- fake zone for tricking temperature/oxygen scripts

	local function InteractiveToast() 
		local Done = false
		local Choice = nil
		Rayfield:Notify({
			Title = "Warning",
			Content = "SasGuard is unable to load due to the current PlaceVersion being higher than the supported version. This means the anti-cheat will be running. Do you want to continue?",
			Duration = 0,
			Image = nil,
			Actions = {
				Exit = {
					Name = "Exit",
					Callback = function() 
						Choice = "Exit"
						Done = true 
					end
				},
				Continue = {
					Name = "Continue",
					Callback = function() 
						Choice = "Continue"
						Done = true 
					end
				}
			},
		})
		repeat RunService.Heartbeat:Wait() until Done
		if Choice == "Exit" then
			LocalPlayer:Kick("Aborted due to PlaceVersion being higher than supported version.")
			game:GetService("TeleportService"):TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
		end
	end

	do
		VeryImportantPart.Name = "SpawnBox"
		local prio = Instance.new("IntValue", VeryImportantPart)
		prio.Name = "priority"
		prio.Value = 10
		local name = Instance.new("StringValue", VeryImportantPart)
		name.Name = "zonename"
		name.Value = "???"
	end

	local Camera = workspace.CurrentCamera

	local ZoneFishOrigin = nil

	local PreAutoloadConfig = true

	local State = {
		GettingMeteor = false,
		OwnedBoats = {},
		LastToolReset = os.clock(),
		ToolResetCooldown = 5,
	}

	local GlobalStorage = {
		PeakZones = {
			["Overgrowth Caves"] = true,
			["Frigid Cavern"] = true,
			["Cryogenic Canal"] = true,
			["Glacial Grotto"] = true,
		},
	}

	-- Game instance paths
	local LocalPlayer = Players.LocalPlayer
	local Unloaded = false
	local CurrentTool: Tool?

	-- Test if hooking is enabled
	if not (hookfunction and hookmetamethod) then
		hookfunction = function(...) end
		hookmetamethod = function(...) end
		NO_HOOKING = true
	end

	if not getconnections then
		getconnections = function(...) end
	end

	if not setthreadidentity then
		setthreadidentity = function(...) end
	end

	if getgenv().sasware_fisch_unload then
		pcall(getgenv().sasware_fisch_unload)
	end

	local function Unimplemented()
		return warn("This feature is not implemented yet")
	end

	local function dbgprint(...)
		if Debugging then
			print("[Debugging]", ...)
		end
	end

	local function dbgwarn(...)
		if Debugging then
			warn("[Debugging]", ...)
		end
	end

	local function WaitForTable(Root: Instance, InstancePath: { string }, Timeout: number?)
		local Instance = Root
		for i, v in pairs(InstancePath) do
			Instance = Instance:WaitForChild(v, Timeout)
		end
		return Instance
	end

	local function GetFirstAncestorOfClass(Object: Instance, Class: string)
		local Ancestor = Object.Parent
		local Depth = 0
		while Ancestor do
			Depth += 1
			if Depth > 255 then
				warn("Aborted GetFirstAncestorOfClass: Too deep")
				return nil
			end
			if Ancestor:IsA(Class) then
				return Ancestor
			end
			Ancestor = Ancestor.Parent
		end
		return nil
	end

	local function LockPersistent(Object: Model)
		assert(Object:IsA("Model"), "Object must be a model")
		if Object.ModelStreamingMode ~= Enum.ModelStreamingMode.Persistent then
			CollectionService:AddTag(Object, "ForcePersistent")
			Object:SetAttribute("OldStreamingMode", Object.ModelStreamingMode.Name)
			Object.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
		end
	end

	local function EnsureStream(Root, InstancePath, Position, Timeout)
		LocalPlayer:RequestStreamAroundAsync(Position, Timeout)
		local Target = WaitForTable(Root, InstancePath, Timeout)
		local Model = GetFirstAncestorOfClass(Target, "Model")
		if Model then
			LockPersistent(Model)
		end
		return Target
	end

	local function EnsureInstance(Instance: Instance?): boolean
		return (Instance and Instance:IsDescendantOf(game))
	end

	local function _round(num, numDecimalPlaces): number
		local mult = 10 ^ (numDecimalPlaces or 0)
		return math.floor(num * mult + 0.5) / mult
	end

	local Configuration = {
		CheckSafeRange = 50,
	}

	local Remotes = {
		ReelFinished = ReplicatedStorage.events:WaitForChild("reelfinished "),
		SellAll = ReplicatedStorage.events:WaitForChild("SellAll"),
		Power = EnsureStream(
			workspace,
			{ "world", "npcs", "Merlin", "Merlin", "power" },
			Vector3.new(-930, 226, -993),
			5
		),
		Luck = EnsureStream(
			workspace,
			{ "world", "npcs", "Merlin", "Merlin", "luck" },
			Vector3.new(-930, 226, -993),
			5
		),
	}

	-- Check PlaceVersion
	if game.PlaceVersion > PreloadConstants.PlaceVersionSupport then
		InteractiveToast()
	end

	local Interface = {
		FishRadar = ReplicatedStorage.resources.items.items["Fish Radar"]["Fish Radar"],
		TeleportSpots = WaitForTable(workspace, { "world", "spawns", "TpSpots" }),
		Inventory = WaitForTable(LocalPlayer.PlayerGui, { "hud", "safezone", "backpack" }),
		MeteorItems = workspace:WaitForChild("active"):WaitForChild("meteorItems"),
		PlayerData = workspace:WaitForChild("PlayerStats"):WaitForChild(LocalPlayer.Name):WaitForChild("T"):GetChildren()[1],
		NPCs = workspace:WaitForChild("world"):WaitForChild("npcs"),
		BoatModels = WaitForTable(ReplicatedStorage, { "resources", "replicated", "instances", "vessels" }),
		Active = workspace:WaitForChild("active"),
		ActiveBoats = workspace:WaitForChild("active"):WaitForChild("boats"),
	}

	local Collection = {}
	local OnUnload = Instance.new("BindableEvent")
	local function Collect(Item: RBXScriptConnection | thread)
		table.insert(Collection, Item)
	end

	local Rayfield = loadstring(game:HttpGet('https://sirius.menu/rayfield'))()
	local VelocityFly = loadstring(game:HttpGet("https://raw.githubusercontent.com/centerepic/VelocityFly/main/VelocityFly.lua"))()
	local Window = Rayfield:CreateWindow({
		Name = Title .. " | Fisch | " .. tostring(Version) .. SubVersion,
		LoadingTitle = "Sasware",
		LoadingSubtitle = "Fisch Edition",
		ConfigurationSaving = {
			Enabled = true,
			FolderName = "sasware_fisch",
			FileName = "main"
		},
		KeySystem = false,
	})

	local Elements = {}
	local Toggles = {}
	local Options = {}

	local Tabs = {
		Main = Window:CreateTab("Main"),
		Automation = Window:CreateTab("Automation"),
		Visuals = Window:CreateTab("Visuals"),
		Vulnerabilities = Window:CreateTab("Vulnerabilities"),
		Settings = Window:CreateTab("Settings"),
	}

	-- Main Tab Sections
	local CastingSection = Tabs.Main:CreateSection("Fishing - Casting")

	Toggles.AutoCast = CastingSection:CreateToggle({
		Name = "Auto-cast",
		CurrentValue = false,
		Flag = "AutoCast",
		Callback = function(Value) end,
	})

	if not NO_HOOKING then
		Toggles.PerfectCast = CastingSection:CreateToggle({
			Name = "Always perfect [Server]",
			CurrentValue = false,
			Flag = "PerfectCast",
			Callback = function(Value) end,
		})
	end

	Toggles.InstantBob = CastingSection:CreateToggle({
		Name = "Instant bob [Blatant]",
		CurrentValue = false,
		Flag = "InstantBob",
		Callback = function(Value) end,
	})

	local ReelingSection = Tabs.Main:CreateSection("Fishing - Reeling")

	Toggles.AutoReel = ReelingSection:CreateToggle({
		Name = "Auto-reel [Legit]",
		CurrentValue = false,
		Flag = "AutoReel",
		Callback = function(Value)
			if Value then
				Toggles.InstantReel:Set(false)
			end
		end,
	})

	Toggles.InstantReel = ReelingSection:CreateToggle({
		Name = "Insta-reel [Blatant]",
		CurrentValue = false,
		Flag = "InstantReel",
		Callback = function(Value)
			if Value then
				Toggles.AutoReel:Set(false)
			end
		end,
	})

	Toggles.PerfectReel = ReelingSection:CreateToggle({
		Name = "Always perfect",
		CurrentValue = false,
		Flag = "PerfectReel",
		Callback = function(Value) end,
	})

	local OtherSection = Tabs.Main:CreateSection("Fishing - Other")

	Toggles.AutoShake = OtherSection:CreateToggle({
		Name = "Auto shake",
		CurrentValue = false,
		Flag = "AutoShake",
		Callback = function(Value) end,
	})

	Toggles.CenterShake = OtherSection:CreateToggle({
		Name = "Center-shake [Improves AutoShake]",
		CurrentValue = false,
		Flag = "CenterShake",
		Callback = function(Value) end,
	})

	local TeleportsSection = Tabs.Main:CreateSection("Teleports")

	Elements.TeleportsDropdown = TeleportsSection:CreateDropdown({
		Name = "Select location",
		Options = {},
		CurrentOption = "",
		MultipleOptions = false,
		Flag = "TeleportsDropdown",
		Callback = function(Option) end
	})

	TeleportsSection:CreateButton({
		Name = "Teleport",
		Callback = function()
			local Selected = Rayfield.Flags.TeleportsDropdown
			local Position = TeleportLocations[Selected]
			if Position then
				Utils.TP(Position)
			end
		end
	})

	local UtilitiesSection = Tabs.Main:CreateSection("Utilities")

	if not NO_HOOKING then
		Toggles.FakeFishRadar = UtilitiesSection:CreateToggle({
			Name = "Fish radar",
			CurrentValue = false,
			Flag = "FakeFishRadar",
			Callback = function(Value) end,
		})

		UtilitiesSection:CreateKeybind({
			Name = "Fish radar Keybind",
			CurrentKeybind = "Insert",
			HoldToInteract = false,
			Flag = "FakeFishRadarKeybind",
			Callback = function(Keybind)
				local val = not Rayfield.Flags.FakeFishRadar
				Toggles.FakeFishRadar:Set(val)
			end
		})
	end

	Toggles.DisablePeakEffects = UtilitiesSection:CreateToggle({
		Name = "Disable oxygen/temperature",
		CurrentValue = false,
		Flag = "DisablePeakEffects",
		Callback = function(Value) end,
	})

	Toggles.InfiniteOxygen = UtilitiesSection:CreateToggle({
		Name = "Infinite oxygen [Water]",
		CurrentValue = false,
		Flag = "InfiniteOxygen",
		Callback = function(Value) end,
	})

	Toggles.AntiAFK = UtilitiesSection:CreateToggle({
		Name = "Anti-AFK",
		CurrentValue = false,
		Flag = "AntiAFK",
		Callback = function(Value) end,
	})

	UtilitiesSection:CreateLabel("Performance")

	Toggles.DestroyFish = UtilitiesSection:CreateToggle({
		Name = "No fish models",
		CurrentValue = false,
		Flag = "DestroyFish",
		Callback = function(Value) end,
	})

	Toggles.DisableRendering = UtilitiesSection:CreateToggle({
		Name = "Disable rendering [+FPS]",
		CurrentValue = false,
		Flag = "DisableRendering",
		Callback = function(Value)
			RunService:Set3dRenderingEnabled(not Value)
		end,
	})

	Toggles.DisableInventory = UtilitiesSection:CreateToggle({
		Name = "Disable custom inventory [+FPS]",
		CurrentValue = false,
		Flag = "DisableInventory",
		Callback = function(Value)
			local Inventory = WaitForTable(LocalPlayer.PlayerGui, { "hud", "safezone", "backpack" })
			if Inventory then
				Inventory.Visible = not Value
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, Value)
			end
		end,
	})

	UtilitiesSection:CreateLabel("Tools")

	Toggles.SpamTool = UtilitiesSection:CreateToggle({
		Name = "Spam equipped tool",
		CurrentValue = false,
		Flag = "SpamTool",
		Callback = function(Value) end,
	})

	local ShopSection = Tabs.Main:CreateSection("Remote Shop")

	Elements.RemoteShopDropdown = ShopSection:CreateDropdown({
		Name = "Target item",
		Options = {},
		CurrentOption = "",
		MultipleOptions = false,
		Flag = "RemoteShopDropdown",
		Callback = function(Option) end
	})

	ShopSection:CreateButton({
		Name = "Buy Item",
		Callback = function()
			local Selected = Rayfield.Flags.RemoteShopDropdown
			local Item = workspace:WaitForChild("world"):WaitForChild("interactables"):FindFirstChild(Selected) :: Model?
			if Item then
				local Origin = LocalPlayer.Character:GetPivot()
				local LockPositionConnection = RunService.Heartbeat:Connect(function()
					Utils.TP(Item:GetPivot())
				end)
				task.wait(0.3)
				for _, Descendant in next, Item:GetDescendants() do
					if Descendant:IsA("ProximityPrompt") then
						fireproximityprompt(Descendant)
						break
					end
				end
				task.wait(0.3)
				LockPositionConnection:Disconnect()
				Utils.TP(Origin.Position)
				Utils:BreakVelocity()
			end
		end
	})

	ShopSection:CreateLabel("Merlin")

	Elements.MerlinAmount = ShopSection:CreateSlider({
		Name = "Item amount",
		Range = {1, 1000},
		Increment = 1,
		CurrentValue = 1,
		Flag = "MerlinAmount",
		Callback = function(Value) end
	})

	ShopSection:CreateButton({
		Name = "Buy Power",
		Callback = function()
			local Amount = Rayfield.Flags.MerlinAmount
			for i = 1, Amount do
				task.spawn(function()
					Remotes.Power:InvokeServer()
				end)
			end
		end
	})

	ShopSection:CreateButton({
		Name = "Buy Luck",
		Callback = function()
			local Amount = Rayfield.Flags.MerlinAmount
			for i = 1, Amount do
				task.spawn(function()
					Remotes.Luck:InvokeServer()
				end)
			end
		end
	})

	local BoatSection = Tabs.Main:CreateSection("Boat")

	Elements.BoatSpawnDropdown = BoatSection:CreateDropdown({
		Name = "Select boat",
		Options = State.OwnedBoats,
		CurrentOption = State.OwnedBoats[1] or "",
		MultipleOptions = false,
		Flag = "BoatSpawnDropdown",
		Callback = function(Option) end
	})

	BoatSection:CreateButton({
		Name = "Remote-Spawn Boat",
		Callback = function()
			local BoatSpawnLocation = LocalPlayer.Character:GetPivot().Position
			local BoatPreview = nil
			local BoatName = Rayfield.Flags.BoatSpawnDropdown
			local ShipwrightNPC = Utils.GetNPC("Shipwright", true)
			if not ShipwrightNPC then
				Utils.GenericToast(3, "Shipwright not found.")
				return
			end
			if not BoatName then
				Utils.GenericToast(3, "Please select a boat.")
				return
			end
			if Interface.BoatModels:FindFirstChild(BoatName) then
				BoatPreview = Interface.BoatModels:FindFirstChild(BoatName):Clone()
				BoatPreview.Parent = Camera
			else
				BoatPreview = Instance.new("Model")
			end
			for _, Part in next, BoatPreview:GetDescendants() do
				if Part:IsA("BasePart") then
					Part.Anchored = true
					Part.CanCollide = false
					Part.CanTouch = false
				end
			end
			local Origin: CFrame = LocalPlayer.Character:GetPivot()
			Camera.CameraType = Enum.CameraType.Scriptable
			TweenService:Create(Camera, TweenInfo.new(0.5), {
				CFrame = CFrame.new(Origin.Position + Vector3.new(0, 80, 0), Origin.Position),
			}):Play()
			task.wait(0.5)
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
			local CameraMotionConnection
			CameraMotionConnection = RunService.RenderStepped:Connect(function()
				local Delta = UserInputService:GetMouseDelta()
				local X, Y = Delta.X, Delta.Y
				Camera.CFrame *= CFrame.Angles(0, math.rad(-X * 0.5), 0) * CFrame.Angles(math.rad(-Y * 0.5), 0, 0)
				local Params = RaycastParams.new()
				Params.FilterType = Enum.RaycastFilterType.Exclude
				Params.FilterDescendantsInstances = { LocalPlayer.Character, BoatPreview }
				local CameraHit = workspace:Raycast(Camera.CFrame.Position, Camera.CFrame.LookVector * 500, Params)
				if CameraHit then
					BoatSpawnLocation = CameraHit.Position + Vector3.new(0, 10, 0)
					BoatPreview:PivotTo(CFrame.new(BoatSpawnLocation))
				end
			end)
			local InputConnection
			InputConnection = UserInputService.InputBegan:Connect(function(Input)
				if Input.UserInputType == Enum.UserInputType.MouseButton1 then
					InputConnection:Disconnect()
					CameraMotionConnection:Disconnect()
					Camera.CameraType = Enum.CameraType.Custom
					UserInputService.MouseBehavior = Enum.MouseBehavior.Default
					LocalPlayer.Character:PivotTo(ShipwrightNPC:GetPivot())
					task.wait(0.3)
					fireproximityprompt(ShipwrightNPC.dialogprompt)
					local Result = ShipwrightNPC.shipwright.giveUI:InvokeServer()
					BoatPreview:Destroy()
					if Result then
						Utils.Net("RF", "Boats/Spawn"):InvokeServer(BoatName)
						Utils.Net("RE", "Boats/Close"):FireServer()
						LocalPlayer.PlayerGui.hud.safezone.shipwright.Visible = false
						repeat
							task.wait(0.5)
						until Interface.ActiveBoats:FindFirstChild(LocalPlayer.Name)
						local Ship = Interface.ActiveBoats:FindFirstChild(LocalPlayer.Name):FindFirstChildOfClass("Model") :: Model
						local Seat = Ship:FindFirstChildOfClass("VehicleSeat")
						local SitPrompt = Seat:WaitForChild("sitprompt")
						task.wait(0.5)
						fireproximityprompt(SitPrompt)
						task.wait(0.5)
						for i = 1, 60 do
							task.wait()
							Ship:PivotTo(CFrame.new(BoatSpawnLocation))
						end
						Ship.PlanePart.Rotation = Vector3.new(0, 0, 0)
						local WaterRayParams = RaycastParams.new()
						WaterRayParams.FilterType = Enum.RaycastFilterType.Include
						WaterRayParams.FilterDescendantsInstances = { workspace.Terrain }
						WaterRayParams.IgnoreWater = false
						local WaterHeight = workspace:Raycast(Ship.PlanePart.Position + Vector3.new(0, 100, 0), Vector3.new(0, -255, 0))
						if WaterHeight then
							Ship.PlanePart.Position = Ship.PlanePart.Position * Vector3.new(1, 0, 1) + Vector3.new(0, 127, 0)
						end
					end
				end
			end)
		end
	})

	-- Automation Tab
	local AutomationMiscSection = Tabs.Automation:CreateSection("Enviromental")

	Toggles.AutoMeteor = AutomationMiscSection:CreateToggle({
		Name = "Auto-Meteor",
		CurrentValue = false,
		Flag = "AutoMeteor",
		Callback = function(Value) end,
	})

	local AutomationFishingSection = Tabs.Automation:CreateSection("Fishing")

	Toggles.ZoneFish = AutomationFishingSection:CreateToggle({
		Name = "Zone-fish",
		CurrentValue = false,
		Flag = "ZoneFish",
		Callback = function(Value)
			if Value then
				Toggles.InfiniteOxygen:Set(true)
				ZoneFishOrigin = LocalPlayer.Character:GetPivot()
			else
				for _, State: Enum.HumanoidStateType in next, Enum.HumanoidStateType:GetEnumItems() do
					LocalPlayer.Character.Humanoid:SetStateEnabled(State, true)
				end
				if ZoneFishOrigin then
					LocalPlayer.Character.Humanoid:UnequipTools()
					for _ = 1, 10 do
						task.wait()
						Utils.TP(ZoneFishOrigin.Position)
					end
					ZoneFishOrigin = nil
				end
			end
		end,
	})

	Elements.ZoneFishDropdown = AutomationFishingSection:CreateDropdown({
		Name = "Select zone",
		Options = {},
		CurrentOption = "",
		MultipleOptions = false,
		Flag = "ZoneFishDropdown",
		Callback = function(Option) end
	})

	local AutomationEconomySection = Tabs.Automation:CreateSection("Economy")

	Toggles.AutoSell = AutomationEconomySection:CreateToggle({
		Name = "Auto-sell",
		CurrentValue = false,
		Flag = "AutoSell",
		Callback = function(Value) end,
	})

	-- Visuals Tab
	local GameVisualsSection = Tabs.Visuals:CreateSection("In-game")

	Toggles.NoLocationCC = GameVisualsSection:CreateToggle({
		Name = "No ambient",
		CurrentValue = false,
		Flag = "NoLocationCC",
		Callback = function(Value) end,
	})

	-- Vulnerabilities Tab
	local GameplayDisruptionSection = Tabs.Vulnerabilities:CreateSection("Gameplay Disruption")

	Toggles.ServerStresser = GameplayDisruptionSection:CreateToggle({
		Name = "Lag/Crash server",
		CurrentValue = false,
		Flag = "ServerStresser",
		Callback = function(Value)
			if not Value then
				game:GetService("TeleportService"):Teleport(game.PlaceId, LocalPlayer)
			else
				Utils.TP(LocalPlayer.Character:GetPivot().Position + Vector3.new(0, 9e9, 0))
			end
		end,
	})

	GameplayDisruptionSection:CreateLabel("The server lagger is irreversible and you will be forced to rejoin if you want to disable it.")

	local VulnSection = Tabs.Vulnerabilities:CreateSection("Vulnerabilities")

	VulnSection:CreateLabel("dupe coming 2025")

	-- Settings Tab
	local MenuSection = Tabs.Settings:CreateSection("Menu")

	MenuSection:CreateButton({
		Name = "Unload",
		Callback = Unload
	})

	MenuSection:CreateKeybind({
		Name = "Menu Keybind",
		CurrentKeybind = "RightShift",
		HoldToInteract = false,
		Flag = "MenuKeybind",
		Callback = function(Keybind) end
	})

	-- Define TeleportLocations and FishingZones
	local TeleportLocations = {}
	local TeleportLocations_DropDownValues = {}

	for _, Location in next, Interface.TeleportSpots:GetChildren() do
		TeleportLocations[Utils.Capitalize(Location.Name)] = Location.Position + Vector3.new(0, 6, 0)
	end

	for Name, Position in next, TeleportLocations do
		table.insert(TeleportLocations_DropDownValues, Name)
	end

	table.sort(TeleportLocations_DropDownValues)
	Elements.TeleportsDropdown:Refresh(TeleportLocations_DropDownValues, true)

	local FishingZones = {}
	local FishingZones_DropDownValues = {}

	for _, Zone in next, workspace:WaitForChild("zones"):WaitForChild("fishing"):GetChildren() do
		if not FishingZones[Zone.Name] then
			FishingZones[Zone.Name] = Zone
			table.insert(FishingZones_DropDownValues, Zone.Name)
		end
	end

	table.sort(FishingZones_DropDownValues)
	Elements.ZoneFishDropdown:Refresh(FishingZones_DropDownValues, true)

	local function GetToggleValue(Name: string): boolean?
		return Rayfield.Flags[Name]
	end

	local function GetOptionValue(Name: string)
		return Rayfield.Flags[Name]
	end

	local Utils = {}
	function Utils.CountInstances(Parent: Instance, Name: string): number
		local Count = 0
		for _, Instance in next, Parent:GetChildren() do
			if Instance.Name == Name then
				Count += 1
			end
		end
		return Count
	end

	function Utils:BreakVelocity()
		if LocalPlayer.Character then
			task.spawn(function()
				for i = 20, 1, -1 do
					RunService.Heartbeat:Wait()
					for _, Part in next, LocalPlayer.Character:GetDescendants() do
						if Part:IsA("BasePart") then
							Part.Velocity = Vector3.new(0, 0, 0)
							Part.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
						end
					end
				end
			end)
		end
	end

	function Utils.ToggleLocationCC(Value: boolean)
		local LocationCC = Lighting:FindFirstChild("location")
		if LocationCC then
			LocationCC.Enabled = Value
		end
	end

	function Utils.GameNotify(Message: string)
		ReplicatedStorage.events.anno_localthoughtbig:Fire(Message, nil, nil, nil, "Exotic")
	end

	function Utils.GetCharacters()
		local Characters = {}
		for _, Player: Player in next, Players:GetPlayers() do
			if Player.Character then
				table.insert(Characters, Player.Character)
			end
		end
		return Characters
	end

	function Utils.Net(Type: string, Index: string)
		return ReplicatedStorage.packages.Net:FindFirstChild(Type .. "/" .. Index)
	end

	function Utils.Character()
		return LocalPlayer.Character
	end

	function Utils.Humanoid(): Humanoid?
		local Character = Utils.Character()
		if Character then
			return Character:FindFirstChildOfClass("Humanoid")
		end
		return nil
	end

	function Utils.CastTo(A: Vector3, B: Vector3, Params: RaycastParams): RaycastResult?
		local Direction = (B - A)
		return workspace:Raycast(A, Direction, Params)
	end

	function Utils.SafePosition(Position: Vector3, Range: number)
		local Characters = Utils.GetCharacters()
		local RayParams = RaycastParams.new()
		RayParams.FilterType = Enum.RaycastFilterType.Exclude
		RayParams.RespectCanCollide = true
		RayParams.FilterDescendantsInstances = Characters
		for _, Character in next, Characters do
			local Head = Character:FindFirstChild("Head")
			local Pivot = Character:GetPivot()
			if Head then
				local Raycast = Utils.CastTo(Position, Head.Position, RayParams)
				if Raycast then
					return false
				end
			end
			if Pivot then
				local Distance = (Position - Pivot.Position).Magnitude * 0.5
				if Distance <= Range then
					return false
				end
			end
		end
		return true
	end

	function Utils.TP(Target: Vector3 | CFrame | PVInstance, CheckSafe: boolean?): boolean
		local Pivot: CFrame
		if typeof(Target) == "CFrame" then
			Pivot = Target
		elseif typeof(Target) == "Vector3" then
			Pivot = CFrame.new(Target)
		elseif typeof(Target) == "PVInstance" then
			Pivot = Target:GetPivot()
		end
		if CheckSafe then
			if not Utils.SafePosition(Pivot.Position, Configuration.CheckSafeRange) then
				return false
			end
		end
		local Character = Utils.Character()
		if Character then
			Character:PivotTo(Pivot)
			return true
		end
		return false
	end

	function Utils.EliminateVelocity(Model: Model): nil
		for _, Part in next, Model:GetDescendants() do
			if Part:IsA("BasePart") then
				Part.Velocity = Vector3.new(0, 0, 0)
				Part.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
			end
		end
		return nil
	end

	function Utils.GenericToast(Duration: number, Message: string, CustomTitle: string?)
		local MessageTitle = CustomTitle or Title
		Rayfield:Notify({
			Title = MessageTitle,
			Content = Message,
			Duration = Duration,
			Image = "rbxassetid://18259985431",
		})
	end

	function Utils.GetUsernameMatch(PartialName: string): Player?
		local BestMatch = nil
		local BestMatchLength = 0
		for _, Player in next, Players:GetPlayers() do
			if string.find(Player.Name:lower(), PartialName:lower()) then
				if #Player.Name > BestMatchLength then
					BestMatch = Player
					BestMatchLength = #Player.Name
				end
			end
		end
		return BestMatch
	end

	function Utils.CharacterChildAdded(Child: Instance)
		if Child:IsA("Tool") then
			CurrentTool = Child
			if GetToggleValue("ServerStresser") then
				local FishModel = Child:WaitForChild("Fish", 1)
				if FishModel then
					FishModel:Destroy()
				end
				task.delay(0.5, function()
					for i, v in next, Child:GetDescendants() do
						if v:IsA("BasePart") then
							v.Anchored = true
						end
					end
				end)
			end
		elseif Child:IsA("Humanoid") then
			Collect(Child.StateChanged:Connect(function()
				if GetToggleValue("ZoneFish") then
					for _, State: Enum.HumanoidStateType in next, Enum.HumanoidStateType:GetEnumItems() do
						if State ~= Enum.HumanoidStateType.Running then
							Child:SetStateEnabled(State, false)
						end
					end
					Child:ChangeState(Enum.HumanoidStateType.Running)
				end
			end))
			Collect(Child.Died:Once(function()
				Toggles.ZoneFish:Set(false)
			end))
		end
	end

	function Utils.CharacterChildRemoved(Child: Instance)
		if Child:IsA("Tool") then
			CurrentTool = nil
		end
	end

	function Utils.CharacterAdded(Character: Model)
		for _, Child in next, Character:GetChildren() do
			Utils.CharacterChildAdded(Child)
		end
		Collect(Character.ChildAdded:Connect(Utils.CharacterChildAdded))
		Collect(Character.ChildRemoved:Connect(Utils.CharacterChildRemoved))
		local Zone = Character:WaitForChild("zone", 1) :: ObjectValue
		if Zone then
			Collect(RunService.RenderStepped:Connect(function()
				if GetToggleValue("DisablePeakEffects") then
					Zone.Value = VeryImportantPart
				end
			end))
		end
	end

	function Utils.Capitalize(String: string): string
		return string.upper(string.sub(String, 1, 1)) .. string.sub(String, 2)
	end

	function Utils.GetNPC(Type: string, Single: boolean?): Model | { Model } | nil
		local function GetNPCType(NPC: Model)
			local NPCType = "Unknown"
			if NPC:FindFirstChild("shipwright") then
				NPCType = "Shipwright"
			elseif NPC:FindFirstChild("merchant") then
				NPCType = "Merchant"
			elseif NPC:FindFirstChild("angler") then
				NPCType = "Angler"
			end
			return NPCType
		end
		local NPCs = Interface.NPCs:GetChildren()
		local Results = {}
		for _, Character in next, NPCs do
			local NPCType = GetNPCType(Character)
			if NPCType == Type then
				if Single then
					return Character
				else
					table.insert(Results, Character)
				end
			end
		end
		return nil
	end

	function Utils.BoatsChanged()
		local Boats = Interface.PlayerData.Boats:GetChildren()
		State.OwnedBoats = {}
		for _, Boat in next, Boats do
			table.insert(State.OwnedBoats, Boat.Name)
		end
		Elements.BoatSpawnDropdown:Refresh(State.OwnedBoats, true)
	end

	function Utils.UpdateShopDropdown()
		local Items = workspace:WaitForChild("world"):WaitForChild("interactables"):GetChildren()
		local Values = {}
		for _, Item in next, Items do
			table.insert(Values, Item.Name)
		end
		Elements.RemoteShopDropdown:Refresh(Values, true)
	end

	local function ResetTool()
		if CurrentTool then
			local ToolCache = LocalPlayer.Character:FindFirstChildOfClass("Tool")
			if CurrentTool then
				if State.LastToolReset + State.ToolResetCooldown < os.clock() then
					State.LastToolReset = os.clock()
					LocalPlayer.Character.Humanoid:UnequipTools()
					task.wait()
					ToolCache.Parent = LocalPlayer.Character
				end
			end
		end
	end

	local function Unload()
		Rayfield:Destroy()
		RunService:Set3dRenderingEnabled(true)
		VelocityFly:Toggle(false)
		for _, Item in ipairs(Collection) do
			if typeof(Item) == "RBXScriptConnection" then
				Item:Disconnect()
			end
			if type(Item) == "thread" then
				coroutine.close(Item)
			end
		end
		local Inventory = WaitForTable(LocalPlayer.PlayerGui, { "hud", "safezone", "backpack" })
		if Inventory then
			Inventory.Visible = true
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		end
		Utils.ToggleLocationCC(true)
		if GetToggleValue("ZoneFish") then
			task.defer(function()
				LocalPlayer.Character.Humanoid:UnequipTools()
				for _ = 1, 10 do
					task.wait()
					Utils.TP(ZoneFishOrigin.Position)
				end
				ZoneFishOrigin = nil
			end)
		end
		OnUnload:Fire()
		getgenv().sasware_fisch_unload = nil
		Utils.GenericToast(3, "Unloaded successfully!")
		Unloaded = true
	end

	getgenv().sasware_fisch_unload = Unload

	-- Load bypasses
	do
		if game.PlaceVersion >= 3744 and (game.PlaceVersion <= PreloadConstants.PlaceVersionSupport) then
			local URL = "https://raw.githubusercontent.com/centerepic/sasware-fisch/refs/heads/main/bypasses/"
				.. PreloadConstants.BypassVersion
				.. ".luau"
			local Success, Error = pcall(function()
				return loadstring(game:HttpGet(URL))()
			end)
			if not Success then
				LocalPlayer:Kick("Failed to load SasGuard! " .. Error)
			end
		end
	end

	-- Initialize hooks / script modifications
	if not NO_HOOKING then
		local FakeFishRadar = Interface.FishRadar:Clone()
		local FishRadarTool = Instance.new("Tool")
		for _, Child in next, FakeFishRadar:GetChildren() do
			Child.Parent = FishRadarTool
		end
		FakeFishRadar:Destroy()
		FishRadarTool.radar.Enabled = false
		FishRadarTool.radar.ui.UIStroke.Color = Color3.fromRGB(204, 128, 255)
		FishRadarTool.Parent = LocalPlayer.PlayerScripts
		Toggles.FakeFishRadar.Callback = function(Value)
			if Value == false and PreAutoloadConfig then
				return
			end
			for _, Connection in next, getconnections(FishRadarTool.Activated) do
				local cf = Connection.Function
				debug.setupvalue(cf, 1, false)
				setthreadidentity(2)
				task.spawn(Connection.Function)
				setthreadidentity(7)
			end
			FishRadarTool.radar.Enabled = true
		end
		OnUnload.Event:Once(function()
			FishRadarTool:Destroy()
		end)
	end

	local FakeTank = Instance.new("Glue")
	FakeTank.Name = "DivingTank"
	FakeTank:SetAttribute("Tier", 9e9)
	OnUnload.Event:Once(function()
		FakeTank:Destroy()
	end)

	Toggles.InfiniteOxygen.Callback = function(Value)
		if Value then
			FakeTank.Parent = LocalPlayer.Character
		else
			FakeTank.Parent = nil
		end
	end

	setthreadidentity(7)

	Utils.BoatsChanged()

	Collect(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		Camera = workspace.CurrentCamera
	end))

	Collect(Interface.PlayerData.Boats.AncestryChanged:Connect(Utils.BoatsChanged))

	Collect(workspace:WaitForChild("active").ChildAdded:Connect(function(Child: Instance)
		if Child:IsA("Model") then
			local Fish = Child:WaitForChild("Fish", 1)
			if Fish then
				if GetToggleValue("DestroyFish") then
					task.wait()
					Child:Destroy()
				end
			end
		end
	end))

	Collect(Interface.Inventory:GetPropertyChangedSignal("Visible"):Connect(function()
		if GetToggleValue("DisableInventory") and Interface.Inventory.Visible == true then
			task.wait()
			Interface.Inventory.Visible = false
		end
	end))

	Collect(Interface.MeteorItems.ChildAdded:Connect(function(Item: Model)
		if GetToggleValue("AutoMeteor") then
			State.GettingMeteor = true
			local Origin = LocalPlayer.Character:GetPivot()
			local Prompt: ProximityPrompt = WaitForTable(Item, { "Center", "prompt" }, 5)
			local Center: Part = Prompt.Parent :: Part
			local TPConnection = RunService.PostSimulation:Connect(function()
				Utils.TP(Center:GetPivot() - (Vector3.yAxis * 5))
			end)
			task.delay(2, function()
				fireproximityprompt(Prompt)
			end)
			task.delay(4, function()
				TPConnection:Disconnect()
				Utils.TP(Origin)
				State.GettingMeteor = false
			end)
		end
	end))

	if not NO_HOOKING then
		local oldindex
		oldindex = hookmetamethod(game, "__index", function(...)
			if not Unloaded then
				if not checkcaller() then
					local Args = { ... }
					local self, key = Args[1], Args[2]
					if self == Interface.Inventory and key == "Visible" then
						local callingscript = getcallingscript()
						if callingscript and (not game.IsDescendantOf(callingscript, Interface.Inventory)) then
							return true
						end
					end
				end
			end
			return oldindex(...)
		end)

		local oldnamecall
		oldnamecall = hookmetamethod(game, "__namecall", function(...)
			if not Unloaded then
				if not checkcaller() then
					local Method = getnamecallmethod()
					local Args = { ... }
					local self = table.remove(Args, 1)
					if Method == "FireServer" then
						if self == Remotes.ReelFinished then
							if GetToggleValue("PerfectReel") then
								Args[1] = 100
								Args[2] = true
							end
						elseif tostring(self) == "cast" then
							if GetToggleValue("PerfectCast") then
								Args[1] = 100
							end
						end
						return oldnamecall(self, unpack(Args))
					end
				end
			end
			return oldnamecall(...)
		end)
	end

	local ShopUpdateCoroutine = coroutine.create(function()
		while task.wait(1) do
			if GetToggleValue("AutoSell") then
				Remotes.SellAll:InvokeServer()
			end
			Utils.UpdateShopDropdown()
		end
	end)

	local AutoClickCoroutine = coroutine.create(function()
		function Utils.MountShakeUI(ShakeUI: ScreenGui)
			local SafeZone: Frame? = ShakeUI:WaitForChild("safezone", 5) :: Frame?
			local function HandleButton(Button: ImageButton)
				Button.Selectable = true
				if EnsureInstance(Button) then
					GuiService.SelectedObject = Button
				end
			end
			if not SafeZone then
				dbgwarn("Unable to mount shake UI.")
				return
			end
			if GetToggleValue("CenterShake") then
				local Connect = SafeZone:WaitForChild("connect", 1)
				if Connect then
					Connect.Enabled = false
				end
				SafeZone.Size = UDim2.fromOffset(0, 0)
				SafeZone.Position = UDim2.fromScale(0.5, 0.5)
				SafeZone.AnchorPoint = Vector2.new(0.5, 0.5)
			end
			if GetToggleValue("AutoShake") then
				local Connection = SafeZone.ChildAdded:Connect(function(Child)
					if not Child:IsA("ImageButton") then return end
					if replicatesignal then
						replicatesignal(Child.MouseButton1Click)
						task.delay(0.05, function() Child:Destroy() end)
						return
					end
					local Done = false
					task.spawn(function()
						repeat
							RunService.Heartbeat:Wait()
							HandleButton(Child)
						until Done
					end)
					task.spawn(function()
						repeat
							RunService.Heartbeat:Wait()
						until (not Child) or (not Child:IsDescendantOf(SafeZone))
						Done = true
					end)
				end)
				if replicatesignal then return end
				repeat
					RunService.Heartbeat:Wait()
					if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(SafeZone) then
						VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Return, false, game)
						VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Return, false, game)
					end
					RunService.Heartbeat:Wait()
				until not SafeZone:IsDescendantOf(LocalPlayer.PlayerGui)
				Connection:Disconnect()
				GuiService.SelectedObject = nil
			end
		end
		Collect(LocalPlayer.PlayerGui.ChildAdded:Connect(function(Child: Instance)
			if Child.Name == "shakeui" and Child:IsA("ScreenGui") then
				Utils.MountShakeUI(Child)
			end
		end))
	end)

	local AutoReelCoroutine = coroutine.create(function()
		while true do
			RunService.RenderStepped:Wait()
			local ReelUI: ScreenGui = LocalPlayer.PlayerGui:FindFirstChild("reel")
			if not ReelUI then
				continue
			end
			if GetToggleValue("InstantReel") then
				local Bar = ReelUI:FindFirstChild("bar")
				if Bar then
					local ReelScript = Bar:FindFirstChild("reel")
					if ReelScript and ReelScript.Enabled == true then
						Remotes.ReelFinished:FireServer(100, GetToggleValue("PerfectReel"))
					end
				end
			elseif GetToggleValue("AutoReel") then
				local Bar = ReelUI:FindFirstChild("bar")
				if not Bar then
					continue
				end
				local PlayerBar: Frame = Bar:FindFirstChild("playerbar")
				local TargetBar: Frame = Bar:FindFirstChild("fish")
				while Bar and ReelUI:IsDescendantOf(LocalPlayer.PlayerGui) do
					RunService.RenderStepped:Wait()
					local UnfilteredTargetPosition = PlayerBar.Position:Lerp(TargetBar.Position, 0.7)
					local TargetPosition = UDim2.fromScale(
						math.clamp(UnfilteredTargetPosition.X.Scale, 0.15, 0.85),
						UnfilteredTargetPosition.Y.Scale
					)
					PlayerBar.Position = TargetPosition
				end
			end
		end
	end)

	local AutoCastCoroutine = coroutine.create(function()
		local LastCastAttempt = 0
		while task.wait(0.5) do
			if GetToggleValue("AutoCast") then
				pcall(function()
					if not CurrentTool then
						return
					end
					local Values = CurrentTool:FindFirstChild("values")
					if CurrentTool and Values then
						local Events = CurrentTool:FindFirstChild("events")
						if
							Values:FindFirstChild("bite")
							and Values.bite.Value == true
							and Values.casted.Value == true
						then
							if (not LocalPlayer.PlayerGui:FindFirstChild("reel")) and tick() - LastCastAttempt > 5 then
								ResetTool()
							end
						end
						if Utils.CountInstances(LocalPlayer.PlayerGui, "reel") > 1 then
							ResetTool()
							for _, Child in next, LocalPlayer.PlayerGui:GetChildren() do
								if Child.Name == "reel" then
									Child:Destroy()
								end
							end
						end
						if Values.casted.Value == false then
							LastCastAttempt = tick()
							local AnimationFolder = ReplicatedStorage:WaitForChild("resources")
								:WaitForChild("animations")
							local CastAnimation: AnimationTrack = LocalPlayer.Character
								:FindFirstChild("Humanoid")
								:LoadAnimation(AnimationFolder.fishing.throw)
							CastAnimation.Priority = Enum.AnimationPriority.Action3
							CastAnimation:Play()
							Events.cast:FireServer(100, 1)
							CastAnimation.Stopped:Once(function()
								CastAnimation:Destroy()
								local WaitingAnimation: AnimationTrack = LocalPlayer.Character
									:FindFirstChild("Humanoid")
									:LoadAnimation(AnimationFolder.fishing.waiting)
								WaitingAnimation.Priority = Enum.AnimationPriority.Action3
								WaitingAnimation:Play()
								local UnequippedLoop, CastConnection
								CastConnection = Values.casted.Changed:Once(function()
									WaitingAnimation:Stop()
									WaitingAnimation:Destroy()
									coroutine.close(UnequippedLoop)
								end)
								UnequippedLoop = coroutine.create(function()
									repeat
										task.wait()
									until not CurrentTool
									WaitingAnimation:Stop()
									WaitingAnimation:Destroy()
									CastConnection:Disconnect()
								end)
								coroutine.resume(UnequippedLoop)
							end)
						end
					end
				end)
			end
		end
	end)

	local ServerStressCoroutine = coroutine.create(function()
		local Backpack = LocalPlayer.Backpack
		local function IsFish(Tool: Tool)
			return Tool:FindFirstChild("fishscript") or (Tool:GetAttribute("IsFish") == true)
		end
		while task.wait(5) do
			if not GetToggleValue("ServerStresser") then
				continue
			end
			for i, Tool in next, Backpack:GetChildren() do
				task.spawn(function()
					if IsFish(Tool) then
						Tool:SetAttribute("IsFish", true)
						local FishModel = Tool:FindFirstChild("Fish")
						if FishModel then
							FishModel:Destroy()
						end
						Tool.Parent = LocalPlayer.Character
					end
				end)
			end
			LocalPlayer.Character.Humanoid:UnequipTools()
		end
	end)

	Collect(RunService.RenderStepped:Connect(function()
		local Inventory = WaitForTable(LocalPlayer.PlayerGui, { "hud", "safezone", "backpack" })
		if Inventory and Inventory.Visible then
			Inventory.Visible = not GetToggleValue("DisableInventory")
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, GetToggleValue("DisableInventory"))
		end
		if GetToggleValue("SpamTool") then
			if CurrentTool then
				for i = 20, 1, -1 do
					CurrentTool:Activate()
				end
			end
		end
		if GetToggleValue("NoLocationCC") then
			Utils.ToggleLocationCC(false)
		else
			Utils.ToggleLocationCC(true)
		end
	end))

	Collect(RunService.PostSimulation:Connect(function()
		if GetToggleValue("ZoneFish") then
			if State.GettingMeteor then
				return
			end
			for _, Part in next, LocalPlayer.Character:GetDescendants() do
				if Part:IsA("BasePart") then
					Part.CanTouch = false
					Part.AssemblyLinearVelocity = Vector3.zero
					Part.AssemblyAngularVelocity = Vector3.zero
				end
			end
			local Zone = FishingZones[GetOptionValue("ZoneFishDropdown")]
			if Zone then
				local Origin = Zone:GetPivot()
				Utils.TP(Origin - Vector3.new(0, 20, 0))
				if CurrentTool then
					local Bobber = CurrentTool:FindFirstChild("bobber")
					if Bobber then
						local Rope = Bobber:FindFirstChildOfClass("RopeConstraint")
						if Rope then
							Rope.Length = 9e9
						end
						Bobber:PivotTo(Origin)
					end
				end
			end
		elseif GetToggleValue("InstantBob") then
			if CurrentTool then
				local Bobber = CurrentTool:FindFirstChild("bobber")
				if Bobber then
					local Params = RaycastParams.new()
					Params.FilterType = Enum.RaycastFilterType.Include
					Params.FilterDescendantsInstances = { workspace.Terrain }
					local RaycastResult = workspace:Raycast(Bobber.Position, -Vector3.yAxis * 100, Params)
					if RaycastResult then
						if RaycastResult.Instance:IsA("Terrain") then
							Bobber:PivotTo(CFrame.new(RaycastResult.Position))
						end
					end
				end
			end
		end
	end))

	Collect(LocalPlayer.Idled:Connect(function()
		if GetToggleValue("AntiAFK") then
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end
	end))

	-- Start coroutines
	coroutine.resume(ServerStressCoroutine)
	coroutine.resume(AutoClickCoroutine)
	coroutine.resume(AutoReelCoroutine)
	coroutine.resume(AutoCastCoroutine)
	coroutine.resume(ShopUpdateCoroutine)
	Collect(ServerStressCoroutine)
	Collect(AutoClickCoroutine)
	Collect(AutoReelCoroutine)
	Collect(AutoCastCoroutine)
	Collect(ShopUpdateCoroutine)

	Collect(LocalPlayer.CharacterAdded:Connect(Utils.CharacterAdded))

	OnUnload.Event:Once(function()
		for _, PersistentModel: Model in next, CollectionService:GetTagged("ForcePersistent") do
			if PersistentModel:GetAttribute("OldStreamingMode") then
				local OldStreamingMode: string = PersistentModel:GetAttribute("OldStreamingMode") :: string
				PersistentModel.ModelStreamingMode = Enum.ModelStreamingMode[OldStreamingMode] :: Enum.ModelStreamingMode
			else
				PersistentModel.ModelStreamingMode = Enum.ModelStreamingMode.Default
			end
			CollectionService:RemoveTag(PersistentModel, "ForcePersistent")
			PersistentModel:SetAttribute("OldStreamingMode", nil)
		end
	end)

	if LocalPlayer.Character then
		Utils.CharacterAdded(LocalPlayer.Character)
	end

	PreAutoloadConfig = false
	Utils.GameNotify("Sasware [Fisch] loaded successfully!")
end)

if not Success then
	warn("Error:", Error)
end
