local registered_callbacks = {}
local deferred_callbacks = {}

-- Public background reads can arrive while database-dependent modules are loading.
function Bridge.Callbacks.RegisterDeferred(name)
    assert(type(name) == "string", "Callback name must be a string")
    assert(not registered_callbacks[name] and not deferred_callbacks[name],
        ("Callback '%s' is already registered"):format(name))
    deferred_callbacks[name] = true
    SetTimeout(30000, function()
        if deferred_callbacks[name] then
            Bridge.Debug("warn", "[ts_tablet] Server callback '%s' is still waiting for database/module initialization after 30 seconds.", name)
        end
    end)
end

function Bridge.Callbacks.Register(name, callback)
    assert(type(name) == "string", "Callback name must be a string")
    assert(type(callback) == "function", "Callback handler must be a function")
    assert(not registered_callbacks[name], ("Callback '%s' is already registered"):format(name))
    local handler = TsTabletLog and TsTabletLog.WrapCallback(name, callback) or callback
    registered_callbacks[name] = function(player_source, data)
        if TsTabletCellular.RequiresSignal(name, data) and not TsTabletCellular.HasSignal(player_source) then
            return { success = false, error = "no_signal" }
        end
        return handler(player_source, data)
    end
    deferred_callbacks[name] = nil
end

function Bridge.Callbacks.CancelDeferred(name)
    deferred_callbacks[name] = nil
end

RegisterNetEvent("ts_tablet:bridge:callback:request", function(name, request_id, data)
    local player_source = source
    if type(name) ~= "string" or type(request_id) ~= "number" or type(data) ~= "table" then
        Bridge.Debug("warn", "[ts_tablet] Rejected malformed callback request from source %s.", tostring(player_source))
        return
    end

    if TsTabletAppDatabase then
        local app_id = TsTabletAppDatabase.CallbackApp(name)
        if app_id and not TsTabletAppDatabase.Enabled(app_id)
            and (not registered_callbacks[name] or not TsTabletAppDatabase.CanCleanup(name, data)) then
            Bridge.Network.SendClient("ts_tablet:bridge:callback:response", player_source, request_id,
                { success = false, error = "app_disabled" })
            return
        end
        if app_id and TsTabletAppDatabase.Enabled(app_id) and TsTabletAppDatabase.Initializing(app_id) then
            Bridge.Network.SendClient("ts_tablet:bridge:callback:response", player_source, request_id,
                { success = false, error = "server_initializing" })
            return
        end
    end

    local callback = registered_callbacks[name]
    if not callback then
        if deferred_callbacks[name] then
            Bridge.Network.SendClient("ts_tablet:bridge:callback:response", player_source, request_id,
                { success = false, error = "server_initializing" })
            return
        end
        Bridge.Debug("error", "[ts_tablet] Server callback '%s' is not registered.", name)
        Bridge.Network.SendClient("ts_tablet:bridge:callback:response", player_source, request_id, nil)
        return
    end

    local success, result = pcall(callback, player_source, data)
    if not success then
        Bridge.Debug("error", "[ts_tablet] Server callback '%s' failed: %s", name, tostring(result))
        Bridge.Network.SendClient("ts_tablet:bridge:callback:response", player_source, request_id, nil)
        return
    end

    if not Bridge.Network.SendClient("ts_tablet:bridge:callback:response", player_source, request_id, result) then
        Bridge.Debug("error", "[ts_tablet] Could not return server callback '%s'.", name)
        Bridge.Network.SendClient("ts_tablet:bridge:callback:response", player_source, request_id,
            { success = false, error = "request_failed" })
    end
end)
