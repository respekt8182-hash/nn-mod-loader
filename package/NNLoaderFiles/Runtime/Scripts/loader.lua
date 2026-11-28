local sha256 = require("sha256")
local loader = {}
local version = "2.0.0"
loader.version = version
local maxFile = 1024 * 1024
local maxMod = 4 * maxFile

local function read(path, limit)
    local file = io.open(path, "rb")
    if not file then return nil end
    local data = file:read(limit + 1) or ""
    file:close()
    assert(#data <= limit, "File exceeds size limit: " .. path)
    return data
end

local function exists(path)
    local file = io.open(path, "rb")
    if not file then return false end
    file:close()
    return true
end

local function withoutBOM(data)
    return data:gsub("^\239\187\191", "")
end

local function manifest(data)
    assert(data, "mod.ini is missing")
    local fields = {}
    for line in withoutBOM(data):gmatch("[^\r\n]+") do
        if not line:match("^%s*[#;]") and not line:match("^%s*$") then
            local key, value = line:match("^%s*(%l+)%s*=%s*(.-)%s*$")
            assert(key and not fields[key], "Invalid or duplicate key in mod.ini")
            fields[key] = value
        end
    end
    assert(fields.api == "1" or fields.api == "2", "mod.ini requires api=1 or api=2")
    assert(fields.name and utf8.len(fields.name) and utf8.len(fields.name) <= 40
        and fields.name ~= "" and not fields.name:find("%c"), "Invalid name in mod.ini")
    assert(fields.version and #fields.version <= 19 and fields.version:match("^%d+%.%d+%.%d+$"),
        "Version must use x.y.z")
    assert(fields.scope == "shared" or fields.scope == "local" or fields.scope == "solo",
        "Scope must be shared, local or solo")
    for field, limit in pairs({ author = 40, description = 140, details = 460 }) do
        local value = fields[field]
        assert(not value or (utf8.len(value) and utf8.len(value) <= limit and not value:find("%c")),
            "Invalid " .. field .. " in mod.ini")
    end
    assert(not fields.live or (fields.api == "2" and (fields.live == "true" or fields.live == "false")),
        "live can only be true or false with api=2")
    return fields
end

local function snapshot(directory, prefix, add)
    for _, file in ipairs(directory.__files or {}) do
        assert(file.__name:match("^[a-zA-Z0-9_.%-]+$"), "Unsupported file name: " .. file.__name)
        add(prefix .. file.__name, file.__absolute_path)
    end
    for name, subdirectory in pairs(directory) do
        assert(name:match("^[a-zA-Z0-9_%-]+$"), "Unsupported directory name: " .. name)
        snapshot(subdirectory, prefix .. name .. "/", add)
    end
end

local function prepare(row, dir)
    local path = dir.__absolute_path
    local config = read(path .. "/mod.ini", 8192)
    local fields = manifest(config)
    row.name, row.version, row.scope = fields.name, fields.version, fields.scope
    row.author, row.description, row.details = fields.author, fields.description, fields.details
    row.live = fields.live == "true"
    row.marker = path .. "/disabled.txt"
    row.enabled = not exists(row.marker)
    assert(row.id:match("^[a-z0-9][a-z0-9_%-]*$") and #row.id <= 48,
        "Mod directory must use a lowercase ASCII ID")
    local icon = path .. "/icon.png"
    if exists(icon) and read(icon, 512 * 1024) then row.icon = icon end

    assert(dir.Scripts, "Scripts directory is missing")
    local bytes, files, digests = 0, {}, {}
    local function add(relative, absolute)
        local data = assert(read(absolute, maxFile), "Cannot read " .. relative)
        bytes = bytes + #data
        assert(bytes <= maxMod, "Mod exceeds total size limit")
        files[relative] = data
        digests[#digests + 1] = relative .. " " .. sha256(data)
    end
    snapshot(dir.Scripts, "Scripts/", add)
    if dir.Data then snapshot(dir.Data, "Data/", add) end
    assert(files["Scripts/main.lua"], "Scripts/main.lua is missing")
    table.sort(digests)
    row.digest = sha256(sha256(config) .. "\n" .. table.concat(digests, "\n"))
    return files
end

local function launch(row, files, log)
    local function modlog(message)
        log(row.id .. ": " .. tostring(message))
    end

    local api = { id = row.id, version = row.version, scope = row.scope }
    api.log = modlog
    function api.readData(name)
        assert(type(name) == "string", "Data path must be a string")
        return files["Data/" .. name]
    end
    local function guard(callback, disabledReturn)
        assert(type(callback) == "function", "Expected a callback")
        return function(...)
            if row.state ~= "active" then return disabledReturn end
            local result = table.pack(pcall(callback, ...))
            if result[1] then return table.unpack(result, 2, result.n) end
            row.state = "error"
            modlog(result[2])
            return disabledReturn
        end
    end
    function api.guard(callback) return guard(callback) end
    function api.onDisable(callback)
        assert(row.live and type(callback) == "function", "onDisable requires live=true and a callback")
        row.onDisable = callback
    end

    local environment = setmetatable({ NNMod = api }, { __index = _G })
    environment._G = environment
    if row.live then
        -- Keep registrations owned by this Lua state and gate their callbacks across menu toggles.
        function environment.RegisterKeyBind(key, modifiers, callback)
            if callback then return RegisterKeyBind(key, modifiers, guard(callback)) end
            return RegisterKeyBind(key, guard(modifiers))
        end
        function environment.RegisterHook(path, pre, post)
            if post then return RegisterHook(path, guard(pre), guard(post)) end
            return RegisterHook(path, guard(pre))
        end
        function environment.RegisterLoadMapPreHook(callback) return RegisterLoadMapPreHook(guard(callback)) end
        function environment.RegisterLoadMapPostHook(callback) return RegisterLoadMapPostHook(guard(callback)) end
        function environment.ExecuteInGameThread(callback, ...)
            return ExecuteInGameThread(guard(callback), ...)
        end
        function environment.LoopInGameThreadWithDelay(delay, callback)
            return LoopInGameThreadWithDelay(delay, guard(callback, false))
        end
    end
    local loaded, loading = {}, {}
    local function execute(path)
        local source = assert(files[path], "Missing mod file " .. path)
        return assert(load(withoutBOM(source), "@" .. row.id .. "/" .. path, "t", environment))()
    end
    function environment.require(name)
        assert(type(name) == "string" and name:match("^[a-zA-Z0-9_.]+$"), "Invalid module name")
        local path = "Scripts/" .. name:gsub("%.", "/") .. ".lua"
        if name == "UEHelpers" and not files[path] then return require(name) end
        assert(not loading[name], "Circular require: " .. name)
        if loaded[name] ~= nil then return loaded[name] end
        loading[name] = true
        local ok, value = pcall(execute, path)
        loading[name] = nil
        if not ok then error(value, 2) end
        if value == nil then value = true end
        loaded[name] = value
        return value
    end

    row.started = true
    execute("Scripts/main.lua")
    row.state = "active"
    modlog("active (" .. row.version .. ")")
end

local function externalMods(tree)
    local result = {}
    local game = tree.Game
    local win64 = game and game.Binaries and game.Binaries.Win64
    local mods = win64 and win64.ue4ss and win64.ue4ss.Mods
    if not mods then return result end
    local configured = read(mods.__absolute_path .. "/mods.txt", 65536) or ""
    local enabled = {}
    for name in configured:gmatch("([%w_.%-]+)%s*:%s*1") do enabled[name:lower()] = true end
    for name, dir in pairs(mods) do
        if name ~= "NNModLoader" and (enabled[name:lower()] or exists(dir.__absolute_path .. "/enabled.txt")) then
            result[#result + 1] = { id = name, name = name, scope = "external", state = "external" }
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

function loader.discover(log)
    local tree = assert(IterateGameDirectories(), "Unable to list game folders")
    local root = assert(tree.Mods, "Root Mods directory is missing. Run Install NN Mod Loader.cmd.")
    local self = { root = root.__absolute_path, rows = {}, external = {} }
    self.build = (read(self.root .. "/../../../appmanifest_2909110.acf", 65536) or ""):match('"buildid"%s+"(%d+)"')
    local ids = {}
    for id in pairs(root) do
        if id:sub(1, 1) ~= "." and id:sub(1, 1) ~= "_" then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local row = { id = id, name = id, state = "pending" }
        self.rows[#self.rows + 1] = row
        local ok, problem = pcall(function()
            row.files = prepare(row, root[id])
            if row.enabled then launch(row, row.files, log) else row.state = "disabled" end
        end)
        if not ok then
            row.state = "error"
            log(id .. ": " .. tostring(problem))
        end
    end
    local ok, external = pcall(externalMods, tree)
    if ok then self.external = external else log("External inventory: " .. tostring(external)) end
    return self
end

function loader.setEnabled(row, enabled, log)
    if not row.files or row.enabled == enabled then return end
    if enabled then
        if exists(row.marker) then assert(os.remove(row.marker)) end
    else
        local marker = assert(io.open(row.marker, "wb"))
        assert(marker:close())
    end
    row.enabled = enabled

    if row.live and row.state ~= "error" then
        if enabled then
            if row.started then
                row.state = "active"
            else
                local ok, problem = pcall(launch, row, row.files, log)
                if not ok then
                    row.state = "error"
                    log(row.id .. ": " .. tostring(problem))
                    return
                end
            end
        else
            row.state = "disabled"
            if row.onDisable then
                local ok, problem = pcall(row.onDisable)
                if not ok then
                    row.state = "error"
                    log(row.id .. ": " .. tostring(problem))
                    return
                end
            end
        end
    end
    log(row.id .. ": " .. (enabled and "enabled" or "disabled")
        .. " in main menu; runtime=" .. row.state)
end

function loader.session(self)
    local records, active, errors = {}, 0, 0
    for _, row in ipairs(self.rows) do
        row.compat = nil
        row.pending = row.files ~= nil and (row.enabled ~= (row.state == "active"))
        if row.state == "active" then
            active = active + 1
            if row.scope == "shared" then records[#records + 1] = row.id .. " " .. row.version .. " " .. row.digest end
        elseif row.state == "error" and row.scope ~= "local" and row.scope ~= "solo" then
            errors = errors + 1
        end
    end
    local code = sha256(table.concat(records, "\n"))
    local header = "NNMOD/1 " .. version .. " " .. (self.build or "unknown") .. " " .. code
    local session = { code = code:sub(1, 12):upper(), active = active, shared = #records, errors = errors }
    local export = io.open(self.root .. "/NN-session.txt", "wb")
    if export then
        local saved = export:write(header, "\n", errors == 0 and "OK\n" or "ERROR\n",
            table.concat(records, "\n"), "\n")
        local closed = export:close()
        session.saved = saved and closed
    end

    local ok, host = pcall(read, self.root .. "/NN-host-session.txt", 65536)
    if not ok then
        session.match = "invalid"
    elseif host then
        local line, status = host:match("^([^\r\n]+)\r?\n([^\r\n]+)")
        line = line and withoutBOM(line)
        local protocol, hostVersion, hostBuild, hash
        if line then protocol, hostVersion, hostBuild, hash = line:match("^(NNMOD/1) (%S+) (%S+) ([0-9a-f]+)$") end
        if not protocol or #hash ~= 64 or status ~= "OK" then
            session.match = "invalid"
        elseif not self.build or hostBuild == "unknown" then
            session.match = "unknown"
        elseif hostVersion == version and hostBuild == self.build and code == hash and errors == 0 then
            session.match = "match"
        else
            session.match = "mismatch"
            if hostVersion ~= version or hostBuild ~= self.build then
                session.issue = "Версия игры или загрузчика отличается."
            else
                local expected = {}
                for id, ver, digest in host:gmatch("[\r\n]([a-z0-9_%-]+) (%d+%.%d+%.%d+) ([a-f0-9]+)") do
                    expected[id] = ver .. " " .. digest
                end
                for _, row in ipairs(self.rows) do
                    if row.scope == "shared" then
                        local hostMod = expected[row.id]
                        if row.state == "active" and not hostMod then
                            row.compat = "Нет у хоста"
                        elseif hostMod and row.state ~= "active" then
                            row.compat = "Требуется хосту"
                        elseif hostMod and hostMod ~= row.version .. " " .. row.digest then
                            row.compat = "Другая версия или файлы"
                        end
                        expected[row.id] = nil
                    end
                end
                local missing = {}
                for id in pairs(expected) do missing[#missing + 1] = id end
                table.sort(missing)
                if #missing > 0 then session.issue = "Не установлен: " .. missing[1] end
            end
        end
    end
    return session
end

return loader
