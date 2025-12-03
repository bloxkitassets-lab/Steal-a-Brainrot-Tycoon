--[[
	brainrot manager 
	by my discord - @iwasinvisiblebefore 		my roblox - @taytondoubleseven
 
	this module is the heart of the brainrot system all the stuff
	like spawning, making money, and player interactions happens here
--]]

local BrainrotManager = {} -- creating a new empty table for the module

-- services it'll need --
local Players = game:GetService("Players") -- getting the players service
local ServerScriptService = game:GetService("ServerScriptService") -- getting the server script service
local Workspace = game:GetService("Workspace") -- getting the workspace
local ReplicatedStorage = game:GetService("ReplicatedStorage") -- getting replicated storage
local PhysicsService = game:GetService("PhysicsService") -- getting the physics service

--modules it's using from other scripts --
local Modules = ServerScriptService:WaitForChild("Modules") -- finding the modules folder
local DataManager = require(Modules:WaitForChild("DataManager")) -- loading the data manager module
local StateManager = require(Modules:WaitForChild("StateManager")) -- loading the state manager module
local StealingSystem = require(Modules:WaitForChild("StealingSystem")) -- loading the stealing system
local SoundManager = require(Modules:WaitForChild("SoundManager")) -- loading the sound manager
local PathfindingManager = require(Modules:WaitForChild("PathfindingManager")) -- loading the pathfinding manager
local BuffManager = require(Modules:WaitForChild("BuffManager")) -- loading the buff manager
local UIManager = require(ReplicatedStorage.Modules:WaitForChild("UIManager")) -- loading the ui manager
local GameSettings = require(ReplicatedStorage.Modules:WaitForChild("GameSettings")) -- loading the game settings
local BrainrotModels = require(ReplicatedStorage.Modules:WaitForChild("BrainrotModels")) -- loading the brainrot models table

local TycoonManager -- declaring a variable for the tycoon manager

local Remotes = ReplicatedStorage:WaitForChild("Remotes") -- finding the remotes folder
local SendNotificationEvent = Remotes:WaitForChild("SendNotificationEvent") -- getting the remote event for notifications
local PlaySoundEvent = Remotes:WaitForChild("PlaySoundEvent") -- getting the remote event for playing sounds
local AnimateUIEvent = Remotes:WaitForChild("AnimateUIEvent") -- getting the remote event for ui animations

local BrainrotProximityPromptTemplate = ReplicatedStorage.Assets:WaitForChild("BrainrotProximityPrompt") -- finding the proximity prompt template
local BrainrotInfoGuiTemplate = ReplicatedStorage.Assets:WaitForChild("BrainrotInfoGui") -- finding the info gui template

local cashCollectors = {} -- a table to hold its income threads
local collectDebounce = {} -- a table to manage its debounce for collecting
local collectButtonConnections = {} -- a table to store the button connections

local function getTycoonFromDescendant(part) -- a function to find a tycoon from a part inside it
	local current = part -- setting its current part to the one given
	while current and current.Parent ~= Workspace.ActiveTycoons do -- looping up the hierarchy until it finds the parent folder
		current = current.Parent -- moving up to the parent
	end
	return current -- returning the tycoon model
end

local function setCollisionGroupForModel(model, groupName) -- a function to set the collision group for a whole model
	for k, descendant in ipairs(model:GetDescendants()) do -- looping through all the parts inside the model
		if descendant:IsA("BasePart") then -- checking if the current item is a part
			descendant.CollisionGroup = groupName -- setting the collision group
		end
	end
end

local function stopAndResetBrainrot(brainrot) -- a function to stop a brainrot's movement
	PathfindingManager:stopPathfinding(brainrot) -- calling the stop function in the pathfinding manager
end

local function getVerticalOffset(brainrot) -- a function to figure out how high a brainrot should be placed
	local yOffset -- declaring a variable for its offset
	local groundPoint = brainrot:FindFirstChild("GroundPoint") -- trying to find a specific ground point part
	if groundPoint then -- if it found a ground point...
		local pivot = brainrot:GetPivot() -- using getpivot to get the model's center, which is the modern way
		yOffset = pivot.Position.Y - groundPoint.Position.Y -- calculating the offset from the model's pivot to the ground point
	else -- if it didn't find one...
		local cframe, size = brainrot:GetBoundingBox() -- getting the bounding box of the model
		local bottomY = cframe.Position.Y - (size.Y / 2) -- calculating the y position of the bottom of the bounding box
		local pivot = brainrot:GetPivot() -- using getpivot to find the model's position
		yOffset = pivot.Position.Y - bottomY -- calculating the offset from the model's pivot to the bottom of the bounding box
	end
	return yOffset -- returning the final offset
end

