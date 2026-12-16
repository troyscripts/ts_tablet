TsTabletCompatibilityServer = {}

local RESOURCE_NAME = GetCurrentResourceName()

local function reject_argument(provider_name, export_name, argument_name, expectation)
    Bridge.Debug(
        "warn",
        "[ts_tablet] %s:%s rejected: %s must be %s.",
        provider_name,
        export_name,
        argument_name,
        expectation
    )
    return false
end

local function is_finite_integer(value)
    return type(value) == "number"
        and value == value
        and value > -math.huge
        and value < math.huge
        and value == math.floor(value)
end

local function require_phone_core()
    local phone = TsTablet
    assert(
        type(phone) == "table",
        "[ts_tablet] Phone compatibility bridge initialized before the phone core."
    )
    assert(
        type(phone.GetEquippedPhoneNumber) == "function",
        "[ts_tablet] Phone compatibility bridge requires GetEquippedPhoneNumber."
    )
    assert(
        type(phone.GetSourceFromNumber) == "function",
        "[ts_tablet] Phone compatibility bridge requires GetSourceFromNumber."
    )
    assert(
        type(phone.FormatNumber) == "function",
        "[ts_tablet] Phone compatibility bridge requires FormatNumber."
    )

    return phone
end

TsTabletCompatibilityServer.ResourceName = RESOURCE_NAME
TsTabletCompatibilityServer.Phone = nil

function TsTabletCompatibilityServer.AfterPhoneReady(callback)
    assert(type(callback) == "function", "Phone compatibility callback must be a function")

    local function run_callback()
        local phone = require_phone_core()
        TsTabletCompatibilityServer.Phone = phone
        callback(phone)
    end

    Bridge.Database.AfterMigration("ts_tablet", run_callback)
end

function TsTabletCompatibilityServer.GetCalls(provider_name, export_name)
    local calls = TsTabletCalls
    if type(calls) == "table"
        and type(calls.GetForSource) == "function"
        and type(calls.GetById) == "function"
        and type(calls.IsActiveForSource) == "function"
        and type(calls.EndForSource) == "function"
        and type(calls.TerminateForSource) == "function"
    then
        return calls
    end

    Bridge.Debug(
        "error",
        "[ts_tablet] %s:%s unavailable: the call service is not ready.",
        provider_name,
        export_name
    )
    return nil
end

function TsTabletCompatibilityServer.GetNotifications(provider_name, export_name)
    local notifications = TsTabletNotifications
    if type(notifications) == "table" and type(notifications.Send) == "function" then
        return notifications
    end

    Bridge.Debug(
        "error",
        "[ts_tablet] %s:%s unavailable: the notification service is not ready.",
        provider_name,
        export_name
    )
    return nil
end

function TsTabletCompatibilityServer.ValidatePlayerSource(
    provider_name,
    export_name,
    player_source
)
    if is_finite_integer(player_source) and player_source > 0 then
        return true
    end

    return reject_argument(
        provider_name,
        export_name,
        "player source",
        "a positive integer"
    )
end

function TsTabletCompatibilityServer.ValidateIdentifier(provider_name, export_name, identifier)
    if type(identifier) == "string" and identifier:match("%S") then
        return true
    end

    return reject_argument(
        provider_name,
        export_name,
        "identifier",
        "a non-empty string"
    )
end

function TsTabletCompatibilityServer.ValidatePhoneNumber(provider_name, export_name, phone_number)
    if type(phone_number) == "string" and phone_number:match("%S") then
        return true
    end
    if is_finite_integer(phone_number) and phone_number >= 0 then
        return true
    end

    return reject_argument(
        provider_name,
        export_name,
        "phone number",
        "a non-empty string or non-negative integer"
    )
end

function TsTabletCompatibilityServer.ValidatePhoneNumberString(
    provider_name,
    export_name,
    phone_number
)
    if type(phone_number) == "string" and phone_number:match("%S") then
        return true
    end

    return reject_argument(
        provider_name,
        export_name,
        "phone number",
        "a non-empty string"
    )
end

--[[
    Serverkant van apps die zich rechtstreeks bij de tablet aanmelden (zie TsTabletApps.NativeMirror
    in source/bridge/phones/client/core.lua): policies en serverberichten ook naar de telefoon,
    met het script als eigenaar. Vereist ts_tablet in CustomApps.TrustedAdapters van de telefoon.
]]
local function sharing_phone()
    if not TsTabletCompatibility.IsPhoneSyncEnabled() then
        return nil
    end
    local phone_resource = TsTabletCompatibility.GetPhoneResource()
    if phone_resource == RESOURCE_NAME or GetResourceState(phone_resource) ~= "started" then
        return nil
    end
    return phone_resource
end

local function call_phone(phone_resource, export_name, ...)
    local arguments = table.pack(...)
    local success, result, error_message = pcall(function()
        return exports[phone_resource][export_name](nil, table.unpack(arguments, 1, arguments.n))
    end)
    if not success then
        return false, tostring(result)
    end
    return result, error_message
end

local POLICY_EXPORTS = {
    AddCustomAppPolicy = "AddCustomAppPolicyFromAdapter",
    UpdateCustomAppPolicy = "UpdateCustomAppPolicyFromAdapter",
    RemoveCustomAppPolicy = "RemoveCustomAppPolicyFromAdapter",
}

TsTabletApps.NativeServerMirror = function(export_name, owner_resource, results, ...)
    local phone_resource = sharing_phone()
    if not phone_resource then
        return
    end

    local phone_export = POLICY_EXPORTS[export_name]
    if phone_export then
        if not results[1] and export_name ~= "RemoveCustomAppPolicy" then
            return
        end
        local success, phone_error = call_phone(phone_resource, phone_export, owner_resource, ...)
        if not success and export_name == "AddCustomAppPolicy" and phone_error == "duplicate_app_id" then
            success, phone_error = call_phone(phone_resource, "UpdateCustomAppPolicyFromAdapter", owner_resource, ...)
        end
        if not success and phone_error ~= "app_not_found" and phone_error ~= "duplicate_app_id"
            and phone_error ~= "app_adapter_mismatch" then
            Bridge.Debug("warn", "[ts_tablet] %s:%s gaf een fout: %s.", phone_resource, phone_export,
                tostring(phone_error))
        end
        return
    end

    if (export_name == "SendCustomAppMessage" or export_name == "SendAppMessage") and results[1] then
        -- De telefoon-client levert dit bericht af aan zijn kopie van de app (zelfde eigenaar).
        local player_source, app_id, payload = ...
        TriggerClientEvent(phone_resource .. ":custom-app:message", tonumber(player_source),
            owner_resource, app_id, payload)
    end
end
