local StateMachine = {}
StateMachine.__index = StateMachine

local waypoints    = workspace.Museum.NPCGuard.NPCGuardWaypoints
local floor1Waypoints = waypoints.Floor1
local ss  = game:GetService("ServerStorage")
local NPC = ss.NPCGuard.Guard1

local RS = game:GetService("ReplicatedStorage")
local shared = RS.Shared
local deepCopy = require(shared.DeepCopy)

local inMuseumPart = workspace.Museum.NPCGuard.InMuseumPart

local runService = game:GetService("RunService")

local connection 

StateMachine.waypointsOrder = {

	["Floor1"] = {
		Floor1Origin  = {"Floor1End1_L", "Floor1End1_R", "Floor2Origin"}, 
		Floor1End1_L  = {"Floor1EndMid_L", "Floor1Origin"},
		Floor1End1_R  = {"Floor1EndMid_R", "Floor1Origin"},
		Floor1EndMid_L = {"Floor1End2_L", "Floor1End1_L"},
		Floor1EndMid_R = {"Floor1End2_R", "Floor1End1_R"},
		Floor1End2_L  = {"Floor1EndMid_L"},
		Floor1End2_R  = {"Floor1EndMid_R"},
	},

	["Floor2"] = {

		Floor2Origin  = {"Floor2End1_L", "Floor2End1_R", "Floor1Origin"},
		Floor2End1_L  = {"Floor2Origin", "Floor2End2_L"},
		Floor2End1_R  = {"Floor2Origin", "Floor2End2_R"},
		Floor2End2_L  = {"Floor2End1_L"},
		Floor2End2_R  = {"Floor2End1_R"},
	}
}

StateMachine.waypointsWhiteList = {"Floor2End1_R", "Floor2End1_L", "Floor1EndMid_R", "Floor1EndMid_L"}

function StateMachine.new(states, initialState)

	local self = setmetatable({}, StateMachine)
	self.states = states
	self.currentState = initialState
	self.currentWaypoint = "Floor1Origin"
	self.currentFloor   = "Floor1"
	self.lastTarget = nil
	self.lastTargetCheck = tick()

	self.npc = NPC:Clone()
	self.npc.HumanoidRootPart.CFrame = floor1Waypoints["Floor1Origin"].CFrame + Vector3.new(0, 3, 0)
	self.npc.Parent = workspace.Museum.NPCGuard

	self.lastWaypoints = {}

	if self.states[initialState] and self.states[initialState].onEnter then

		self.states[initialState].onEnter(self)
	end
	return self
end

function StateMachine:getClosestWaypoint()

	if self.currentState == "Chase" then return nil, nil end

	local hrp = self.npc:FindFirstChild("HumanoidRootPart")
	local lastDist = math.huge

	local selectPart = nil

	for _, part in waypoints:GetDescendants() do

		if part:IsA("BasePart") then

			local dist = (part.Position - hrp.Position).Magnitude

			if dist < lastDist then

				lastDist = dist

				selectPart = part
			end
		end
	end

	self.currentWaypoint = selectPart.Name
	self.currentFloor= selectPart.Parent.Name
	self.npc.HumanoidRootPart.CFrame = selectPart.CFrame + Vector3.new(0, 5, 0)

	return selectPart, selectPart.Position
end