-- this is the main setup function for a brainrot on a plot
-- it handles everything from clearing old models to setting up the UI and starting income
function BrainrotManager:reloadBrainrotOnPlot(plot, attributes, initialCash) -- a big function to set up a brainrot on a plot
	-- checking if the brainrot holder is missing with a for loop, which is more robust than a direct FindFirstChild
	local brainrotHolder
	for k, child in ipairs(plot:GetChildren()) do
		if child.Name == "BrainrotHolder" then
			brainrotHolder = child
			break
		end
	end
	if not brainrotHolder then -- if it cant find it...
		warn("couldn't find the brainrotholder in the plot something's definitely off here") -- it'll print a warning
		return nil -- and it'll return nothing
	end

	for k, child in ipairs(brainrotHolder:GetChildren()) do -- looping through any old brainrots
		child:Destroy() -- destroying them to clean up
	end

	local brainrotTemplate = ReplicatedStorage.Assets.Brainrots:FindFirstChild(attributes.ModelName) -- finding the correct brainrot template
	if not brainrotTemplate then -- if it doesn't find it...
		warn("uh oh, failed to find the brainrot template:", attributes.ModelName) -- sends a warn about it
		return nil -- and return nothing
	end
	local newBrainrot = brainrotTemplate:Clone() -- creating a new brainrot model from the template

	for attr, value in pairs(attributes) do -- looping through all the attributes it needs to set
		newBrainrot:SetAttribute(attr, value) -- setting each attribute on the new brainrot
	end

	local rarityData -- declaring a variable for the rarity data
	for k, rData in ipairs(GameSettings.Rarities) do -- looping through all the rarity settings
		if rData.Name == attributes.Rarity then -- checking for a matching rarity name
			rarityData = rData -- saving the rarity data
			break -- and stopping the loop
		end
	end

	local mutationData -- declaring a variable for the mutation data
	if attributes.Mutation and attributes.Mutation ~= "None" then -- checking if a mutation exists
		for k, mData in ipairs(GameSettings.Mutations) do -- looping through all the mutation settings
			if mData.Name == attributes.Mutation then -- checking for a matching mutation name
				mutationData = mData -- saving the mutation data
				break -- and stopping the loop
			end
		end
	end

	if mutationData then -- if a mutation was found...
		local highlight = Instance.new("Highlight") -- creating a new highlight
		highlight.FillColor = mutationData.Color -- setting the highlight's color
		highlight.OutlineColor = Color3.new(0, 0, 0) -- setting the outline to black
		highlight.OutlineTransparency = 1 -- making the outline invisible
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded -- making sure the highlight appears correctly
		highlight.Parent = newBrainrot -- parenting the highlight to the new brainrot
	end

	local yOffset = getVerticalOffset(newBrainrot) -- getting the correct vertical offset
	local holderTopCFrame = brainrotHolder:GetPivot() * CFrame.new(0, brainrotHolder.Size.Y / 2, 0) -- calculating the top position of the holder with the new getpivot method
	local finalCFrame = holderTopCFrame * CFrame.new(0, yOffset, 0) * CFrame.Angles(0, math.rad(180), 0) -- calculating the final position and rotation
	newBrainrot:PivotTo(finalCFrame) -- setting the brainrot's position and rotation with the modern pivot method
	newBrainrot.Parent = brainrotHolder -- parenting the new brainrot to the holder

	setCollisionGroupForModel(newBrainrot, "NoCollisionWithPlayers") -- setting the collision group so players can walk through it

	local infoGui = BrainrotInfoGuiTemplate:Clone() -- cloning the info gui template
	infoGui.NameLabel.Text = attributes.ModelName -- setting the name label text
	infoGui.RarityLabel.Text = attributes.Rarity -- setting the rarity label text
	if rarityData then -- if rarity data exists...
		infoGui.RarityLabel.TextColor3 = rarityData.Color -- setting the text color
	end
	infoGui.CostLabel.Text = "$"..UIManager.format(attributes.Value) -- setting the cost text
	infoGui.CashGainPerSecond.Text = "+$"..UIManager.format(attributes.CashPerSecond).."/s" -- setting the cash per second text

	local mutationLabel = infoGui:FindFirstChild("MutationLabel") -- finding the mutation label
	if mutationLabel then -- if the label exists...
		if mutationData then -- and if there's a mutation...
			mutationLabel.Text = mutationData.Name -- setting its text
			mutationLabel.TextColor3 = mutationData.Color -- and its color
			mutationLabel.Visible = true -- making it visible
		else -- if there is no mutation...
			mutationLabel.Visible = false -- hiding the label
		end
	end
	infoGui.Parent = newBrainrot -- parenting the info gui to the brainrot, which is now the correct way to attach guis to models

	self:startIncomeGeneration(plot, newBrainrot, initialCash) -- calling the function to start making cash
	return newBrainrot -- returning the new brainrot model
end

