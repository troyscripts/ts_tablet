--[[
    Apps die zich rechtstreeks bij de telefoon aanmelden, ook op de tablet.

    Scripts die alleen voor sky_phone zijn gemaakt (bijvoorbeeld de speedcam-app van sky_policejob
    of jc_gym_app_sky) roepen exports['sky_phone']:AddCustomApp(...) aan. De tablet neemt die
    exports per app over (zie source/bridge/phones/shared.lua) en doet dan twee dingen:
    - de app op de tablet zetten, met het script als eigenaar;
    - de app via de adapter-exports ook op de telefoon zetten (ts_tablet moet daarvoor in
      CustomApps.TrustedAdapters van de telefoon staan, net als voor de bestaande spiegeling).

    Ging de eerste aanmelding toch direct naar de telefoon, dan heeft de telefoon die app al als
    eigen app. De tablet pakt de app op bij een nieuw startsignaal en geeft de exports van dat script
    daarna terug aan de telefoon, zodat de telefoon altijd blijft werken zoals zonder tablet.

    Serverberichten (exports['sky_phone']:SendCustomAppMessage op de server) gaan als net-event naar
    de telefoon; de tablet luistert mee en geeft ze door aan zijn eigen kopie van de app.

    Aan/uit: Custom Apps -> Apps delen met telefoon (Config.CustomApps.PhoneSync.Enabled).
]]

local client = TsTabletCompatibilityClient
local api = TsTabletApps and TsTabletApps.ClientPublicApi
local debug_custom_app = TsTabletApps and TsTabletApps.Debug or function() end

if type(client) ~= "table" or type(client.CallPhone) ~= "function" or type(client.LocalCore) ~= "table"
    or type(api) ~= "table" then
    error("[ts_tablet] Native phone app bridge initialized before the phone compatibility core.")
end

local local_core = client.LocalCore

-- Adapter-export van de telefoon per overgenomen export.
local PHONE_ADAPTER_EXPORT = {
    AddCustomApp = "AddCustomAppFromAdapter",
    UpdateCustomApp = "UpdateCustomAppFromAdapter",
    RemoveCustomApp = "RemoveCustomAppFromAdapter",
    SendCustomAppMessage = "SendCustomAppMessageFromAdapter",
    SendAppMessage = "SendCustomAppMessageFromAdapter",
    SendCustomAppNotification = "SendCustomAppNotificationFromAdapter",
    OpenCustomApp = "OpenCustomAppFromAdapter",
    CloseCustomApp = "CloseCustomAppFromAdapter",
}

-- native_apps[app_id] = eigenaar, voor apps die via de eigen exports van de telefoon binnenkwamen.
local native_apps = {}

local function app_id_from(export_name, first_argument)
    if export_name == "AddCustomApp" or export_name == "UpdateCustomApp" then
        return type(first_argument) == "table" and first_argument.id or nil
    end
    return first_argument
end

local function track(export_name, owner_resource, app_id)
    if type(app_id) ~= "string" then
        return
    end
    if export_name == "AddCustomApp" or export_name == "UpdateCustomApp" then
        native_apps[app_id] = owner_resource
    elseif export_name == "RemoveCustomApp" then
        native_apps[app_id] = nil
    end
end

local function on_tablet(export_name, ...)
    local result = table.pack(pcall(api[export_name], ...))
    if not result[1] then
        return { n = 2, false, tostring(result[2]) }
    end
    local tablet_result = table.pack(table.unpack(result, 2, result.n))
    -- Meldt een app zich opnieuw aan (bijvoorbeeld na een startsignaal), dan bijwerken.
    if export_name == "AddCustomApp" and not tablet_result[1] and tablet_result[2] == "duplicate_app_id" then
        local updated = table.pack(pcall(api.UpdateCustomApp, ...))
        if updated[1] then
            tablet_result = table.pack(table.unpack(updated, 2, updated.n))
        end
    end
    return tablet_result
end

local function on_phone(export_name, owner_resource, ...)
    local phone_result = table.pack(client.CallPhone(PHONE_ADAPTER_EXPORT[export_name], owner_resource, ...))
    if export_name == "AddCustomApp" and not phone_result[1] and phone_result[2] == "duplicate_app_id" then
        phone_result = table.pack(client.CallPhone("UpdateCustomAppFromAdapter", owner_resource, ...))
    end
    return phone_result
end

