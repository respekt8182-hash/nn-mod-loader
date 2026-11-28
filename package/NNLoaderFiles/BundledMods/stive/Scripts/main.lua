local UE = require("UEHelpers")
local config = require("config")
local rooms = require("rooms")

local character = "/Game/FirstPerson/Blueprints/BP_FirstPersonCharacter.BP_FirstPersonCharacter_C"
local blizzardLibrary = "/Script/NuclearNightmare.Default__NNBlizzardTemperatureLibrary"
local difficultyDivisors = { [0] = 1, 1.5, 2, 4 }
local soloMaps = {
    LowIsland = "/Game/Maps/Gameplay",
    SmallIsland = "/Game/Maps/SmallLoweIsland/SmallMap",
    Forest = "/Game/Maps/ForestMap/ForestMap",
    Crevasse = "/Game/Maps/CravasseMapV2/CravasseMap",
}
local state = {}
local tickHooked = false
local lastError
local soloRequested

local function valid(object)
    return object and object:IsValid()
end

local function log(message)
    print("[NN Door Draft] " .. message .. "\n")
end

local function hasPerk(pawn, id)
    local result = {}
    pawn:HasPerk(id, result)
    return result.HasPerk == true
end

local function outdoorCoolingRate(pawn, gameState)
    -- The character Blueprint samples the world weather in Celsius.
    local weather = pawn.Weather
    local sample = {}
    if valid(weather) then
        weather["Get Current Temperature"](weather, 0, { X = 0, Y = 0, Z = 0 }, 0, sample)
    end
    local celsius = type(sample.Output) == "number" and sample.Output or 0
    local fraction = math.min(1, math.max(0, (celsius + 23) / 29))
    local seconds = (hasPerk(pawn, 17) or hasPerk(pawn, 9)) and (210 + 300 * fraction) or (310 + 290 * fraction)
    local difficulty = valid(gameState) and gameState.Diffculty
    local divisor = (difficultyDivisors[difficulty] or 1) * (hasPerk(pawn, 16) and 4 or 1)
    return 1 / (seconds * divisor)
end

local function outdoorCoolingStep(pawn, delta)
    local step = state.rate * delta
    local blizzard = state.blizzard
    if not valid(blizzard) then return step end

    -- Let the game's blizzard calculation see outdoor exposure just for this call.
    local sheltered = pawn.InsideEnoughToStopFreezing
    pawn.IsInInside = false
    pawn.InsideEnoughToStopFreezing = false
    local ok, adjusted = pcall(function() return blizzard:CalculateBlizzardColdDelta(pawn, step) end)
    pawn.InsideEnoughToStopFreezing = sheltered
    pawn.IsInInside = true
    return ok and type(adjusted) == "number" and adjusted or step
end

local function canFreeze(pawn)
    return pawn.CanTakeTemperature == true and pawn.Health > 0 and pawn.Infected ~= true
        and pawn["IsMimic?"] ~= true and pawn.IsInVehicle ~= true
end

local function startSolo(world, controller)
    local system = UE.GetKismetSystemLibrary()
    if not valid(world) or not valid(controller) or not system:IsStandalone(world)
        or world:GetFName():ToString() ~= "NewMainMenu" then return end
    log("Starting solo on " .. (soloMaps[config.SoloMap] and config.SoloMap or "LowIsland"))
    system:ExecuteConsoleCommand(world, "open " .. (soloMaps[config.SoloMap] or soloMaps.LowIsland), controller)
end

local function onCharacterTick(context, deltaSeconds)
    if not state.rate then return end
    local pawn = context:get()
    if pawn:GetAddress() ~= state.pawnAddress then return end
    if not canFreeze(pawn) or not pawn.IsInInside then
        state.cold = nil
        return
    end

    local delta = deltaSeconds:get()
    local measured = pawn.Temperature
    if delta <= 0 or type(measured) ~= "number" then return end

    -- Vanilla writes to this meter during the Blueprint tick. Start at the previous
    -- reading when the change fits its per-frame recovery. Keep larger changes.
    local cold = state.cold
    if not cold or math.abs(measured - cold) > delta + 0.02 then cold = measured end
    local step = state.outdoor and outdoorCoolingStep(pawn, delta) or state.rate * delta
    cold = math.min(1, math.max(0, cold + step))
    pawn.Temperature = cold
    state.cold = cold

    -- The game skips its frostbite damage check when this shelter flag is set.
    if pawn.InsideEnoughToStopFreezing == true and state.rate > 0 and cold >= 1 then
        state.fullSeconds = (state.fullSeconds or 0) + delta
        state.nextDamageAt = state.nextDamageAt or (state.delayedFrostbite and 60 or 1)
        if state.fullSeconds >= state.nextDamageAt then
            state.nextDamageAt = state.fullSeconds + 1
            pawn:CallFrostbiteDamageEvent(state.delayedFrostbite and 2 or 1)
        end
    else
        state.fullSeconds = nil
        state.nextDamageAt = nil
    end
