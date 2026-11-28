local UE = require("UEHelpers")
local loader = require("loader")
local UI = require("panel")
local updates = require("updates")

local function log(message)
    print("[NN Mod Loader] " .. tostring(message) .. "\n")
end

local catalog = loader.discover(log)
local checks = updates.new(catalog.root, loader.version)
local state = { page = 1, version = loader.version, selected = 0 }
local session = loader.session(catalog)
local view, offered
local handlers = {}

local function mainMenu(world)
    return world and world:IsValid() and world:GetFName():ToString() == "NewMainMenu"
        and UE.GetKismetSystemLibrary():IsStandalone(world)
end

local function render()
    if not UI.visible(view) then return end
    state.manage = mainMenu(view.world)
    UI.render(view, catalog, session, state, handlers)
end

function handlers.close()
    if not view then return end
    UI.close(view)
    view = nil
    log("F6 panel closed")
end

local function open(world)
    if not world or not world:IsValid() then return end
    handlers.close()
    state.page, state.selected, state.detail, state.notice = 1, 0, nil, nil
    session = loader.session(catalog)
    local gear = catalog.root .. "/../NuclearNightmare/Binaries/Win64/ue4ss/Mods/NNModLoader/gear.png"
    view = UI.open(world, gear)
    render()
    log("F6 panel opened in " .. world:GetFullName() .. "; host=" .. (session.match or "none"))
end

function handlers.turn(direction)
    if not UI.visible(view) then return end
    state.page, state.detail, state.selected = state.page + direction, nil, 0
    render()
end

function handlers.details(row)
    state.detail = state.detail ~= row.id and row.id or nil
    log(row.id .. ": details " .. (state.detail and "open" or "closed"))
    render()
end

function handlers.toggle(row)
    if not mainMenu(UE.GetWorld()) then return end
    local ok, reason = pcall(loader.setEnabled, row, not row.enabled, log)
    state.notice = not ok and "Не удалось записать состояние мода. См. UE4SS.log." or nil
    if not ok then log(reason) end
    session = loader.session(catalog)
    render()
end

function handlers.update()
    if not mainMenu(UE.GetWorld()) then return end
    if state.release == "available" then
        updates.start(checks, "install")
        state.release = "downloading"
        log("GitHub update approved in menu")
    elseif state.release == "error" then
        updates.start(checks, "check")
        state.release = "checking"
    end
    render()
end

local function guarded(callback)
    local ok, problem = pcall(callback)
    if not ok then
        log(problem)
        handlers.close()
    end
end

local function threaded(callback)
    return function() ExecuteInGameThread(function() guarded(callback) end) end
end

local function click()
    if UI.visible(view) then UI.click(view) end
end

local function poll()
    local release, nextVersion = updates.poll(checks)
    if release ~= state.release or nextVersion ~= state.nextVersion then
        state.release, state.nextVersion = release, nextVersion
        log("GitHub update: " .. release .. (nextVersion and (" " .. nextVersion) or ""))
        render()
    end
    if release == "available" and not offered then
        local world = UE.GetWorld()
        if mainMenu(world) then
            offered = true
            if not UI.visible(view) then open(world) end
        end
    end
end

RegisterLoadMapPreHook(handlers.close)
RegisterKeyBind(Key.F6, threaded(function()
    if UI.visible(view) then handlers.close() else open(UE.GetWorld()) end
end))
RegisterKeyBind(Key.LEFT_MOUSE_BUTTON, threaded(click))
RegisterKeyBind(Key.LEFT_ARROW, { ModifierKey.CONTROL }, threaded(function() handlers.turn(-1) end))
RegisterKeyBind(Key.RIGHT_ARROW, { ModifierKey.CONTROL }, threaded(function() handlers.turn(1) end))
RegisterKeyBind(Key.TAB, { ModifierKey.CONTROL }, threaded(function()
    if UI.visible(view) then UI.choose(view, state) end
end))
RegisterKeyBind(Key.RETURN, { ModifierKey.CONTROL }, threaded(function()
    if UI.visible(view) then UI.activate(view, state) end
end))

updates.start(checks, "check")
LoopInGameThreadWithDelay(700, function() guarded(poll); return false end)
log("Ready. Shared code " .. session.code .. "; active=" .. session.active .. "; errors=" .. session.errors)
