local UE = require("UEHelpers")
local loader = require("loader")
local UI = require("panel")

local function log(message)
    print("[NN Mod Loader] " .. tostring(message) .. "\n")
end

local catalog = loader.discover(log)
local view, page = nil, 1
local session = loader.session(catalog)

local function close()
    if not view then return end
    UI.close(view)
    view = nil
    log("F6 panel closed")
end

local function toggle()
    if UI.visible(view) then
        close()
        return
    end
    close()
    local world = UE.GetWorld()
    if not world or not world:IsValid() then return end
    session = loader.session(catalog)
    view = UI.open(world)
    page = UI.render(view, catalog, session, 1)
    log("F6 panel opened in " .. world:GetFullName() .. "; host=" .. (session.match or "none"))
end

local function threaded(callback)
    return function()
        ExecuteInGameThread(function()
            local ok, problem = pcall(callback)
            if not ok then
                log(problem)
                close()
            end
        end)
    end
end

local function turn(direction)
    return threaded(function()
        if not UI.visible(view) then return end
        page = UI.render(view, catalog, session, page + direction)
    end)
end

RegisterLoadMapPreHook(function() close() end)
RegisterKeyBind(Key.F6, threaded(toggle))
RegisterKeyBind(Key.LEFT_ARROW, { ModifierKey.CONTROL }, turn(-1))
RegisterKeyBind(Key.RIGHT_ARROW, { ModifierKey.CONTROL }, turn(1))
log("Ready. Shared code " .. session.code .. "; active=" .. session.active .. "; errors=" .. session.errors)