end

local function bindCharacter()
    if tickHooked then return end
    RegisterHook(character .. ":ReceiveTick", onCharacterTick)
    for _, event in ipairs({ "UpdateTemp", "UpdateTempServer", "RPCUpdateTemperature", "UpdateVaccineTemp" }) do
        RegisterHook(character .. ":" .. event, function(context)
            if context:get():GetAddress() == state.pawnAddress then state.cold = nil end
        end)
    end
    tickHooked = true
end

local function setRoom(room, rate, reason, outdoor)
    local roomId = room and room.id or nil
    if roomId ~= state.roomId then state.cold = nil end
    if roomId ~= state.roomId or reason ~= state.reason then
        state.fullSeconds = nil
        state.nextDamageAt = nil
        if config.LogRoomChanges then
            log(string.format("%s | %s | rate=%+.6f", roomId or "outdoors", reason or "vanilla", rate or 0))
        end
    end
    state.roomId, state.rate, state.reason, state.outdoor = roomId, rate, reason, outdoor
end

local function update()
    local world = UE.GetWorld()
    local system = UE.GetKismetSystemLibrary()
    if not valid(world) or not system:IsStandalone(world) then
        state = {}
        return
    end
    local gameplay = UE.GetGameplayStatics()
    local controller = gameplay:GetPlayerController(world, 0)
    if world:GetFName():ToString() == "NewMainMenu" then
        if soloRequested == nil then
            local command = system:GetCommandLine():ToString()
            soloRequested = (" " .. command .. " "):find("%s%-NNDoorDraftSolo%s") ~= nil
        end
        if soloRequested and valid(controller) then
            soloRequested = false
            startSolo(world, controller)
        end
        return
    end
    local pawn = valid(controller) and controller:K2_GetPawn() or nil
    if not valid(pawn) or not pawn:IsA(character) then
        setRoom()
        return
    end

    local worldAddress, pawnAddress = world:GetAddress(), pawn:GetAddress()
    if state.worldAddress ~= worldAddress then
        state = { worldAddress = worldAddress, doors = {} }
    end
    if state.pawnAddress ~= pawnAddress then
        setRoom()
        state.pawnAddress = pawnAddress
    end

    local now = gameplay:GetTimeSeconds(world)
    if not state.scanAt or now >= state.scanAt then
        state.rooms, state.doors = rooms.scan(world, state.doors)
        state.scanAt = now + 10
    end
    rooms.sampleDoors(state.doors, now, config.OpenDoorSeconds)
    if not canFreeze(pawn) or not pawn.IsInInside then
        setRoom()
        return
    end

    local room = rooms.current(state.rooms, pawn)
    if not room or hasPerk(pawn, 14) then
        setRoom()
        return
    end
    bindCharacter()
    local rate, reason = rooms.rate(room, config)
    local outdoor = rate == nil
    if outdoor then
        rate = outdoorCoolingRate(pawn, gameplay:GetGameState(world))
        if not valid(state.blizzard) then state.blizzard = StaticFindObject(blizzardLibrary) end
    end
    state.delayedFrostbite = rate > 0 and pawn.InsideEnoughToStopFreezing == true and hasPerk(pawn, 10)
    setRoom(room, rate, reason, outdoor)
end

RegisterLoadMapPreHook(function()
    state = {}
end)

NNMod.onDisable(function()
    state = {}
end)

RegisterKeyBind(Key.F9, function()
    ExecuteInGameThread(function()
        local world = UE.GetWorld()
        if valid(world) then startSolo(world, UE.GetGameplayStatics():GetPlayerController(world, 0)) end
    end)
end)

LoopInGameThreadWithDelay(350, function()
    local ok, err = pcall(update)
    if not ok then
        setRoom()
        if err ~= lastError then log(tostring(err)) end
        lastError = err
    else
        lastError = nil
    end
    return false
end)

log("1.1.0 loaded")