-- a function that runs when a brainrot arrives at a player's plot
function BrainrotManager:onBrainrotArrivedAtSpawn(player, arrivingBrainrot) -- a function that runs when a brainrot arrives at a player's plot
	-- doing some quick checks to make sure the brainrot exists and the player still owns it
	if not arrivingBrainrot or not arrivingBrainrot.Parent then return end -- if the brainrot is gone, it'll stop
	if arrivingBrainrot:GetAttribute("OwnerUserId") ~= player.UserId then return end -- if the owner changed, it'll stop

	-- grabbing the tycoon manager if it hasn't already been loaded
	if not TycoonManager then -- if the tycoon manager is nil...
		TycoonManager = require(Modules:WaitForChild("TycoonManager")) -- it'll load it
	end

	-- the brainrot has arrived, so it'll tell the tycoon manager to stop expecting it
	TycoonManager:unregisterIncomingBrainrot(player) -- calling the function to unregister it

	local playerProfile = DataManager.PlayerProfiles[player] -- getting the player's data profile
	if not playerProfile then -- if no profile is found...
		arrivingBrainrot:Destroy() -- destroying the brainrot
		return -- and stopping the function
	end

	local plot = TycoonManager:findEmptyPlot(player) -- finding an empty plot for the brainrot
	if not plot then -- if there's no empty plot...
		-- if no plot, it'll give the player their cash back
		local cash = player:FindFirstChild("leaderstats") and player.leaderstats:FindFirstChild("Cash") -- using a more robust way to find the cash leaderstat
		local cost = arrivingBrainrot:GetAttribute("Value") -- getting the brainrot's value
		if cash and cost then -- if both exist...
			cash.Value = cash.Value + cost -- refunding the player
		end
		arrivingBrainrot:Destroy() -- destroying the brainrot
		return -- and stopping
	end

	-- preparing the attributes to save to the player's profile
	local attributes = { -- creating a table to store the attributes
		ModelName = arrivingBrainrot:GetAttribute("ModelName"),
		Rarity = arrivingBrainrot:GetAttribute("Rarity"),
		Mutation = arrivingBrainrot:GetAttribute("Mutation") or "None",
		Value = arrivingBrainrot:GetAttribute("Value"),
		CashPerSecond = arrivingBrainrot:GetAttribute("CashPerSecond"),
		OwnerUserId = arrivingBrainrot:GetAttribute("OwnerUserId"),
		InstanceId = arrivingBrainrot:GetAttribute("InstanceId"),
	}

	-- it has the data, so it'll delete the moving brainrot
	arrivingBrainrot:Destroy() -- removing the temporary model

	-- now it'll create the final, permanent brainrot on the plot
	local newBrainrot = self:reloadBrainrotOnPlot(plot, attributes, 0) -- calling the reload function
	if not newBrainrot then return end -- if the new one didn't get made, it'll stop

	-- saving the new brainrot data to the players profile for persistence
	local tycoonName = playerProfile.Data.ActiveTycoon -- getting the name of the active tycoon
	local plotPurchaseId = tonumber(plot.Parent.Name) -- getting the plot's id

	-- finding the plots index to save it correctly in the data table
	local plotIndex -- declaring a variable for the index
	local plotsInPurchase = plot.Parent:GetChildren() -- getting all the plots
	for i = 1, #plotsInPurchase do -- looping from 1 to the number of plots
		if plotsInPurchase[i] == plot then -- checking for a match
			plotIndex = i -- saving the index
			break -- stopping the loop
		end
	end

	if not plotIndex then -- if it can't find an index...
		warn("brainrotmanager: couldn't figure out the plot index for saving yikes") -- it'll warn about it
		return -- and stop
	end

	-- making sure the data tables exist
	if not playerProfile.Data.OwnedBrainrots then -- if the main table is missing...
		playerProfile.Data.OwnedBrainrots = {} -- it'll create it
	end
	if not playerProfile.Data.OwnedBrainrots[tycoonName] then -- if the specific tycoon's table is missing...
		playerProfile.Data.OwnedBrainrots[tycoonName] = {} -- it'll create it
	end

	-- inserting the new brainrot data
	table.insert(playerProfile.Data.OwnedBrainrots[tycoonName], { -- adding a new entry to the table
		InstanceId = attributes.InstanceId,
		PlotPurchaseId = plotPurchaseId,
		PlotIndex = plotIndex,
		ModelName = attributes.ModelName,
		Rarity = attributes.Rarity,
		Mutation = attributes.Mutation
	})

	-- adding it to their "discovered" list
	local discoveryKey = attributes.Rarity .. "_" .. attributes.ModelName .. "_" .. attributes.Mutation -- creating a unique key
	DataManager:AddDiscoveredBrainrot(player, discoveryKey) -- calling the function to add the key
end

-- public functions for other modules to use --

