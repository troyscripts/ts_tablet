--[[
    Serverkant van apps die zich rechtstreeks bij de telefoon aanmelden (zie
    source/bridge/phones/client/sky_native.lua).

    Zulke scripts registreren hun server-policy (rechten, opslag, winkelprijs) met
    exports['sky_phone']:AddCustomAppPolicy(...). Heeft de tablet zelf geen policy voor een app,
    dan leent hij die van de telefoon. Zo werken opslag, rechten en toegang ook op de tablet,
    zonder de telefoon of het script aan te passen. Eigen tablet-policies gaan altijd voor.
]]

local RESOURCE_NAME = GetCurrentResourceName()
local get_local_policy = TsTabletApps and TsTabletApps.GetPolicy
local has_local_permission = TsTabletApps and TsTabletApps.HasPermission

if type(get_local_policy) ~= "function" or type(has_local_permission) ~= "function" then
    error("[ts_tablet] Native phone policy bridge initialized before the custom app policy API.")
end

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

local function phone_policy(app_id)
    local phone_resource = sharing_phone()
    if not phone_resource or type(app_id) ~= "string" then
        return nil
    end
    local success, policy = pcall(function()
        return exports[phone_resource]:GetCustomAppPolicy(app_id)
    end)
    if not success or type(policy) ~= "table" or policy.id ~= app_id
        or type(policy.ownerResource) ~= "string" then
        return nil
    end
    if type(policy.permissions) ~= "table" then
        policy.permissions = {}
    end
    if type(policy.store) ~= "table" then
        policy.store = {}
    end
    return policy
end

TsTabletApps.GetPolicy = function(app_id)
    local policy = get_local_policy(app_id)
    if policy ~= nil then
        return policy
    end
    return phone_policy(app_id)
end

TsTabletApps.HasPermission = function(app_id, permission)
    if get_local_policy(app_id) ~= nil then
        return has_local_permission(app_id, permission)
    end
    local phone_resource = sharing_phone()
    if not phone_resource then
        return has_local_permission(app_id, permission)
    end
    local success, allowed = pcall(function()
        return exports[phone_resource]:HasCustomAppPermission(app_id, permission)
    end)
    return success and allowed == true
end