local function handle(export_name, ...)
    local phone_resource = TsTabletCompatibility.GetPhoneResource()
    local owner_resource = GetInvokingResource()
    if not owner_resource then
        return false, "invalid_owner"
    end

    -- Tablet: de eigenaar is het script dat de telefoon-export aanriep (GetInvokingResource).
    local tablet_result = on_tablet(export_name, ...)
    if tablet_result[1] then
        track(export_name, owner_resource, app_id_from(export_name, (...)))
    end

    local phone_result = on_phone(export_name, owner_resource, ...)
    local phone_owns_app = not phone_result[1]
        and (phone_result[2] == "app_adapter_mismatch" or phone_result[2] == "phone_sync_disabled")
    if phone_owns_app then
        -- De telefoon heeft deze app rechtstreeks van het script (of delen staat uit):
        -- vanaf nu praat dit script weer direct met de telefoon.
        debug_custom_app(
            "phone-native",
            "return exports owner=%s export=%s phone_error=%s",
            owner_resource,
            export_name,
            tostring(phone_result[2])
        )
        TsTabletCompatibility.ReturnExportsToProvider(owner_resource, phone_resource)
        if export_name == "AddCustomApp" or export_name == "UpdateCustomApp" then
            -- De telefoon heeft de app al; voor het script is de aanmelding gelukt.
            return true
        end
    end

    debug_custom_app(
        "phone-native",
        "%s owner=%s tablet=%s/%s phone=%s/%s",
        export_name,
        owner_resource,
        tostring(tablet_result[1]),
        tostring(tablet_result[2]),
        tostring(phone_result[1]),
        tostring(phone_result[2])
    )

    -- Het antwoord van de telefoon telt voor het script, net als zonder tablet.
    if phone_result[1] then
        return table.unpack(phone_result, 1, phone_result.n)
    end
    if tablet_result[1] then
        return table.unpack(tablet_result, 1, tablet_result.n)
    end
    return table.unpack(phone_result, 1, phone_result.n)
end

local registered_phones = {}

local function register_phone(phone_resource)
    if type(phone_resource) ~= "string" or phone_resource == "" or phone_resource == GetCurrentResourceName()
        or registered_phones[phone_resource] then
        return
    end
    registered_phones[phone_resource] = true

    for export_name in pairs(PHONE_ADAPTER_EXPORT) do
        TsTabletCompatibility.RegisterExportAlias(phone_resource, export_name, function(...)
            if phone_resource ~= TsTabletCompatibility.GetPhoneResource() then
                -- Andere telefoon ingesteld: dit script hoort weer bij de oude telefoon.
                TsTabletCompatibility.ReturnExportsToProvider(GetInvokingResource(), phone_resource)
                return false, "phone_changed"
            end
            return handle(export_name, ...)
        end)
    end

    -- Serverberichten voor de telefoon-app ook aan de tablet-kopie geven.
    RegisterNetEvent(phone_resource .. ":custom-app:message", function(owner_resource, app_id, payload)
        if source ~= 65535 then
            return
        end
        if phone_resource ~= TsTabletCompatibility.GetPhoneResource()
            or not TsTabletCompatibility.IsPhoneSyncEnabled()
            or type(app_id) ~= "string" or native_apps[app_id] ~= owner_resource then
            return
        end
        local success, message_error = local_core.SendMessage(owner_resource, app_id, payload)
        if not success and message_error ~= "app_not_active" and message_error ~= "phone_closed" then
            debug_custom_app(
                "phone-native",
                "server message id=%s owner=%s error=%s",
                app_id,
                tostring(owner_resource),
                tostring(message_error)
            )
        end
    end)
end

register_phone(TsTabletCompatibility.GetPhoneResource())

local applied = {
    enabled = TsTabletCompatibility.IsPhoneSyncEnabled(),
    phone = TsTabletCompatibility.GetPhoneResource(),
}

AddEventHandler("ts_tablet:configurator:updated", function()
    local enabled, phone_resource = TsTabletCompatibility.IsPhoneSyncEnabled(), TsTabletCompatibility.GetPhoneResource()
    local previous = applied
    if previous.enabled == enabled and previous.phone == phone_resource then
        return
    end
    applied = { enabled = enabled, phone = phone_resource }

    if previous.phone ~= phone_resource or not enabled then
        -- Scripts van de oude telefoon (of met delen uit) weer direct met die telefoon laten praten.
        -- Hun tablet-kopie blijft staan tot het script of de tablet herstart.
        TsTabletCompatibility.ReturnAllExportsToProvider(previous.phone)
    end
    if enabled then
        register_phone(phone_resource)
    end
end)

AddEventHandler("onClientResourceStop", function(resource_name)
    for app_id, owner_resource in pairs(native_apps) do
        if owner_resource == resource_name then
            native_apps[app_id] = nil
        end
    end
end)
