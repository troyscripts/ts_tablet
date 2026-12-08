TsTabletCalls = {}

local active_call_payload = nil
local active_call_updated_at = 0
local call_channel = 0

local function copy_payload(value)
    if type(value) ~= "table" then
        return value
    end

    local copy = {}
    for key, nested_value in pairs(value) do
        copy[key] = copy_payload(nested_value)
    end
    return copy
end

local function emit_call_changed(call)
    TriggerEvent("ts_tablet:client:callChanged", copy_payload(call))
end

local function request_call_action(action, call)
    local result = Bridge.Callbacks.Trigger("ts_tablet:calls:" .. action, { id = call.id })
    if not result or not result.success then
        local call_error = result and result.error or "request_failed"
        Bridge.Debug(
            "error",
            "[ts_tablet] Call %s request failed: %s.",
            action,
            tostring(call_error)
        )
        return false, call_error
    end

    return true
end

local function leave_voice()
    if call_channel == 0 then
        return
    end
    Bridge.Calls.Leave()
    call_channel = 0
end

local function join_voice(channel)
    local next_channel = tonumber(channel) or 0
    if next_channel > 0 and next_channel == call_channel then return true end
    if not Bridge.Calls.Join(next_channel) then
        return false
    end
    call_channel = next_channel
    return true
end

function TsTabletCalls.Dial(phone_number, company)
    if (phone_number ~= nil and (type(phone_number) ~= "string" or phone_number == ""))
        or (company ~= nil and (type(company) ~= "string" or company == ""))
        or (phone_number == nil and company == nil)
    then
        Bridge.Debug("error", "[ts_tablet] Rejected invalid call target.")
        return false, "invalid_request"
    end

    local result = Bridge.Callbacks.Trigger("ts_tablet:calls:dial", {
        company = company,
        phoneNumber = phone_number,
    })
    if not result or not result.success then
        local call_error = result and result.error or "request_failed"
        Bridge.Debug("error", "[ts_tablet] Call request failed: %s.", tostring(call_error))
        return false, call_error
    end

    return true
end

function TsTabletCalls.IsActive()
    return active_call_payload ~= nil
end

function TsTabletCalls.GetActive()
    if not active_call_payload then
        return nil
    end
    local payload = copy_payload(active_call_payload)
    if payload.state == "connected" then
        local elapsed_ms = (GetGameTimer() - active_call_updated_at) % 4294967296
        payload.elapsedSeconds = (payload.elapsedSeconds or 0) + math.floor(elapsed_ms / 1000)
    end
    return payload
end

function TsTabletCalls.Answer()
    local call = active_call_payload
    if not call or call.state ~= "ringing" or call.direction ~= "incoming" then
        return false, "call_not_found"
    end
    return request_call_action("answer", call)
end

function TsTabletCalls.Decline()
    local call = active_call_payload
    if not call or call.state ~= "ringing" or call.direction ~= "incoming" then
        return false, "call_not_found"
    end
    return request_call_action("decline", call)
end

function TsTabletCalls.Hangup()
    local call = active_call_payload
    if not call or (call.state ~= "ringing" and call.state ~= "connected") then
        return false, "call_not_found"
    end
    return request_call_action("hangup", call)
end

function TsTabletCalls.Terminate()
    local call = active_call_payload
    if not call or (call.state ~= "ringing" and call.state ~= "connected") then
        return false, "call_not_found"
    end
    return request_call_action("terminate", call)
end

function TsTabletCalls.ReleaseFocus()
    TsTabletFocus.SetCall(false)
end

function TsTabletCalls.ReplayNui()
    if active_call_payload then
        if not PhoneFunctions.CanOpenPhone() then
            TsTabletFocus.SetCall(false)
            return
        end
        SendNUIMessage({ type = "call:state", data = TsTabletCalls.GetActive() })
    end
end

function TsTabletCalls.Reset()
    local had_active_call = active_call_payload ~= nil
    active_call_payload = nil
    TsTabletFocus.SetCall(false)
    leave_voice()
    if had_active_call then
        emit_call_changed(nil)
    end
end

AddEventHandler("ts_tablet:client:restricted", function()
    local previous = active_call_payload
    TsTabletCalls.Reset()
    if previous then
        SendNUIMessage({ type = "call:state", data = { id = previous.id, state = "disconnected" } })
    end
end)

RegisterNetEvent("ts_tablet:call:incoming", function(data)
    if not PhoneFunctions.CanOpenPhone() then return end
    if type(data) ~= "table" or type(data.id) ~= "string" or data.state ~= "ringing" then
        Bridge.Debug("error", "[ts_tablet] Rejected invalid incoming call data.")
        return
    end
    active_call_payload = data
    TsTabletFocus.SetCall(true)
    emit_call_changed(data)
    TriggerEvent("ts_tablet:animation:call", data)
    SendNUIMessage({ type = "call:incoming", data = data })
end)

RegisterNetEvent("ts_tablet:call:state", function(data)
    if type(data) == "table" and (data.state == "ringing" or data.state == "connected")
        and Bridge.PlayerState and Bridge.PlayerState.GetBlockReason() then return end
    if type(data) ~= "table" or type(data.id) ~= "string" or type(data.state) ~= "string" then
        Bridge.Debug("error", "[ts_tablet] Rejected invalid call state data.")
        return
    end
    if data.state == "ringing" or data.state == "connected" then
        active_call_payload = data
        active_call_updated_at = GetGameTimer()
    end
    if data.state ~= "ringing" then
        TsTabletFocus.SetCall(false)
    end
    if data.state ~= "ringing" and data.state ~= "connected" then
        active_call_payload = nil
    end
    if data.state == "connected" and data.channel then
        if not join_voice(data.channel) then
            TriggerEvent("ts_tablet:device:error", "voice_unavailable")
        end
    elseif data.state ~= "ringing" then
        leave_voice()
    end
    emit_call_changed(data)
    TriggerEvent("ts_tablet:animation:call", data)
    SendNUIMessage({ type = "call:state", data = data })
end)
