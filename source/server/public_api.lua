local api_ready = false

local SERVER_CAPABILITIES = {
    apiVersion = TsTabletPublicApi.Version,
    features = {
        financeProviders = true,
        calls = {
            audio = true,
            company = true,
            externalControl = true,
            video = false,
        },
        customApps = {
            enabled = Config.CustomApps.Enabled == true,
            external = Config.CustomApps.Enabled == true
                and Config.CustomApps.ExternalApps == true,
        },
        deviceDirectory = true,
        notifications = {
            customApps = Config.CustomApps.Enabled == true
                and Config.CustomApps.ExternalApps == true,
            system = false,
        },
        phoneNumberLookup = true,
        phoneNumberChange = true,
        phoneNumberValidation = true,
    },
    ready = false,
    side = "server",
}

local function refresh_configured_capabilities()
    local enabled = Config.CustomApps.Enabled == true
    local external = enabled and Config.CustomApps.ExternalApps == true
    SERVER_CAPABILITIES.features.customApps.enabled = enabled
    SERVER_CAPABILITIES.features.customApps.external = external
    SERVER_CAPABILITIES.features.notifications.customApps = external
end

refresh_configured_capabilities()

AddEventHandler("ts_tablet:configurator:serverUpdated", refresh_configured_capabilities)

local custom_app_api = TsTabletApps.ServerPublicApi
if type(custom_app_api) ~= "table" then
    error("[ts_tablet] Server public API initialized before the custom app policy API.")
end

local function get_api_capabilities()
    local capabilities = TsTabletPublicApi.Copy(SERVER_CAPABILITIES)
    capabilities.ready = api_ready
    return capabilities
end

local function is_api_ready()
    return api_ready
end

local function invoke(service_name, method_name, ...)
    if not api_ready then
        return nil, "api_not_ready"
    end

    local service = _G[service_name]
    local handler = type(service) == "table" and service[method_name] or nil
    if type(handler) ~= "function" then
        Bridge.Debug(
            "error",
            "[ts_tablet] Public API service %s.%s is unavailable.",
            service_name,
            method_name
        )
        return nil, "api_not_ready"
    end
    return handler(...)
end

local function bind(service_name, method_name)
    return function(...)
        return invoke(service_name, method_name, ...)
    end
end

exports("GetApiCapabilities", get_api_capabilities)
exports("IsApiReady", is_api_ready)

exports("GetEquippedPhoneNumber", bind("TsTablet", "GetEquippedPhoneNumber"))
exports("GetSourceFromPhoneNumber", bind("TsTablet", "GetSourceFromNumber"))
exports("ChangePhoneNumber", bind("TsTabletSim", "ChangeNumberForSource"))
exports("ValidatePhoneNumberChange", function(source, number)
    if not api_ready then return false, "api_not_ready" end
    return TsTabletSim.ValidateNumberChangeForSource(source, number)
end)

exports("GetOnlineDeviceBySource", bind("TsTabletDeviceDirectory", "GetOnlineBySource"))
exports(
    "GetOnlineDeviceByPhoneNumber",
    bind("TsTabletDeviceDirectory", "GetOnlineByPhoneNumber")
)
exports(
    "GetOnlineDeviceByIdentifier",
    bind("TsTabletDeviceDirectory", "GetOnlineByIdentifier")
)
exports("GetOnlineDeviceByImei", bind("TsTabletDeviceDirectory", "GetOnlineByImei"))
exports("GetStoredDeviceByImei", bind("TsTabletDeviceDirectory", "GetStoredDeviceByImei"))
exports(
    "GetStoredDeviceByPhoneNumber",
    bind("TsTabletDeviceDirectory", "GetStoredDeviceByPhoneNumber")
)
exports(
    "GetStoredDeviceByIdentifier",
    bind("TsTabletDeviceDirectory", "GetStoredDeviceByIdentifier")
)
exports(
    "GetStoredSimByPhoneNumber",
    bind("TsTabletDeviceDirectory", "GetStoredSimByPhoneNumber")
)

exports("GetActiveCallBySource", bind("TsTabletCalls", "GetForSource"))
exports("GetActiveCallById", bind("TsTabletCalls", "GetById"))
exports("AnswerCallForSource", bind("TsTabletCalls", "AnswerForSource"))
exports("SetCallAvailabilityForSource", bind("TsTabletCompanies", "SetCallAvailabilityForSource"))
exports("IsPlayerInCall", bind("TsTabletCalls", "IsActiveForSource"))
exports("EndCallForSource", bind("TsTabletCalls", "EndForSource"))
exports("TerminateCallForSource", bind("TsTabletCalls", "TerminateForSource"))

exports("AddCustomAppPolicy", custom_app_api.AddCustomAppPolicy)
exports("AddCustomAppPolicyFromAdapter", custom_app_api.AddCustomAppPolicyFromAdapter)
exports("GetCustomAppCapabilities", custom_app_api.GetCustomAppCapabilities)
exports("GetCustomAppPolicy", custom_app_api.GetCustomAppPolicy)
exports("HasCustomAppPermission", custom_app_api.HasCustomAppPermission)
exports("RemoveCustomAppPolicy", custom_app_api.RemoveCustomAppPolicy)
exports("RemoveCustomAppPolicyFromAdapter", custom_app_api.RemoveCustomAppPolicyFromAdapter)
exports("SendAppMessage", custom_app_api.SendAppMessage)
exports("SendCustomAppMessage", custom_app_api.SendCustomAppMessage)
exports("SendCustomAppNotification", custom_app_api.SendCustomAppNotification)
exports("UpdateCustomAppPolicy", custom_app_api.UpdateCustomAppPolicy)
exports("UpdateCustomAppPolicyFromAdapter", custom_app_api.UpdateCustomAppPolicyFromAdapter)

Bridge.Database.AfterMigration("ts_tablet", function()
    local required_services = {
        TsTablet,
        TsTabletSim,
        TsTabletCalls,
        TsTabletDeviceDirectory,
        TsTabletNotifications,
    }
    for index = 1, #required_services do
        if type(required_services[index]) ~= "table" then
            error("[ts_tablet] Server public API initialized before its domain services.")
        end
    end

    api_ready = true
    TriggerEvent("ts_tablet:server:apiReady", TsTabletPublicApi.Version)
end)