function StateMachine:getNextWaypoint()

	local floorTable = StateMachine.waypointsOrder[self.currentFloor]

	if self.currentWaypoint == nil and floorTable[self.currentWaypoint] == nil then

		return self:getClosestWaypoint()

	else

		if self.currentState == "Chase" then return nil, nil end

		if not floorTable then return nil, nil end

		local options = deepCopy(floorTable[self.currentWaypoint])
		if not options or #options == 0 then return nil, nil end

		for _, waypoint in self.lastWaypoints do

			local idx = table.find(options, waypoint)
			if idx then table.remove(options, idx) end
		end

		if #options == 0 then return nil, nil end

		local nextName = options[math.random(1, #options)]

		local part = nil

		for _, p in waypoints:GetDescendants() do

			if p.Name == nextName then

				part = p
				break
			end
		end

		if not part then return nil, nil end

		if not table.find(StateMachine.waypointsWhiteList, nextName) then

			table.insert(self.lastWaypoints, nextName)
		end

		self.currentFloor = part.Parent.Name
		self.currentWaypoint = nextName

		if #self.lastWaypoints >= 2 then

			table.remove(self.lastWaypoints, 1)
		end

		return part, part.Position
	end
end

function StateMachine:findNearestTarget()

	if self.lastTargetCheck and  (tick() - self.lastTargetCheck) < 0.1 then

		return self.lastTarget
	end

	self.lastTargetCheck = tick()

	local minDist = 40
	local nearestTarget = nil
	local hrp = self.npc:FindFirstChild("HumanoidRootPart")
	if not hrp then return nil end

	for _, player in game.Players:GetPlayers() do

		local char = player.Character
		if not char then continue end

		local targetHRP = char:FindFirstChild("HumanoidRootPart")
		if not targetHRP then continue end

		local dir = targetHRP.Position - hrp.Position
		local distance = dir.Magnitude

		if distance > minDist then continue end

		local raycastParams = RaycastParams.new()
		raycastParams.FilterDescendantsInstances = {self.npc}
		raycastParams.FilterType = Enum.RaycastFilterType.Exclude

		local raycast = workspace:Raycast(hrp.Position, dir.Unit * distance, raycastParams)

		if not raycast then continue end

		if not raycast.Instance:IsDescendantOf(char) then continue end

		for _, part in workspace:GetPartsInPart(targetHRP) do

			if part == inMuseumPart then

				nearestTarget = targetHRP
				break
			end
		end
	end

	return nearestTarget
end

function StateMachine:transition(newState)

	if newState == self.currentState then return end

	local oldState = self.states[self.currentState]

	if oldState and oldState.onExit then

		oldState.onExit(self)
	end

	self.currentState = newState

	local newS = self.states[newState]

	if newS and newS.onEnter then

		newS.onEnter(self)
	end
end

function StateMachine:update(dt)

	local currentState = self.states[self.currentState]
	if currentState and currentState.onUpdate then

		currentState.onUpdate(self, dt)
	end
end

StateMachine.OnLoop = function()

	local function walkEnter(self)

		local hum = self.npc:FindFirstChild("Humanoid")

		if hum then 

			hum.WalkSpeed = 16 
		end
	end

	local function walkUpdate(self, dt)
		local hum = self.npc:FindFirstChild("Humanoid")
		if not hum then return end

		local part, pos = self:getNextWaypoint()
		if not part or not pos then return end

		local MAX_ATTEMPTS = 3
		local attempts = 0
		local reached = false

		repeat
			hum:MoveTo(pos, part)
			reached = hum.MoveToFinished:Wait()
			attempts += 1
		until reached or attempts >= MAX_ATTEMPTS or self.currentState ~= "Walk"

		if not reached then
			self.npc.HumanoidRootPart.CFrame = part.CFrame + Vector3.new(0, 3, 0)
		end
	end

	local function idleEnter(self)

		local hum = self.npc:FindFirstChild("Humanoid")
		if hum then hum.WalkSpeed = 0 end

		if self.lastTarget ~= nil then

			self.lastTarget.Parent.Chaser.Value = nil

			self.lastTarget = nil
		end
	end

	local function ChaseUpdate(self, dt)

		local target = self.lastTarget 

		if not target or not target.Parent then

			self:transition("Idle")
			return
		end

		local hrp = self.npc:FindFirstChild("HumanoidRootPart")
		if not hrp then return end

		local inMuseum = false

		if target ~= nil then

			target.Parent.Chaser.Value = self.npc
		end

		for _, part in workspace:GetPartsInPart(target) do

			if part == inMuseumPart then

				inMuseum = true
				break
			end
		end

		if not inMuseum then

			self:transition("Idle")
			return
		end

		self.npc.Humanoid:MoveTo(target.Position, target)
		task.wait(0.2) 
	end

	local function ChaseEnter(self)

		local head = self.npc:FindFirstChild("Head")

		head.Mesh.face2.Parent = head
		head.face1.Parent = head.Mesh

		local hum = self.npc:FindFirstChild("Humanoid")

		if hum then 

			hum.WalkSpeed = 20
		end
	end

	local function ChaseExit(self)

		local head = self.npc:FindFirstChild("Head")
		head.face2.Parent = head.Mesh
		head.Mesh.face1.Parent = head

		self.currentWaypoint = nil

		if self.lastTarget ~= nil then

			self.lastTarget.Parent.Chaser.Value = nil

			self.lastTarget = nil
		end
	end

	local states = {

		Walk = { onEnter = walkEnter, onUpdate = walkUpdate },
		Idle = { onEnter = idleEnter },
		Chase = { onEnter = ChaseEnter, onUpdate = ChaseUpdate, onExit = ChaseExit },
	}

	local newNPC = StateMachine.new(states, "Idle")
	local isRunning = false 

	newNPC.npc.Humanoid.Touched:Connect(function(hit)

		local hum = hit.Parent:FindFirstChild("Humanoid")

		if hum then

			hum.Health = 0
		end
	end)

	task.spawn(function()

		while true do

			local current = newNPC.currentState

			if not isRunning then
				if current == "Walk" or current == "Chase" then
					isRunning = true
					task.spawn(function()
						newNPC:update(0)
						isRunning = false
					end)
				elseif current == "Idle" then
					
					for _, player in game.Players:GetPlayers() do
						
						if not player.Character then continue end
						
						player.Character.Chaser.Value = nil
					end
					
					isRunning = true
					task.spawn(function()
						task.wait(2)
						isRunning = false
						newNPC:transition("Walk")
					end)
				end
			end

			task.wait(0.1)
		end
	end)

	game:GetService("RunService").Heartbeat:Connect(function()

		local current = newNPC.currentState

		if current == "Walk" or current == "Idle" then

			local target = newNPC:findNearestTarget()

			if target then

				newNPC.lastTarget = target 
				isRunning = false
				newNPC:transition("Chase")

			else

				newNPC.lastTarget = nil

			end

		elseif current == "Chase" then

			local target = newNPC:findNearestTarget()
			newNPC.lastTarget = target

			if not target then

				isRunning = false
				newNPC:transition("Idle")
			end
		end
	end)
end

StateMachine.OnLoad = function()

	StateMachine.OnLoop()
end

return StateMachine
