local updates = {}
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function encode(command)
    local utf16 = {}
    for _, codepoint in utf8.codes(command) do
        if codepoint > 0xffff then
            local value = codepoint - 0x10000
            utf16[#utf16 + 1] = string.pack("<I2I2", 0xd800 | (value >> 10), 0xdc00 | (value & 0x3ff))
        else
            utf16[#utf16 + 1] = string.pack("<I2", codepoint)
        end
    end
    local bytes = table.concat(utf16)
    local result = {}
    local function char(index) return alphabet:sub(index + 1, index + 1) end
    for index = 1, #bytes, 3 do
        local a, b, c = bytes:byte(index, index + 2)
        result[#result + 1] = char(a >> 2) .. char(((a & 3) << 4) | ((b or 0) >> 4))
            .. (b and char(((b & 15) << 2) | ((c or 0) >> 6)) or "=") .. (c and char(c & 63) or "=")
    end
    return table.concat(result)
end

function updates.new(modsRoot, version)
    local directory = modsRoot .. "/../NuclearNightmare/Binaries/Win64/ue4ss"
    return { script = directory .. "/Mods/NNModLoader/Update.ps1",
        status = directory .. "/NNModLoader-update-status.txt", version = version }
end

local function readStatus(self)
    local file = io.open(self.status, "rb")
    if not file then return "" end
    local value = file:read(256) or ""
    file:close()
    return value
end

function updates.start(self, mode)
    assert(mode == "check" or mode == "install")
    self.mode, self.started, self.previous = mode, os.time(), readStatus(self)
    self.failed = nil
    local script = self.script:gsub("/", "\\"):gsub("'", "''")
    local command = "& '" .. script .. "' -Mode " .. mode .. " -CurrentVersion " .. self.version
    ExecuteAsync(function()
        local ok = os.execute('start "" /b powershell.exe -NoLogo -NoProfile -NonInteractive '
            .. '-WindowStyle Hidden -ExecutionPolicy Bypass -EncodedCommand ' .. encode(command))
        if not ok then self.failed = true end
    end)
end

function updates.poll(self)
    if self.failed then return "error" end
    local value = readStatus(self)
    if self.started and value == self.previous and os.time() - self.started < 5 then
        return self.mode == "install" and "downloading" or "checking"
    end
    local version, state, nextVersion = value:match("^(%d+%.%d+%.%d+) (%a+) ([%d%.%-]+)$")
    if version ~= self.version then
        return self.started and os.time() - self.started > 25 and "error" or "checking"
    end
    return state, nextVersion
end

return updates