--- for the "brainrotmanager:startinitialpath"
-- this gets a brainrot moving along its initial path, usually to an escape point
function BrainrotManager:startInitialPath(brainrot) -- a function to start a brainrot's movement
	if brainrot:GetPivot() then -- checking for the model's pivot, which is the modern way to get a model's center
		-- this loop will unanchor every part in the model
		for k, part in ipairs(brainrot:GetDescendants()) do -- looping through all parts of the model
			if part:IsA("BasePart") then -- checking if it's a part
				part.Anchored = false -- unanchoring it
			end
		end
		-- this second loop will give the server network ownership after the parts are unanchored
		for k, part in ipairs(brainrot:GetDescendants()) do
			if part:IsA("BasePart") then
				part:SetNetworkOwner(nil) -- giving the server control of its physics
			end
		end
	end
	-- putting it in the "brainrot" collision group so the stealing system can interact with it
	setCollisionGroupForModel(brainrot, "Brainrot") -- setting the collision group
	PathfindingManager:moveAlongInitialPath(brainrot) -- starting the pathfinding
end

-- this handles a player collecting cash from a button
-- it checks if they're the owner, gives them the cash, and resets the buttons display
function BrainrotManager:CollectFromButton(player, collectButton, isSilent) -- a function to collect cash from a button
	if not player or not collectButton or not collectButton.Parent then return end -- basic safety check

	-- checking if there's actually any cash to collect
	local accumulatedCash = collectButton:FindFirstChild("AccumulatedCash") -- finding the value object with the cash
	if not accumulatedCash or accumulatedCash.Value <= 0 then -- if it doesn't exist or is 0...
		return -- stopping
	end

	-- a simple debounce to prevent click-spam
	if collectDebounce[collectButton] then return end -- checking if the button is on cooldown
	collectDebounce[collectButton] = true -- setting the cooldown

	-- making sure the player actually owns the tycoon
	local tycoon = getTycoonFromDescendant(collectButton) -- finding the tycoon from the button
	if not tycoon then -- if it can't find it...
		warn("collectfrombutton failed: couldn't find the tycoon from the button") -- it'll send a warn about it
		collectDebounce[collectButton] = nil -- resetting the debounce
		return -- and stopping
	end

	local ownerValue = tycoon:FindFirstChild("Owner") -- finding the owner's value
	if not ownerValue or ownerValue.Value ~= player then -- checking if the player is the owner
		collectDebounce[collectButton] = nil -- resetting the debounce
		return -- and stopping
	end

	-- if it's not a silent collection, it'll play a sound and an animation
	if not isSilent then -- if it's not silent...
		AnimateUIEvent:FireClient(player, collectButton, "Bounce") -- animating the button on the client
		SoundManager.playSound("SellAndCollect", {Volume = 2, PlayFor = player }) -- playing the sound
	end

	-- grabbing the player's cash leaderstat
	local leaderstats = player:FindFirstChild("leaderstats") -- finding the leaderstats folder
	local cash = leaderstats and leaderstats:FindFirstChild("Cash") -- finding the cash value
	if not cash then -- if it can't find the cash...
		collectDebounce[collectButton] = nil -- resetting the debounce
		return -- and stopping
	end

	local amountToGive = math.floor(accumulatedCash.Value) -- rounding the cash down to an integer

	-- adding the cash to the player and zeroing out the accumulated value
	cash.Value += amountToGive -- adding the cash
	accumulatedCash.Value = 0 -- resetting the accumulated cash to 0

	-- updating the gui to reflect the new `$0` value
	local collectGui = collectButton:FindFirstChildOfClass("BillboardGui") -- finding the gui
	if collectGui then -- if it exists...
		local amountLabel = collectGui:FindFirstChild("Amount") -- finding the amount label
		if amountLabel and amountLabel:IsA("TextLabel") then -- if it's a valid label...
			amountLabel.Text = "$0" -- setting the text
		end

		local offlineAmountLabel = collectGui:FindFirstChild("OfflineAmount") -- finding the offline cash label
		if offlineAmountLabel and offlineAmountLabel:IsA("TextLabel") then -- if it's a valid label...
			offlineAmountLabel.Visible = false -- hiding it
		end
	end

	-- waiting a little bit before allowing another collection
	task.wait(0.1) -- waiting for a short amount of time
	collectDebounce[collectButton] = nil -- resetting the debounce so the button can be pressed again
end

