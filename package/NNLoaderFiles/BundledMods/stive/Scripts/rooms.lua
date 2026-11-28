local rooms = {}

local heatClasses = {
    BP_electric_heater_1_C = "heater",
    BP_lamp_1_C = "lamp",
    BP_lamp_2_C = "lamp",
    BP_lamp_3_C = "lamp",
    BP_lamp_4_C = "lamp",
    BP_lamp_5_C = "lamp",
}

local heatSounds = {
    Heater01 = "heater",
    Fire02 = "fireplace",
    Fireplace_loop = "fireplace",
}

local function valid(object)
    return object and object:IsValid()
end

local function point(vector)
    return { x = vector.X, y = vector.Y, z = vector.Z }
end

local function nearbyActors(world, className, visit)
    local worldAddress = world:GetAddress()
    for _, actor in ipairs(FindAllOf(className) or {}) do
        if valid(actor) and actor:GetWorld():GetAddress() == worldAddress then
            visit(actor)
        end
    end
end

local function coordinates(room, location)
    local x = location.x - room.center.x
    local y = location.y - room.center.y
    local z = location.z - room.center.z
    return math.abs(x * room.forward.x + y * room.forward.y + z * room.forward.z),
        math.abs(x * room.right.x + y * room.right.y + z * room.right.z),
        math.abs(x * room.up.x + y * room.up.y + z * room.up.z)
end

local function distanceFromBox(room, location)
    local x, y, z = coordinates(room, location)
    local dx = math.max(0, x - room.extent.x)
    local dy = math.max(0, y - room.extent.y)
    return dx * dx + dy * dy, math.max(0, z - room.extent.z)
end

local function sourceRoom(list, location)
    local selected, closest = nil, math.huge
    for _, room in ipairs(list) do
        local horizontal, vertical = distanceFromBox(room, location)
        if horizontal <= 115 ^ 2 and vertical <= 105 then
            local distance = horizontal + vertical ^ 2
            if distance < closest or (distance == closest and room.size < selected.size) then
                selected, closest = room, distance
            end
        end
    end
    return selected
end

function rooms.scan(world, previousDoors)
    local list = {}
    nearbyActors(world, "BP_Inside_C", function(actor)
        local box = actor.Box
        if not valid(box) then return end
        local extent = point(box:GetScaledBoxExtent())
        list[#list + 1] = {
            id = actor:GetFullName(),
            box = box,
            center = point(box:K2_GetComponentLocation()),
            forward = point(box:GetForwardVector()),
            right = point(box:GetRightVector()),
            up = point(box:GetUpVector()),
            extent = extent,
            size = extent.x * extent.y * extent.z,
            doors = {},
            sources = {},
        }
    end)
    table.sort(list, function(a, b) return a.size < b.size end)
    if #list == 0 then return list, {} end

    local doors = {}
    nearbyActors(world, "BP_Door_Base_C", function(actor)
        local id = actor:GetFullName()
        local door = previousDoors[id] or { location = point(actor:K2_GetActorLocation()) }
        door.actor = actor
        doors[id] = door
    end)
    for id, door in pairs(previousDoors) do
        if not doors[id] then
            -- Keep the doorway's location when the leaf actor disappears mid-round.
            door.actor = nil
            doors[id] = door
        end
    end
    for _, door in pairs(doors) do
        for _, room in ipairs(list) do
            local horizontal, vertical = distanceFromBox(room, door.location)
            if horizontal <= 180 ^ 2 and vertical <= 100 then
                room.doors[#room.doors + 1] = door
            end
        end
    end

    local function addSource(actor, kind, light)
        local room = sourceRoom(list, point(actor:K2_GetActorLocation()))
        if room then
            room.sources[#room.sources + 1] = { kind = kind, light = light }
        end
    end
    for className, kind in pairs(heatClasses) do
        nearbyActors(world, className, function(actor)
            local light = actor.PointLight
            if kind == "heater" or valid(light) then addSource(actor, kind, light) end
        end)
    end
    nearbyActors(world, "AmbientSound", function(actor)
        local audio = actor.AudioComponent
        if not valid(audio) or not valid(audio.Sound) or not audio.bAutoActivate then return end
        local kind = heatSounds[audio.Sound:GetFName():ToString()]
        if kind then addSource(actor, kind) end
    end)
    return list, doors
end

function rooms.sampleDoors(doors, time, grace)
    for _, door in pairs(doors) do
        local actor = door.actor
        if not valid(actor) then
            door.state = "missing"
        elseif actor.Broken == true or actor.GlassBroken == true then
            door.state = "broken"
        elseif actor:GetActorEnableCollision() == false then
            -- Destroying a door disables collision before Unreal collects its actor.
            door.state = "missing"
        elseif actor.DoorOpen == true then
            door.openedAt = door.openedAt or time
            door.state = time - door.openedAt >= grace and "open" or "recently-open"
        else
            door.openedAt = nil
            door.state = "closed"
        end
    end
end

function rooms.current(list, pawn)
    local location = point(pawn:K2_GetActorLocation())
    for _, room in ipairs(list) do
        local horizontal, vertical = distanceFromBox(room, location)
        if horizontal <= 60 ^ 2 and vertical <= 105 and valid(room.box)
            and room.box:IsOverlappingActor(pawn) then
            return room
        end
    end
end

function rooms.rate(room, config)
    -- A draft uses the outdoor rate calculated for the current player and weather.
    if #room.doors == 0 then return nil, "no-door" end
    for _, door in ipairs(room.doors) do
        if door.state == "missing" or door.state == "broken" or door.state == "open" then
            return nil, door.state
        end
    end

    local heat, sourceKind = 0, nil
    local rates = { lamp = config.LampRate, heater = config.HeaterRate, fireplace = config.FireplaceRate }
    for _, source in ipairs(room.sources) do
        local light = source.light
        local active = not light or (valid(light) and light.bVisible == true and light.Intensity > 0)
        if active and rates[source.kind] > heat then
            heat, sourceKind = rates[source.kind], source.kind
        end
    end
    if not sourceKind then return config.UnheatedRate, "unheated" end
    return -heat, sourceKind
end

return rooms
