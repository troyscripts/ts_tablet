TsTabletCompatibilityClient = {}

local RESOURCE_NAME = GetCurrentResourceName()
local providers = TsTabletCompatibility.Providers
local compatibility_core = TsTabletApps.CompatibilityCore
local debug_custom_app = TsTabletApps.Debug or function() end
local provider_apps = {}

if type(providers) ~= "table" or type(compatibility_core) ~= "table" then
    error("[ts_tablet] Phone compatibility client core initialized before its shared dependencies.")
end
if type(TsTabletClient) ~= "table"
    or type(TsTabletCalls) ~= "table"
    or type(TsTabletCamera) ~= "table"
    or type(TsTabletNotifications) ~= "table"
then
    error("[ts_tablet] Phone compatibility client core initialized before the neutral client modules.")
end

TsTabletCompatibilityClient.ResourceName = RESOURCE_NAME
TsTabletCompatibilityClient.Providers = providers
TsTabletCompatibilityClient.Core = compatibility_core
TsTabletCompatibilityClient.Phone = TsTabletClient
TsTabletCompatibilityClient.Calls = TsTabletCalls
TsTabletCompatibilityClient.Camera = TsTabletCamera
TsTabletCompatibilityClient.Notifications = TsTabletNotifications
TsTabletCompatibilityClient.Debug = debug_custom_app

function TsTabletCompatibilityClient.TrackProviderApp(provider, owner_resource, definition, vendor_data)
    provider_apps[definition.id] = {
        definition = definition,
        owner_resource = owner_resource,
        provider = provider,
        vendor_data = vendor_data,
    }
end

function TsTabletCompatibilityClient.GetCallingResource(export_name)
    local owner_resource = GetInvokingResource()
    if owner_resource then
        return owner_resource
    end

    Bridge.Debug(
        "warn",
        "[%s] %s rejected: the export must be called by another resource.",
        RESOURCE_NAME,
        export_name
    )
    return nil, "invalid_owner"
end

function TsTabletCompatibilityClient.CopyRecordData(value)
    if type(value) ~= "table" then
        return nil
    end

    local copied = {}
    for key, nested_value in pairs(value) do
        copied[key] = nested_value
    end
    return copied
end

function TsTabletCompatibilityClient.RegisterProviderApp(provider, owner_resource, definition, vendor_data)
    local app_id = definition.id
    local existing = provider_apps[app_id]
    debug_custom_app(
        "provider",
        "registration requested provider=%s id=%s owner=%s operation=%s",
        tostring(provider),
        tostring(app_id),
        tostring(owner_resource),
        existing and "update" or "add"
    )
    if existing and (existing.owner_resource ~= owner_resource or existing.provider ~= provider) then
        debug_custom_app(
            "provider",
            "registration rejected provider=%s id=%s owner=%s existing_provider=%s existing_owner=%s error=duplicate_app_id",
            tostring(provider),
            tostring(app_id),
            tostring(owner_resource),
            tostring(existing.provider),
            tostring(existing.owner_resource)
        )
        return false, "duplicate_app_id"
    end

    local success, error_message
    if existing then
        success, error_message = compatibility_core.Update(owner_resource, definition)
    else
        success, error_message = compatibility_core.Add(owner_resource, definition)
    end
    if success then
        TsTabletCompatibilityClient.TrackProviderApp(provider, owner_resource, definition, vendor_data)
    end
    debug_custom_app(
        "provider",
        "registration result provider=%s id=%s owner=%s success=%s error=%s",
        tostring(provider),
        tostring(app_id),
        tostring(owner_resource),
        tostring(success),
        tostring(error_message)
    )
    return success, error_message
end

function TsTabletCompatibilityClient.GetProviderApp(owner_resource, app_id, allowed_providers)
    if type(app_id) ~= "string" then
        return nil, "invalid_app_id"
    end

    local record = provider_apps[app_id]
    if not record then
        return nil, "app_not_found"
    end
    if record.owner_resource ~= owner_resource then
        return nil, "app_owner_mismatch"
    end
    if allowed_providers and not allowed_providers[record.provider] then
        return nil, "app_provider_mismatch"
    end
    return record
end

function TsTabletCompatibilityClient.FindProviderApp(app_id)
    return provider_apps[app_id]
end