--- next is the big one for selling a brainrot
-- it removes the brainrot, stops its cash flow, and gives the player their money
function BrainrotManager:sellBrainrot(player, brainrot) -- a function to sell a brainrot
	if not brainrot or not brainrot.Parent then return end -- a quick safety check
	local playerProfile = DataManager.PlayerProfiles[player] -- getting the player's profile
	if not playerProfile then return end -- if there's no profile, it'll stop

	-- checking that the player actually owns the tycoon
	local tycoon = getTycoonFromDescendant(brainrot) -- finding the tycoon
	if not tycoon then return end -- if it can't be found, it'll stop

	local ownerValue = tycoon:FindFirstChild("Owner") -- getting the owner's value
	if not ownerValue or ownerValue.Value ~= player then return end -- checking if the player is the owner

	-- finding the plot the brainrot is on by walking up the hierarchy
	local plot = brainrot.Parent -- starting at the parent
	while plot and not (plot.Name:find("Slot") or plot.Name:match("%d+")) do -- looping up until it finds a plot
		plot = plot.Parent -- moving up one parent
	end
	if not plot then return end -- if a plot can't be found, it'll stop

	local plotPurchaseId = tonumber(plot.Parent.Name) -- getting the purchase id
	local plotIndex -- declaring a variable for the plot index
	local plotChildren = plot.Parent:GetChildren() -- getting the children of the plot's parent
	for i = 1, #plotChildren do -- looping through the children
		if plotChildren[i] == plot then -- checking for a match
			plotIndex = i -- saving the index
			break -- stopping the loop
		end
	end
	if not plotIndex then return end -- if no index is found, it'll stop

	-- killing the income generation loop so it doesn't keep running
	self:stopIncomeGeneration(plot) -- calling the stop function

	-- hiding the collect buttons ui, since there's nothing left to collect
	local collectButton
	for k, child in ipairs(plot:GetChildren()) do -- iterating through the plots children to find the collect button
		if child.Name == "CollectButton" or child.Name == "Touch" then
			collectButton = child
			break
		end
	end
	if collectButton then -- if it exists...
		local accumulatedCash = collectButton:FindFirstChild("AccumulatedCash") -- finding the accumulated cash value
		if accumulatedCash then -- if it exists...
			accumulatedCash.Value = 0 -- resetting it to 0
		end
		local collectGui = collectButton:FindFirstChildOfClass("BillboardGui") -- finding the gui
		if collectGui then -- if the gui exists...
			collectGui.Enabled = false -- disabling it
			local amountLabel = collectGui:FindFirstChild("Amount") -- finding the amount label
			if amountLabel then amountLabel.Text = "" end -- clearing the text
			local offlineAmountLabel = collectGui:FindFirstChild("OfflineAmount") -- finding the offline cash label
			if offlineAmountLabel then offlineAmountLabel.Text = "" end -- clearing the text
			local collectLabel = collectGui:FindFirstChild("Collect") -- finding the collect label
			if collectLabel then collectLabel.Text = "" end -- clearing the text
		end
	end

	-- removing the brainrot entry from the player's saved data
	local tycoonName = playerProfile.Data.ActiveTycoon -- getting the tycoon name
	local ownedBrainrots = playerProfile.Data.OwnedBrainrots[tycoonName] -- getting the owned brainrots
	local brainrotDataToRemoveIndex -- declaring a variable for the index to remove
	if ownedBrainrots then -- if the table exists...
		for i = 1, #ownedBrainrots do -- looping through the table
			if ownedBrainrots[i].PlotPurchaseId == plotPurchaseId and ownedBrainrots[i].PlotIndex == plotIndex then -- checking for the brainrot's data
				brainrotDataToRemoveIndex = i -- saving the index
				break -- stopping the loop
			end
		end
	end
	if brainrotDataToRemoveIndex then -- if an index was found...
		table.remove(ownedBrainrots, brainrotDataToRemoveIndex) -- removing the data
	end

	-- getting the sell price from the data table and giving the player their money
	local modelName = brainrot:GetAttribute("ModelName") -- getting the model name
	local rarity = brainrot:GetAttribute("Rarity") -- getting the rarity
	local sellPrice = 0 -- starting with a sell price of 0
	local modelList = BrainrotModels[rarity] -- getting the list of models for that rarity
	if modelList then -- if the list exists...
		for i = 1, #modelList do -- looping through the list
			if modelList[i].ModelName == modelName then -- checking for a matching model name
				sellPrice = modelList[i].SellPrice or 0 -- getting the sell price
				break -- and stopping
			end
		end
	end
	local leaderstats = player:FindFirstChild("leaderstats") -- finding the leaderstats folder
	local cash = leaderstats and leaderstats:FindFirstChild("Cash") -- finding the cash
	if cash then -- if cash exists...
		cash.Value = cash.Value + sellPrice -- adding the sell price to the player's cash
	end

	-- deleting the brainrot from the game world
	brainrot:Destroy() -- removing the model
	SoundManager.playSound("SellAndCollect", { PlayFor = player}) -- playing the sound
end

--- for 'brainrotmanager:stopincomegeneration'
-- this is a simple utility to stop the cash-generating loop for a specific plot
function BrainrotManager:stopIncomeGeneration(plot) -- a function to stop the income
	if cashCollectors[plot] then -- if there is a loop running for this plot...
		task.cancel(cashCollectors[plot]) -- stopping it
		cashCollectors[plot] = nil -- and clearing the reference
	end
end

