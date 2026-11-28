local message = assert(NNMod.readData("message.txt"), "Data/message.txt is missing")
message = message:gsub("%s+$", "")

NNMod.log(message)
RegisterKeyBind(Key.F7, NNMod.guard(function()
    NNMod.log("F7: " .. message)
end))