function TsTabletCompatibilityClient.GetProviderApps(provider)
    local app_ids = {}
    for app_id, record in pairs(provider_apps) do
        if record.provider == provider then
            app_ids[#app_ids + 1] = app_id
        end
    end
    table.sort(app_ids)

    local records = {}
    for index = 1, #app_ids do
        records[index] = provider_apps[app_ids[index]]
    end
    return records
end

function TsTabletCompatibilityClient.RemoveProviderApp(owner_resource, app_id, allowed_providers)
    local record, record_error = TsTabletCompatibilityClient.GetProviderApp(
        owner_resource,
        app_id,
        allowed_providers
    )
    if not record then
        return false, record_error
    end

    return compatibility_core.Remove(owner_resource, app_id)
end

function TsTabletCompatibilityClient.FormatNumber(phone_number)
    return TsTabletSimNumber.Format(phone_number, Config.Sim.NumberGroups)
end

AddEventHandler("ts_tablet:client:customAppRemoved", function(owner_resource, app_id)
    local record = provider_apps[app_id]
    if record and record.owner_resource == owner_resource then
        provider_apps[app_id] = nil
    end
end)

--[[
    Telefoon-spiegel.
    ts_tablet start na sky_phone en neemt daardoor de compat-exports (lb-phone, 17mov_Phone,
    high-phone, qs-smartphone, yseries) over. Zodat apps ook op de telefoon komen, geeft de tablet
    elke app-registratie door via de adapter-exports van de telefoon, met de echte eigenaar.

    Aan/uit en de naam van de telefoon staan in de ingame config:
    Custom Apps -> Apps delen met telefoon (Config.CustomApps.PhoneSync). Een wijziging werkt
    meteen: uitzetten haalt de gedeelde apps van de telefoon, aanzetten zet ze er weer op.

    Vereist: ts_tablet = true in CustomApps.TrustedAdapters van de telefoon (ingame config van de telefoon).
]]
local BENIGN_PHONE_ERRORS = {
    -- De app staat al op de telefoon via een eigen koppeling van het script (bv. lb-phone-compat).
    app_adapter_mismatch = true,
    app_not_active = true,
    app_not_found = true,
    duplicate_app_id = true,
    phone_closed = true,
    phone_not_started = true,
    phone_sync_disabled = true,
}
local untrusted_warning_shown = {}

local function sync_enabled()
    return TsTabletCompatibility.IsPhoneSyncEnabled()
end

local function current_phone()
    return TsTabletCompatibility.GetPhoneResource()
end

-- Roept een export aan op een vaste telefoon-resource, ook als delen uit staat (nodig om op te ruimen).
local function call_phone_resource(phone_resource, export_name, ...)
    if not phone_resource or phone_resource == RESOURCE_NAME then
        return false, "phone_not_started"
    end
    if GetResourceState(phone_resource) ~= "started" then
        return false, "phone_not_started"
    end
    local ok, success, error_message = pcall(function(...)
        return exports[phone_resource][export_name](nil, ...)
    end, ...)
    if not ok then
        return false, tostring(success)
    end
    if success then
        return true
    end

    if error_message == "untrusted_adapter" then
        if not untrusted_warning_shown[phone_resource] then
            untrusted_warning_shown[phone_resource] = true
            Bridge.Debug(
                "warn",
                "[%s] %s weigert apps van de tablet: zet '%s' op true in CustomApps.TrustedAdapters van %s (ingame config van de telefoon). Wil je geen gedeelde apps, zet dan in de tablet Custom Apps -> Apps delen met telefoon -> Enabled uit.",
                RESOURCE_NAME,
                phone_resource,
                RESOURCE_NAME,
                phone_resource
            )
        end
    elseif not BENIGN_PHONE_ERRORS[error_message] then
        Bridge.Debug(
            "warn",
            "[%s] %s:%s gaf een fout: %s.",
            RESOURCE_NAME,
            phone_resource,
            export_name,
            tostring(error_message)
        )
    end
    debug_custom_app("phone-mirror", "%s:%s result=false error=%s", phone_resource, export_name, tostring(error_message))
    return false, error_message
end

-- Roept de telefoon aan volgens de ingame config (niets doen als delen uit staat).
local function call_phone(export_name, ...)
    if not sync_enabled() then
        return false, "phone_sync_disabled"
    end
    return call_phone_resource(current_phone(), export_name, ...)
end

-- Eerst bijwerken, pas toevoegen als de telefoon de app nog niet kent. Zo meldt de
-- telefoon geen "Rejected duplicate custom app" voor apps die het script daar zelf al
-- heeft aangemeld; die geven app_adapter_mismatch en blijven op de telefoon zoals ze zijn.
local function mirror_update(owner_resource, definition)
    local success, error_message = call_phone("UpdateCustomAppFromAdapter", owner_resource, definition)
    if not success and error_message == "app_not_found" then
        return call_phone("AddCustomAppFromAdapter", owner_resource, definition)
    end
    if not success and error_message == "app_adapter_mismatch" then
        return true
    end
    return success, error_message
end

local mirror_add = mirror_update

local function mirror_all()
    for _, record in pairs(provider_apps) do
        if GetResourceState(record.owner_resource) == "started" then
            mirror_add(record.owner_resource, record.definition)
        end
    end
end

local function unmirror_all(phone_resource)
    for app_id, record in pairs(provider_apps) do
        call_phone_resource(phone_resource, "RemoveCustomAppFromAdapter", record.owner_resource, app_id)
    end
end

local local_core = {}
for name, fn in pairs(compatibility_core) do
    local_core[name] = fn
end

-- Registratie: eerst de tablet, bij succes ook de telefoon. Het resultaat van de tablet telt.
local function wrap_registration(name, mirror, definition_index)
    local original = local_core[name]
    if type(original) ~= "function" then
        return
    end
    compatibility_core[name] = function(...)
        local success, error_message = original(...)
        if success then
            local arguments = table.pack(...)
            mirror(arguments[1], arguments[definition_index])
        end
        return success, error_message
    end
end

wrap_registration("Add", mirror_add, 2)
wrap_registration("Update", mirror_update, 2)
wrap_registration("AddServerAuthorized", mirror_add, 3)
wrap_registration("UpdateServerAuthorized", mirror_update, 3)

local function wrap_remove(name, app_id_index)
    local original = local_core[name]
    if type(original) ~= "function" then
        return
    end
    compatibility_core[name] = function(...)
        local arguments = table.pack(...)
        call_phone("RemoveCustomAppFromAdapter", arguments[1], arguments[app_id_index])
        return original(...)
    end
end

wrap_remove("Remove", 2)
wrap_remove("RemoveServerAuthorized", 3)

-- Berichten / openen / sluiten: naar het toestel waar de app actief is. Lukt het op
-- één van beide, dan is de aanroep geslaagd.
local function wrap_device_action(name, phone_export)
    local original = local_core[name]
    if type(original) ~= "function" then
        return
    end
    compatibility_core[name] = function(...)
        local success, error_message = original(...)
        local phone_success, phone_error = call_phone(phone_export, ...)
        if success or phone_success then
            return true
        end
        if BENIGN_PHONE_ERRORS[error_message] and not BENIGN_PHONE_ERRORS[phone_error] then
            return false, phone_error
        end
        return false, error_message
    end
end

wrap_device_action("SendMessage", "SendCustomAppMessageFromAdapter")
wrap_device_action("Open", "OpenCustomAppFromAdapter")
wrap_device_action("Close", "CloseCustomAppFromAdapter")
wrap_device_action("CloseActive", "CloseActiveCustomAppFromAdapter")

-- Telefoon (her)start: alle apps die de tablet kent opnieuw doorgeven.
AddEventHandler("onClientResourceStart", function(resource_name)
    if not sync_enabled() or resource_name ~= current_phone() then
        return
    end
    CreateThread(function()
        Wait(1000)
        if sync_enabled() and resource_name == current_phone() then
            mirror_all()
        end
    end)
end)

-- Ingame config gewijzigd: delen aan/uit of andere telefoon-resource meteen toepassen.
local applied_sync = { enabled = sync_enabled(), phone = current_phone() }

AddEventHandler("ts_tablet:configurator:updated", function()
    local enabled, phone_resource = sync_enabled(), current_phone()
    local previous = applied_sync
    if previous.enabled == enabled and previous.phone == phone_resource then
        return
    end
    applied_sync = { enabled = enabled, phone = phone_resource }

    if previous.enabled then
        -- Oude telefoon opruimen (delen uitgezet, of naar een andere telefoon verhuisd).
        unmirror_all(previous.phone)
    end
    if enabled then
        untrusted_warning_shown[phone_resource] = nil
        mirror_all()
    end
    debug_custom_app(
        "phone-mirror",
        "config changed enabled=%s phone=%s (was enabled=%s phone=%s)",
        tostring(enabled),
        tostring(phone_resource),
        tostring(previous.enabled),
        tostring(previous.phone)
    )
end)

--[[
    Apps die zich rechtstreeks bij de tablet aanmelden (exports['ts_tablet']:AddCustomApp ...)
    ook op de telefoon zetten, met het script als eigenaar. Zo kan een script dat alleen één
    telefoon-resource kent (bijvoorbeeld jc_gym_app_sky met Config.PhoneResourceName) naar
    ts_tablet wijzen en toch op beide toestellen staan.
    Het antwoord van de tablet telt; alleen berichten/openen/sluiten slagen ook als het op de
    telefoon lukt (de app kan daar open staan).
]]
local NATIVE_DEVICE_ACTIONS = {
    SendAppMessage = "SendCustomAppMessageFromAdapter",
    SendCustomAppMessage = "SendCustomAppMessageFromAdapter",
    SendCustomAppNotification = "SendCustomAppNotificationFromAdapter",
    OpenCustomApp = "OpenCustomAppFromAdapter",
    CloseCustomApp = "CloseCustomAppFromAdapter",
}

TsTabletApps.NativeMirror = function(export_name, owner_resource, results, ...)
    if export_name == "AddCustomApp" or export_name == "UpdateCustomApp" then
        local definition = ...
        if not results[1] or type(definition) ~= "table" or type(definition.id) ~= "string" then
            return nil
        end
        provider_apps[definition.id] = {
            definition = definition,
            owner_resource = owner_resource,
            provider = "native",
        }
        if export_name == "AddCustomApp" then
            mirror_add(owner_resource, definition)
        else
            mirror_update(owner_resource, definition)
        end
        return nil
    end

    if export_name == "RemoveCustomApp" then
        local app_id = ...
        call_phone("RemoveCustomAppFromAdapter", owner_resource, app_id)
        return nil
    end

    local phone_export = NATIVE_DEVICE_ACTIONS[export_name]
    if not phone_export then
        return nil
    end
    local phone_success = call_phone(phone_export, owner_resource, ...)
    if phone_success and not results[1] then
        return { n = 1, true }
    end
    return nil
end
