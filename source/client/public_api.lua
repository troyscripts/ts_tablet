local required_services = {
    { name = "TsTabletApps", service = TsTabletApps },
    { name = "TsTabletCalls", service = TsTabletCalls },
    { name = "TsTabletCamera", service = TsTabletCamera },
    { name = "TsTabletClient", service = TsTabletClient },
    { name = "TsTabletFocus", service = TsTabletFocus },
    { name = "TsTabletNavigation", service = TsTabletNavigation },
    { name = "TsTabletPublicApi", service = TsTabletPublicApi },
}

for index = 1, #required_services do
    local entry = required_services[index]
    if type(entry.service) ~= "table" then
        error(("[ts_tablet] Client public API initialized before %s."):format(entry.name))
    end
end

local CLIENT_CAPABILITIES = {
    apiVersion = TsTabletPublicApi.Version,
    customAppProtocolVersion = TsTabletApps.ProtocolVersion,
    features = {
        calls = {
            audio = true,
            company = true,
            video = false,
        },
        camera = true,
        customApps = {
            enabled = Config.CustomApps.Enabled == true,
            external = Config.CustomApps.Enabled == true
                and Config.CustomApps.ExternalApps == true,
        },
        equippedPhoneNumber = true,
        navigation = true,
        notifications = {
            customApps = Config.CustomApps.Enabled == true
                and Config.CustomApps.ExternalApps == true,
            system = false,
        },
        phoneGameInput = true,
        phoneState = true,
    },
    ready = true,
    side = "client",
}

local function refresh_configured_capabilities()
    local enabled = Config.CustomApps.Enabled == true
    local external = enabled and Config.CustomApps.ExternalApps == true
    CLIENT_CAPABILITIES.features.customApps.enabled = enabled
    CLIENT_CAPABILITIES.features.customApps.external = external
    CLIENT_CAPABILITIES.features.notifications.customApps = external
end

refresh_configured_capabilities()

AddEventHandler("ts_tablet:configurator:updated", refresh_configured_capabilities)

local custom_app_api = TsTabletApps.ClientPublicApi
if type(custom_app_api) ~= "table" then
    error("[ts_tablet] Client public API initialized before the custom app API.")
end

local camera_owner_resource

local function get_calling_resource(error_code)
    local owner_resource = GetInvokingResource()
    if type(owner_resource) ~= "string" or owner_resource == "" then
        return nil, error_code or "resource_required"
    end
    return owner_resource
end

local function claim_camera()
    local owner_resource, owner_error = get_calling_resource()
    if not owner_resource then
        return nil, owner_error
    end
    if camera_owner_resource and camera_owner_resource ~= owner_resource then
        return nil, "camera_claimed"
    end
    if not camera_owner_resource and TsTabletCamera.GetState().active then
        return nil, "camera_in_use"
    end

    camera_owner_resource = owner_resource
    return owner_resource
end

local function verify_camera_owner()
    local owner_resource, owner_error = get_calling_resource()
    if not owner_resource then
        return nil, owner_error
    end
    if camera_owner_resource and camera_owner_resource ~= owner_resource then
        return nil, "camera_claimed"
    end
    return owner_resource
end

local function release_camera_state()
    TsTabletCamera.DisableWalkable()
    TsTabletCamera.SetFlashlight(false)
    TsTabletCamera.SetSelfie(false)
    camera_owner_resource = nil
end

local function get_api_capabilities()
    return TsTabletPublicApi.Copy(CLIENT_CAPABILITIES)
end

local function is_api_ready()
    return true
end

local function set_phone_game_input_enabled(enabled)
    if enabled ~= nil and type(enabled) ~= "boolean" then
        return false, "invalid_focus_claim"
    end

    local owner_resource = GetInvokingResource()
    if type(owner_resource) ~= "string" or owner_resource == "" then
        return false, "resource_required"
    end
    return TsTabletFocus.SetExternalGameInput(owner_resource, enabled)
end

local function set_flashlight(enabled)
    if type(enabled) ~= "boolean" then
        return false, "invalid_state"
    end
    local owner_resource, owner_error
    if enabled then
        owner_resource, owner_error = claim_camera()
    else
        owner_resource, owner_error = verify_camera_owner()
    end
    if not owner_resource then
        return false, owner_error
    end
    TsTabletCamera.SetFlashlight(enabled)
    return true
end

local function set_selfie_camera(enabled)
    if type(enabled) ~= "boolean" then
        return false, "invalid_state"
    end
    local owner_resource, owner_error
    if enabled then
        owner_resource, owner_error = claim_camera()
    else
        owner_resource, owner_error = verify_camera_owner()
    end
    if not owner_resource then
        return false, owner_error
    end
    TsTabletCamera.SetSelfie(enabled)
    return true
end

local function enable_walkable_camera(selfie)
    if selfie ~= nil and type(selfie) ~= "boolean" then
        return false, "invalid_state"
    end
    local owner_resource, owner_error = claim_camera()
    if not owner_resource then
        return false, owner_error
    end
    TsTabletCamera.EnableWalkable(selfie == true)
    return true
end

local function disable_walkable_camera()
    local owner_resource, owner_error = verify_camera_owner()
    if not owner_resource then
        return false, owner_error
    end
    if camera_owner_resource == owner_resource then
        release_camera_state()
    end
    return true