--- "brainrotmanager:startincomegeneration"
-- this function sets up and runs the cash generation loop
-- its called whenever a brainrot is placed on a plot
function BrainrotManager:startIncomeGeneration(plot, brainrot, initialAmount) -- a function to start the income generation
	-- stopping any old loops that might be running
	self:stopIncomeGeneration(plot) -- calling the function to stop it

	-- finding the brainrot holder, avoiding a recursive FindFirstChild, for efficiency
	local holder
	for k, child in ipairs(plot:GetChildren()) do
		if child.Name == "BrainrotHolder" then
			holder = child
			break
		end
	end
	-- finding the collect button, avoiding a recursive FindFirstChild
	local collectButton
	for k, child in ipairs(plot:GetChildren()) do
		if child.Name == "CollectButton" or child.Name == "Touch" then
			collectButton = child
			break
		end
	end

	if not holder or not collectButton then -- if either is missing...
		warn("brainrotmanager: startincomegeneration failed for plot '" .. plot:GetFullName() .. "' - missing holder or collect button") -- warning about it
		return -- and stopping
	end

	-- cleaning up old connections and values from a previous brainrot
	if collectButtonConnections[collectButton] then -- if there was a previous connection...
		collectButtonConnections[collectButton]:Disconnect() -- disconnecting it
		collectButtonConnections[collectButton] = nil -- and clearing the reference
	end
	local oldCash = collectButton:FindFirstChild("AccumulatedCash") -- finding any old cash value
	if oldCash then -- if it exists...
		oldCash:Destroy() -- destroying it
	end
	-- getting rid of any old proximity prompts
	for k, child in ipairs(brainrot:GetDescendants()) do -- looping through all descendants
		if child:IsA("ProximityPrompt") then -- checking if it's a proximity prompt
			child:Destroy() -- and destroying it
		end
	end

	-- locking the brainrot in place and making it non-collidable for stability
	for k, part in ipairs(brainrot:GetDescendants()) do -- looping through all parts
		if part:IsA("BasePart") then -- if it's a part...
			part.Massless = false -- making it have mass
			part.CanCollide = false -- and disabling collisions
			part.Anchored = true -- and anchoring it in place
		end
	end

	local infoGui = nil -- declaring a variable for the info gui
	for k, gui in ipairs(brainrot:GetDescendants()) do -- looping through descendants to find the gui
		if gui:IsA("BillboardGui") then
			infoGui = gui
			break
		end
	end
	if infoGui then -- if it exists...
		local costLabel = infoGui:FindFirstChild("CostLabel") -- finding the cost label
		if costLabel then -- if it exists...
			costLabel.Visible = true -- making it visible
		end
	end

	-- calculating the final cash per second, including any player buffs
	local cashPerSecond = brainrot:GetAttribute("CashPerSecond") or 1 -- getting the base cash per second
	local tycoon = getTycoonFromDescendant(plot) -- finding the tycoon
	local owner = tycoon and tycoon:FindFirstChild("Owner") and tycoon.Owner.Value -- finding the owner
	if not owner then return end -- if no owner, stop
	local totalMultiplier = BuffManager:getTotalMultiplier(owner) -- getting the total buff multiplier
	local finalCashPerSecond = cashPerSecond * totalMultiplier -- calculating the final cash per second

	-- creating a "numbervalue" to hold the cash until the player collects it
	local accumulatedCash = Instance.new("NumberValue") -- creating a new number value
	accumulatedCash.Name = "AccumulatedCash" -- naming it
	accumulatedCash.Value = initialAmount or 0 -- setting the initial value
	accumulatedCash.Parent = collectButton -- parenting it to the collect button

	local collectGui = collectButton:FindFirstChildOfClass("BillboardGui") -- finding the gui
	if collectGui then -- if it exists...
		collectButton.Transparency = 0 -- making the button visible
		collectGui.Enabled = true -- enabling the gui
		local amountLabel = collectGui:FindFirstChild("Amount") -- finding the amount label
		local offlineAmountLabel = collectGui:FindFirstChild("OfflineAmount") -- finding the offline amount label
		local collectLabel = collectGui:FindFirstChild("Collect") -- finding the collect label

		if collectLabel then -- if it exists...
			collectLabel.Text = "Collect" -- setting the text
		end

		if offlineAmountLabel and initialAmount and initialAmount > 0 then -- checking for offline cash
			offlineAmountLabel.Text = "Offline Cash: $" .. UIManager.format(initialAmount) -- setting the text
			offlineAmountLabel.Visible = true -- and making it visible
		elseif offlineAmountLabel then -- if not...
			offlineAmountLabel.Visible = false -- hiding it
		end

		if amountLabel then -- if the amount label exists...
			amountLabel.Text = "$0" -- setting its text
		end
	end

	-- setting up the "touched" event for the button to trigger collection
	local connection = collectButton.Touched:Connect(function(hit) -- connecting to the touched event
		local player = Players:GetPlayerFromCharacter(hit.Parent) -- getting the player who touched it
		if player then -- if a player was found...
			-- this function handles cash collection and has a debounce to prevent spamming
			self:CollectFromButton(player, collectButton, false) -- calling the collect function as a method
		end
	end)
	collectButtonConnections[collectButton] = connection -- saving the connection

	-- creating a proximity prompt for selling/stealing
	local prompt = BrainrotProximityPromptTemplate:Clone() -- cloning the prompt template
	prompt.Name = "BrainrotInteractionPrompt" -- naming the prompt
	prompt.ObjectText = "Brainrot" -- setting the object text
	prompt.Parent = brainrot -- parenting it to the model itself, as recommended

	local modelName = brainrot:GetAttribute("ModelName") -- getting the model name
	prompt.Triggered:Connect(function(triggeringPlayer) -- connecting to the prompt trigger
		if triggeringPlayer == owner then -- if the player is the owner...
			self:sellBrainrot(triggeringPlayer, brainrot) -- they can sell it
		else -- otherwise...
			if modelName then -- if the model name exists...
				-- this plays the brainrots sound if they're not the owner
				SoundManager.playSound(modelName, { PlayFor = triggeringPlayer }) -- playing a sound for them
			end
			-- this triggers the stealing system
			StealingSystem:initiateSteal(triggeringPlayer, brainrot) -- and letting them try to steal it
		end
	end)

	-- this is the main income loop it runs every second, adding cash to the `accumulatedcash` value
	local incomeCoroutine = task.spawn(function() -- creating a new thread
		while brainrot.Parent do -- looping as long as the brainrot exists
			task.wait(1) -- waiting for one second
			accumulatedCash.Value += finalCashPerSecond -- adding the cash
			if collectGui then -- if the gui exists...
				local amountLabel = collectGui:FindFirstChild("Amount") -- finding the amount label
				if amountLabel and amountLabel:IsA("TextLabel") then -- if it's a valid label...
					amountLabel.Text = "$" .. UIManager.format(accumulatedCash.Value) -- updating the text
				end
			end
		end
		-- cleaning up the reference when the brainrot is destroyed
		cashCollectors[plot] = nil -- clearing the reference
	end)
	cashCollectors[plot] = incomeCoroutine -- saving the thread reference
