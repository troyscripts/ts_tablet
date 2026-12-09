local client_bridge = TsTabletCompatibilityClient
local RESOURCE_NAME = client_bridge.ResourceName
local debug_custom_app = client_bridge.Debug
local provider_registration_exports = {
    { resource = "lb-phone", export = "AddCustomApp" },
    { resource = "17mov_Phone", export = "AddApplication" },
    { resource = "high-phone", export = "addApplication" },
    { resource = "qs-smartphone", export = "addCustomApp" },
    { resource = "yseries", export = "AddCustomApp" },
}

local function report_provider_export_collisions()
    for index = 1, #provider_registration_exports do
        local provider_export = provider_registration_exports[index]
        -- sky_phone handelt deze exports zelf ook af; de tablet neemt ze per app over (zie
        -- source/bridge/phones/shared.lua), dus de telefoon telt niet als botsing. Een extra
        -- telefoon (bijvoorbeeld lb-phone) wel.
        local provider_count = TsTabletCompatibility.CountOtherProviders(
            provider_export.resource,
            provider_export.export
        )
        local phone_resource = TsTabletCompatibility.GetPhoneResource()
        local expected = GetResourceState(phone_resource) == "started" and 1 or 0
        if provider_count > expected then
            Bridge.Debug(
                "error",
                "[%s] Compatibility collision: %s:%s has %s other providers besides %s and %s. Stop the extra phone resource; otherwise custom apps can register in the wrong phone.",
                RESOURCE_NAME,
                provider_export.resource,
                provider_export.export,
                provider_count - expected,
                RESOURCE_NAME,
                phone_resource
            )
        end
    end
end

CreateThread(function()
    report_provider_export_collisions()
    debug_custom_app("provider", "requesting provider snapshots and emitting compatibility ready signals")
    TriggerServerEvent("ts_tablet:compat:high:server:requestSnapshot")
    TriggerEvent("17mov_Phone:Client:Ready")
    TriggerEvent("ts_tablet:client:compatReady")
end)