end

local function toggle_camera_frozen()
    if not TsTabletCamera.GetState().active then
        return false, "camera_not_active"
    end
    local owner_resource, owner_error = claim_camera()
    if not owner_resource then
        return false, owner_error
    end
    TsTabletCamera.ToggleFrozen()
    return true, TsTabletCamera.GetState()
end

local function set_camera_frozen(frozen)
    if type(frozen) ~= "boolean" then
        return false, "invalid_state"
    end
    local camera_state = TsTabletCamera.GetState()
    if not camera_state.active then
        return false, "camera_not_active"
    end
    local owner_resource, owner_error = claim_camera()
    if not owner_resource then
        return false, owner_error
    end

    if camera_state.frozen ~= frozen then
        TsTabletCamera.ToggleFrozen()
        camera_state = TsTabletCamera.GetState()
    end
    return true, camera_state
end

local function release_camera()
    local owner_resource, owner_error = verify_camera_owner()
    if not owner_resource then
        return false, owner_error
    end
    if camera_owner_resource == owner_resource then
        release_camera_state()
    end
    return true
end

exports("GetApiCapabilities", get_api_capabilities)
exports("IsApiReady", is_api_ready)

exports("TogglePhone", TsTabletClient.Toggle)
exports("GetPhoneState", TsTabletClient.GetState)
exports("GetEquippedPhoneNumber", TsTabletClient.GetEquippedPhoneNumber)

exports("OpenApp", TsTabletNavigation.Open)
exports("CloseApp", TsTabletNavigation.Close)
exports("GetNavigationState", TsTabletNavigation.GetState)
exports("GetCurrentApp", TsTabletNavigation.GetCurrent)
exports("IsAppDataLoaded", TsTabletNavigation.IsDataLoaded)
exports("IsAppInstalled", TsTabletNavigation.IsInstalled)

exports("Dial", TsTabletCalls.Dial)
exports("AnswerCall", TsTabletCalls.Answer)
exports("DeclineCall", TsTabletCalls.Decline)
exports("HangupCall", TsTabletCalls.Hangup)
exports("TerminateCall", TsTabletCalls.Terminate)
exports("GetActiveCall", TsTabletCalls.GetActive)
exports("IsInCall", TsTabletCalls.IsActive)

exports("GetCameraState", TsTabletCamera.GetState)
exports("SetFlashlight", set_flashlight)
exports("SetSelfieCamera", set_selfie_camera)
exports("EnableWalkableCamera", enable_walkable_camera)
exports("DisableWalkableCamera", disable_walkable_camera)
exports("SetCameraFrozen", set_camera_frozen)
exports("ToggleCameraFrozen", toggle_camera_frozen)
exports("ReleaseCamera", release_camera)

exports("SetPhoneGameInputEnabled", set_phone_game_input_enabled)

-- Eigen app-exports die ook naar de telefoon gaan (Config.CustomApps.PhoneSync), zie
-- TsTabletApps.NativeMirror in source/bridge/phones/client/core.lua.
local function export_mirrored(export_name)
    local handler = custom_app_api[export_name]
    exports(export_name, function(...)
        local owner_resource = GetInvokingResource()
        local results = table.pack(handler(...))
        local mirror = TsTabletApps.NativeMirror
        if owner_resource and type(mirror) == "function" then
            local success, mirrored = pcall(mirror, export_name, owner_resource, results, ...)
            if not success then
                Bridge.Debug("error", "[ts_tablet] Mirroring %s to the phone failed: %s",
                    export_name, tostring(mirrored))
            elseif type(mirrored) == "table" then
                results = mirrored
            end
        end
        return table.unpack(results, 1, results.n)
    end)
end

export_mirrored("AddCustomApp")
exports("AddCustomAppFromAdapter", custom_app_api.AddCustomAppFromAdapter)
exports("CloseActiveCustomAppFromAdapter", custom_app_api.CloseActiveCustomAppFromAdapter)
export_mirrored("CloseCustomApp")
exports("CloseCustomAppFromAdapter", custom_app_api.CloseCustomAppFromAdapter)
exports("GetCustomAppCapabilities", custom_app_api.GetCustomAppCapabilities)
export_mirrored("OpenCustomApp")
exports("OpenCustomAppFromAdapter", custom_app_api.OpenCustomAppFromAdapter)
export_mirrored("RemoveCustomApp")
exports("RemoveCustomAppFromAdapter", custom_app_api.RemoveCustomAppFromAdapter)
export_mirrored("SendAppMessage")
export_mirrored("SendCustomAppMessage")
exports("SendCustomAppMessageFromAdapter", custom_app_api.SendCustomAppMessageFromAdapter)
export_mirrored("SendCustomAppNotification")
exports(
    "SendCustomAppNotificationFromAdapter",
    custom_app_api.SendCustomAppNotificationFromAdapter
)
export_mirrored("UpdateCustomApp")
exports("UpdateCustomAppFromAdapter", custom_app_api.UpdateCustomAppFromAdapter)

AddEventHandler("onClientResourceStop", function(resource_name)
    if resource_name == camera_owner_resource then
        release_camera_state()
    end
end)

TriggerEvent("ts_tablet:client:apiReady", TsTabletPublicApi.Version)