end

-- this is function for when a stolen brainrot is returned to its rightful owner
function BrainrotManager:returnStolenBrainrot(transparentBrainrot) -- a function to return a stolen brainrot to its owner
	if not transparentBrainrot or not transparentBrainrot.Parent then return end -- a safety check

	local plot = transparentBrainrot.Parent -- getting the parent of the brainrot
	while plot and not (plot.Name:find("Slot") or plot.Name:match("%d+")) do -- looping up to find the plot
		plot = plot.Parent -- moving up one parent
	end
	if not plot then return end -- if a plot can't be found, it'll stop

	local attributes = { -- a table to hold the brainrot's attributes
		ModelName = transparentBrainrot:GetAttribute("ModelName"),
		Rarity = transparentBrainrot:GetAttribute("Rarity"),
		Mutation = transparentBrainrot:GetAttribute("Mutation") or "None",
		Value = transparentBrainrot:GetAttribute("Value"),
		CashPerSecond = transparentBrainrot:GetAttribute("CashPerSecond"),
		OwnerUserId = transparentBrainrot:GetAttribute("OwnerUserId"),
		InstanceId = transparentBrainrot:GetAttribute("InstanceId"),
	}

	local accumulatedCashValue = 0 -- a variable to hold the cash
	-- finding the collect button without recursive findfirstchild for efficiency
	local collectButton
	for k, child in ipairs(plot:GetChildren()) do
		if child.Name == "CollectButton" or child.Name == "Touch" then
			collectButton = child
			break
		end
	end
	if collectButton then -- if it exists...
		local accumulatedCash = collectButton:FindFirstChild("AccumulatedCash") -- finding the cash value
		if accumulatedCash then -- if it exists...
			accumulatedCashValue = accumulatedCash.Value -- saving the value
		end
	end

	self:reloadBrainrotOnPlot(plot, attributes, accumulatedCashValue) -- calling the reload function to put the brainrot back
end

