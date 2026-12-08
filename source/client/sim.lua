TsTabletSimPicker = {}

local is_open = false
local payload = nil

local function close_picker(notify_server)
    is_open = false
    payload = nil
    TsTabletFocus.SetSimPicker(false)
    SendNUIMessage({ type = "sim:picker-close" })
    if notify_server then
        return Bridge.Callbacks.Trigger("ts_tablet:sim:picker-close", {})
    end
end

function TsTabletSimPicker.ReplayNui()
    if is_open and payload then
        SendNUIMessage({ type = "sim:picker", data = payload })
        return
    end
    SendNUIMessage({ type = "sim:picker-close" })
end

function TsTabletSimPicker.Reset()
    is_open = false
    payload = nil
    TsTabletFocus.SetSimPicker(false)
end

RegisterNUICallback("sim:picker-close", function(data, cb)
    if type(data) ~= "table" then
        cb({ success = false, error = "invalid_request" })
        return
    end
    local result = close_picker(true)
    cb(type(result) == "table" and result or { success = false, error = "request_failed" })
end)

RegisterNetEvent("ts_tablet:sim:picker", function(data)
    if type(data) ~= "table" or type(data.number) ~= "string" or type(data.choices) ~= "table" then
        Bridge.Debug("error", "[ts_tablet] Rejected invalid SIM picker data.")
        return
    end
    is_open = true
    payload = data
    TsTabletFocus.SetSimPicker(true)
    SendNUIMessage({ type = "sim:picker", data = data })
end)

RegisterNetEvent("ts_tablet:sim:picker-close", function()
    close_picker(false)
end)