--- "brainrotmanager:purchasebrainrot"
-- this function handles a player purchasing an escaped brainrot from the map
-- it checks if they can afford it and have a plot, handles the transaction,
-- and sends the brainrot on its journey home
function BrainrotManager:purchaseBrainrot(player, brainrot) -- a function for a player to buy a brainrot
	if not TycoonManager then TycoonManager = require(Modules:WaitForChild("TycoonManager")) end -- loading the tycoon manager if needed
	if player.Character:GetAttribute("CarryingBrainrot") then return false end -- checking if they are already carrying one
	local currentOwnerId = brainrot:GetAttribute("OwnerUserId") -- getting the current owner
	if currentOwnerId and currentOwnerId == player.UserId then return false end -- checking if they are trying to buy their own

	local playerProfile = DataManager.PlayerProfiles[player] -- getting the player's profile
	local cash = player:FindFirstChild("leaderstats") and player.leaderstats:FindFirstChild("Cash") -- a more robust way to find the cash
	if not playerProfile or not cash then return false end -- if anything is missing, stop

	local cost = brainrot:GetAttribute("Value") -- getting the cost
	if cash.Value < cost then -- if they can't afford it...
		SendNotificationEvent:FireClient(player, "Not enough cash to purchase") -- sending a notification
		PlaySoundEvent:FireClient(player, "Decline") -- and playing a sound
		return false -- and stopping
	end

	if not TycoonManager:hasEmptyPlot(player) then -- checking if they have an empty plot
		SendNotificationEvent:FireClient(player, "Not enough space to hold brainrot") -- sending a notification
		PlaySoundEvent:FireClient(player, "Decline") -- and playing a sound
		return false -- and stopping
	end

	local ownerTycoon = TycoonManager:getTycoon(player) -- getting the player's tycoon
	if not ownerTycoon then return false end -- if it can't be found, stopping

	stopAndResetBrainrot(brainrot) -- stopping the brainrot's movement
	setCollisionGroupForModel(brainrot, "Brainrot") -- setting its collision group

	cash.Value -= cost -- taking the cash

	local modelName = brainrot:GetAttribute("ModelName") -- getting the model name
	if modelName then -- if it exists...
		SoundManager.playSound(modelName, { PlayAt = brainrot:GetPivot().Position }) -- playing the sound using the model's pivot
	end

	TycoonManager:registerIncomingBrainrot(player) -- registering that a brainrot is on its way

	if currentOwnerId then -- if it had a previous owner...
		local previousOwner = Players:GetPlayerByUserId(currentOwnerId) -- finding the previous owner
		if previousOwner then -- if they're in the game...
			local refund = brainrot:GetAttribute("Value") -- getting the refund amount
			local prevPlayerProfile = DataManager.PlayerProfiles[previousOwner] -- getting their profile
			if prevPlayerProfile then -- if it exists...
				prevPlayerProfile.Data.Cash = prevPlayerProfile.Data.Cash + refund -- adding the refund
			end
			TycoonManager:unregisterIncomingBrainrot(previousOwner) -- and unregistering the incoming brainrot
		end
	end

	brainrot:SetAttribute("OwnerUserId", player.UserId) -- setting the new owner

	-- finding the old prompt and destroying it, using a more efficient loop
	local prompt = nil
	for k, child in ipairs(brainrot:GetDescendants()) do
		if child:IsA("ProximityPrompt") then
			prompt = child
			break
		end
	end
	if prompt then -- if it exists...
		prompt:Destroy() -- destroying it
	end
	local stealPrompt = BrainrotProximityPromptTemplate:Clone() -- cloning a new prompt
	stealPrompt.ActionText = "Purchase" -- setting the text
	stealPrompt.ObjectText = "for $" .. tostring(cost) -- setting the cost text
	stealPrompt.Parent = brainrot -- parenting it to the model
	stealPrompt.Triggered:Connect(function(stealingPlayer) -- connecting to the triggered event
		self:purchaseBrainrot(stealingPlayer, brainrot) -- calling the purchase function
	end)

	-- finding the spawn point without a recursive findfirstchild
	local spawnPointRef = nil
	for k, child in ipairs(ownerTycoon:GetChildren()) do
		if child.Name == "SpawnPointRef" then
			spawnPointRef = child
			break
		end
	end
	local mainSpawnPoint = spawnPointRef and spawnPointRef.Value -- getting the actual spawn point
	if not mainSpawnPoint then -- if it can't be found...
		warn("couldn't find the main spawn point for the tycoon aborting purchase") -- warning about it
		cash.Value += cost -- refunding the player
		TycoonManager:unregisterIncomingBrainrot(player) -- and unregistering the brainrot
		brainrot:Destroy() -- destroying the brainrot
		return false -- and stopping
	end

	-- unanchoring all parts for the move
	for k, part in ipairs(brainrot:GetDescendants()) do
		if part:IsA("BasePart") then
			part.Anchored = false
			part:SetNetworkOwner(nil)
		end
	end

	PathfindingManager:moveToPoint( -- starting the move
		brainrot,
		mainSpawnPoint.Position,
		GameSettings.PurchaseWalkSpeed,
		function()
			if brainrot.Parent and brainrot:GetAttribute("OwnerUserId") == player.UserId then -- checking if the brainrot still exists and is owned by the player
				self:onBrainrotArrivedAtSpawn(player, brainrot) -- calling the arrival function
			end
		end
	)
	return true -- returning true for a successful purchase
end

function BrainrotManager:init() -- our initialization function
	print("brainrotmanager loaded") -- printing a message to the console
end

return BrainrotManager -- returning the module