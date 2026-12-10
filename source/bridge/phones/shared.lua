TsTabletCompatibility = {}

-- De telefoon waar ts_tablet naast draait (start vóór de tablet). App-registraties worden
-- naar deze telefoon gespiegeld, zie source/bridge/phones/client/core.lua.
-- Instelbaar in de ingame config: Custom Apps -> Apps delen met telefoon (Config.CustomApps.PhoneSync).
-- Altijd via de functies hieronder lezen: de ingame config kan tijdens het spel wijzigen.
local DEFAULT_PHONE_RESOURCE = "sky_phone"

local function phone_sync_config()
    local custom_apps = Config and Config.CustomApps
    local sync = type(custom_apps) == "table" and custom_apps.PhoneSync or nil
    return type(sync) == "table" and sync or {}
end

function TsTabletCompatibility.GetPhoneResource()
    local configured = phone_sync_config().PhoneResource
    if type(configured) == "string" then
        configured = configured:match("^%s*(.-)%s*$")
        if configured ~= "" then
            return configured
        end
    end
    local convar = GetConvar("ts_tablet:phoneResource", "")
    if convar ~= "" then
        return convar
    end
    return DEFAULT_PHONE_RESOURCE
end

function TsTabletCompatibility.IsPhoneSyncEnabled()
    return phone_sync_config().Enabled ~= false
end

-- Oude naam, alleen voor code die het veld nog leest. Gebruik GetPhoneResource().
TsTabletCompatibility.PhoneResource = TsTabletCompatibility.GetPhoneResource()

--[[
    Verdeling van de compat-exports als telefoon en tablet samen draaien (alleen ts_tablet, sky_phone
    blijft ongewijzigd).
    FiveM vraagt bij exports['lb-phone']:AddCustomApp(...) aan alle resources wie de export afhandelt;
    de laatste die antwoordt wint, en die volgorde hangt af van de resource-namen, niet van de
    startvolgorde. Daarom:
    - Niet-app-exports (meldingen, bellen, openen, nummers): de tablet antwoordt niet zolang de telefoon
      draait, dus ze gaan altijd naar de telefoon.
    - APP-exports (lijst hieronder): de tablet onthoudt wie de export opvraagt en zet hem een tik later
      voor die resource alsnog op de tablet (TakeOverAppExport). Elke volgende aanroep komt dan bij de
      tablet, die de app doorzet naar de telefoon.
    - Ging de eerste app-aanmelding al naar de telefoon, dan geeft de tablet de startsignalen van die
      telefoon opnieuw (ReplayStartSignals), zodat apps zich opnieuw aanmelden, nu via de tablet.
      Meldt een app zich daarna nog niet aan, dan staat er een melding in F8.
]]
TsTabletCompatibility.AppExports = {
    ["lb-phone"] = { AddCustomApp = true, RemoveCustomApp = true, SendCustomAppMessage = true },
    ["17mov_Phone"] = { AddApplication = true, RemoveApplication = true, SendAppMessage = true },
    ["high-phone"] = { addApplication = true, sendAppNui = true },
    ["qs-smartphone"] = {
        addCustomApp = true,
        addCustomAppsBatch = true,
        updateCustomApp = true,
        removeCustomApp = true,
        getCustomApps = true,
    },
    ["yseries"] = { AddCustomApp = true, RemoveCustomApp = true, SendAppMessage = true },
}

--[[
    Eigen app-exports van de telefoon (sky_phone). Scripts die alleen voor sky_phone zijn gemaakt
    (zoals de speedcam-app van sky_policejob of jc_gym_app_sky) melden zich direct aan met
    exports['sky_phone']:AddCustomApp(...). De tablet neemt deze exports per app over, net als de
    compat-exports, en zet de app op de tablet en via de adapter-exports ook op de telefoon.
    Lukt dat niet (de eerste aanmelding ging direct naar de telefoon en de app meldt zich niet
    opnieuw aan via de tablet), dan geeft de tablet de exports van die app terug aan de telefoon,
    zodat de telefoon altijd blijft werken. Zie source/bridge/phones/client/sky_native.lua.
]]
TsTabletCompatibility.NativePhoneExports = {
    AddCustomApp = true,
    UpdateCustomApp = true,
    RemoveCustomApp = true,
    SendCustomAppMessage = true,
    SendAppMessage = true,
    SendCustomAppNotification = true,
    OpenCustomApp = true,
    CloseCustomApp = true,
}

function TsTabletCompatibility.IsNativePhoneExport(resource_name, export_name)
    if TsTabletCompatibility.NativePhoneExports[export_name] ~= true then
        return false
    end
    local phone_resource = TsTabletCompatibility.GetPhoneResource()
    return phone_resource ~= GetCurrentResourceName() and resource_name == phone_resource
end

function TsTabletCompatibility.IsAppExport(resource_name, export_name)
    if TsTabletCompatibility.IsNativePhoneExport(resource_name, export_name) then
        return true
    end
    local exports_of_provider = TsTabletCompatibility.AppExports[resource_name]
    return exports_of_provider ~= nil and exports_of_provider[export_name] == true
end

local function phone_handles_export(resource_name, export_name)
    if TsTabletCompatibility.IsAppExport(resource_name, export_name) then
        return false
    end
    local phone_resource = TsTabletCompatibility.GetPhoneResource()
    if phone_resource == GetCurrentResourceName() then
        return false
    end
    local state = GetResourceState(phone_resource)
    return state == "started" or state == "starting"
end

local excluding_self = {}

local function export_event_name(resource_name, export_name)
    return ("__cfx_export_%s_%s"):format(resource_name, export_name)
end

-- Telt de providers van een compat-export behalve de tablet zelf.
function TsTabletCompatibility.CountOtherProviders(resource_name, export_name)
    local event_name = export_event_name(resource_name, export_name)
    local count = 0
    excluding_self[event_name] = true
    pcall(TriggerEvent, event_name, function()
        count = count + 1
    end)
    excluding_self[event_name] = nil
    return count
end

--[[ Overname van app-exports (zie de uitleg bovenaan). ]]
local IS_SERVER = IsDuplicityVersion()
local RESOURCE_NAME = GetCurrentResourceName()

-- Exports waarmee een app zich aanmeldt: ging zo'n eerste aanroep naar de telefoon, dan opnieuw laten aanmelden.
local REGISTRATION_EXPORTS = {
    ["lb-phone"] = { AddCustomApp = true },
    ["17mov_Phone"] = { AddApplication = true },
    ["high-phone"] = { addApplication = true },
    ["qs-smartphone"] = { addCustomApp = true, addCustomAppsBatch = true },
    ["yseries"] = { AddCustomApp = true },
}

local function is_registration_export(resource_name, export_name)
    if TsTabletCompatibility.IsNativePhoneExport(resource_name, export_name) then
        return export_name == "AddCustomApp"
    end
    local registration = REGISTRATION_EXPORTS[resource_name]
    return registration ~= nil and registration[export_name] == true
end

-- tablet_calls[aanvrager][provider:export] = true zodra die aanroep bij de tablet binnenkwam.
local tablet_calls = {}
local replay_state = {}
local pending_checks = {}

-- export_setters[aanvrager][provider][export] = set_callback van de export-cache van die aanvrager.
-- returned_callers[provider][aanvrager] = true: die exports zijn teruggegeven aan de provider.
local export_setters = {}
local returned_callers = {}

local function remember_setter(caller, resource_name, export_name, set_callback)
    local by_provider = export_setters[caller]
    if not by_provider then
        by_provider = {}
        export_setters[caller] = by_provider
    end
    by_provider[resource_name] = by_provider[resource_name] or {}
    by_provider[resource_name][export_name] = set_callback
end

local function is_returned(resource_name, caller)
    local callers = returned_callers[resource_name]
    return callers ~= nil and callers[caller] == true
end

-- De echte export-functie van een andere resource ophalen (de tablet zelf telt niet mee).
local function capture_provider_export(resource_name, export_name)
    local event_name = export_event_name(resource_name, export_name)
    local captured = nil
    excluding_self[event_name] = true
    pcall(TriggerEvent, event_name, function(exported_function)
        captured = exported_function
    end)
    excluding_self[event_name] = nil
    return captured
end

-- Zet alle overgenomen exports van `caller` voor `resource_name` terug naar de echte provider.
-- Vanaf dan praat die aanvrager weer rechtstreeks met de provider (bijvoorbeeld sky_phone).
function TsTabletCompatibility.ReturnExportsToProvider(caller, resource_name)
    if type(caller) ~= "string" or type(resource_name) ~= "string" then
        return
    end
    returned_callers[resource_name] = returned_callers[resource_name] or {}
    returned_callers[resource_name][caller] = true

    local setters = export_setters[caller] and export_setters[caller][resource_name] or nil
    if not setters then
        return
    end
    for export_name, set_callback in pairs(setters) do
        local provider_function = capture_provider_export(resource_name, export_name)
        if provider_function then
            pcall(set_callback, provider_function)
        end
    end
    export_setters[caller][resource_name] = nil
    if TsTabletApps and TsTabletApps.Debug then
        TsTabletApps.Debug("provider", "returned exports caller=%s provider=%s", caller, resource_name)
    end
end

-- Alle aanvragers van `resource_name` teruggeven (bijvoorbeeld als delen met de telefoon uitgaat).
function TsTabletCompatibility.ReturnAllExportsToProvider(resource_name)
    local callers = {}
    for caller, by_provider in pairs(export_setters) do
        if by_provider[resource_name] then
            callers[#callers + 1] = caller
        end
    end
    for index = 1, #callers do
        TsTabletCompatibility.ReturnExportsToProvider(callers[index], resource_name)
    end
end

function TsTabletCompatibility.IsReturnedToProvider(resource_name, caller)
    return is_returned(resource_name, caller)
end

AddEventHandler(IsDuplicityVersion() and "onResourceStop" or "onClientResourceStop", function(resource_name)
    -- Een herstarte aanvrager heeft een lege export-cache: opnieuw beginnen.
    export_setters[resource_name] = nil
    tablet_calls[resource_name] = nil
    for _, callers in pairs(returned_callers) do
        callers[resource_name] = nil
    end
    -- Een herstarte provider: alle aanvragers vragen zijn exports opnieuw op.
    returned_callers[resource_name] = nil
    for _, by_provider in pairs(export_setters) do
        by_provider[resource_name] = nil
    end
end)

local function call_key(resource_name, export_name)
    return resource_name .. ":" .. export_name
end

local function phone_sync_setting(name, fallback)
    local value = phone_sync_config()[name]
    if value == nil then
        return fallback
    end
    return value
end

local function mark_tablet_call(resource_name, export_name)
    local caller = GetInvokingResource and GetInvokingResource() or nil
    if not caller then
        return
    end
    tablet_calls[caller] = tablet_calls[caller] or {}
    tablet_calls[caller][call_key(resource_name, export_name)] = true
end

local function tablet_received(caller, resource_name, export_name)
    local calls = tablet_calls[caller]
    return calls ~= nil and calls[call_key(resource_name, export_name)] == true
end

local function phone_is_running()
    local phone_resource = TsTabletCompatibility.GetPhoneResource()
    if phone_resource == RESOURCE_NAME then
        return false
    end
    local state = GetResourceState(phone_resource)
    return state == "started" or state == "starting"
end

-- Startsignalen van de nagebootste telefoon, waarop apps zich (opnieuw) aanmelden.
local function replay_start_signals(provider_resource)
    if provider_resource == TsTabletCompatibility.GetPhoneResource() then
        -- De echte telefoon draait: geen onResourceStart, zodat de telefoon zelf niet opnieuw
        -- opstart. Apps melden zich aan bij de clientstart of de API-ready van de telefoon.
        TriggerEvent("onClientResourceStart", provider_resource)
        TriggerEvent(provider_resource .. ":client:apiReady", TsTabletPublicApi and TsTabletPublicApi.Version or nil)
        return
    end
    TriggerEvent("onClientResourceStart", provider_resource)
    TriggerEvent("onResourceStart", provider_resource)
    if provider_resource == "17mov_Phone" then
        TriggerEvent("17mov_Phone:Client:Ready")
    elseif provider_resource == "high-phone" then
        TriggerServerEvent("ts_tablet:compat:high:server:requestSnapshot")
    end
end

local function warn_phone_only(caller, resource_name, export_name)
    print(("^3[%s] De app van '%s' (%s:%s) staat alleen op de telefoon: hij meldde zich bij %s aan en reageerde niet op een nieuw startsignaal. Herstart '%s' na %s; blijft dit zo, dan meldt deze app zich maar één keer aan.^0"):format(
        RESOURCE_NAME,
        caller,
        resource_name,
        export_name,
        TsTabletCompatibility.GetPhoneResource(),
        caller,
        RESOURCE_NAME
    ))
end

-- Na een replay: na een paar seconden nakijken welke aanvragers zich nog steeds niet bij de tablet meldden.
local function schedule_phone_only_check(caller, resource_name, export_name)
    local key = caller .. "|" .. call_key(resource_name, export_name)
    if pending_checks[key] then
        return
    end
    pending_checks[key] = true
    Citizen.SetTimeout(5000, function()
        pending_checks[key] = nil
        if GetResourceState(caller) == "started" and not tablet_received(caller, resource_name, export_name) then
            if TsTabletCompatibility.IsNativePhoneExport(resource_name, export_name) then
                -- De telefoon heeft de app al zelf; latere aanroepen moeten daar blijven aankomen.
                TsTabletCompatibility.ReturnExportsToProvider(caller, resource_name)
            end
            warn_phone_only(caller, resource_name, export_name)
        end
    end)
end

local function request_replay(provider_resource, caller, export_name)
    local state = replay_state[provider_resource]
    if not state then
        state = { scheduled = false, count = 0, callers = {} }
        replay_state[provider_resource] = state
    end
    state.callers[caller] = export_name
    if state.scheduled then
        return
    end
    if state.count >= 3 then
        -- Niet eindeloos signalen geven: na drie rondes alleen nog melden.
        for waiting_caller, waiting_export in pairs(state.callers) do
            schedule_phone_only_check(waiting_caller, provider_resource, waiting_export)
        end
        state.callers = {}
        return
    end
    state.scheduled = true
    -- Kort wachten zodat meerdere apps die tegelijk starten één signaal delen.
    Citizen.SetTimeout(500, function()
        state.scheduled = false
        state.count = state.count + 1
        local callers = state.callers
        state.callers = {}
        if TsTabletApps and TsTabletApps.Debug then
            TsTabletApps.Debug("provider", "replay start signals provider=%s round=%s", provider_resource, state.count)
        end
        replay_start_signals(provider_resource)
        for waiting_caller, waiting_export in pairs(callers) do
            schedule_phone_only_check(waiting_caller, provider_resource, waiting_export)
        end
    end)
end

-- Wordt aangeroepen als `caller` een app-export opvraagt. Antwoordde de telefoon na de tablet, dan
-- heeft de telefoon de export voor deze aanvrager; een tik later zetten we hem alsnog op de tablet.
local function take_over_app_export(resource_name, export_name, caller, set_callback, exported)
    if caller == RESOURCE_NAME or not phone_is_running() then
        return
    end
    Citizen.SetTimeout(0, function()
        if is_returned(resource_name, caller) then
            return
        end
        -- Zelfde functie opnieuw zetten: vanaf nu komt elke aanroep van `caller` bij de tablet.
        pcall(set_callback, exported)

        if IS_SERVER or not is_registration_export(resource_name, export_name) then
            return
        end
        if tablet_received(caller, resource_name, export_name) then
            return
        end
        -- De eerste aanmelding ging naar de telefoon.
        if phone_sync_setting("ReplayStartSignals", true) == false then
            warn_phone_only(caller, resource_name, export_name)
            return
        end
        request_replay(resource_name, caller, export_name)
    end)
end

function TsTabletCompatibility.RegisterExportAlias(resource_name, export_name, handler)
    assert(type(resource_name) == "string" and resource_name ~= "", "Export alias resource must be a non-empty string")
    assert(type(export_name) == "string" and export_name ~= "", "Export alias name must be a non-empty string")
    assert(type(handler) == "function", "Export alias handler must be a function")

    local event_name = export_event_name(resource_name, export_name)
    local function exported(...)
        mark_tablet_call(resource_name, export_name)
        local debug_custom_app = TsTabletApps and TsTabletApps.Debug
        local invoking_resource = GetInvokingResource and GetInvokingResource() or nil
        if debug_custom_app then
            debug_custom_app(
                "export",
                "call provider=%s export=%s invoking_resource=%s argument_count=%s",
                resource_name,
                export_name,
                tostring(invoking_resource),
                select("#", ...)
            )
        end

        local results = table.pack(handler(...))
        if debug_custom_app then
            debug_custom_app(
                "export",
                "result provider=%s export=%s invoking_resource=%s success=%s error=%s",
                resource_name,
                export_name,
                tostring(invoking_resource),
                tostring(results[1]),
                tostring(results[2])
            )
        end
        return table.unpack(results, 1, results.n)
    end

    AddEventHandler(event_name, function(set_callback)
        -- Niet meetellen bij de eigen telling of bij de botsingscheck van de telefoon:
        -- de tablet spiegelt zijn apps naar de telefoon, dus dit is geen echte botsing.
        if excluding_self[event_name] then
            return
        end
        local probing_resource = GetInvokingResource and GetInvokingResource() or nil
        if probing_resource ~= nil and probing_resource == TsTabletCompatibility.GetPhoneResource() then
            return
        end
        -- Niet-app-exports laten we aan de telefoon zolang die draait (zie boven).
        if phone_handles_export(resource_name, export_name) then
            return
        end
        if TsTabletCompatibility.IsNativePhoneExport(resource_name, export_name) then
            -- Eigen exports van de telefoon alleen overnemen om te delen: draait de telefoon niet,
            -- staat delen uit, vraagt de tablet zelf, of gaf de tablet deze aanvrager al terug,
            -- dan antwoordt alleen de telefoon.
            if probing_resource == nil or probing_resource == RESOURCE_NAME
                or not TsTabletCompatibility.IsPhoneSyncEnabled() or not phone_is_running()
                or is_returned(resource_name, probing_resource) then
                return
            end
        end

        set_callback(exported)
        if probing_resource ~= nil and TsTabletCompatibility.IsAppExport(resource_name, export_name) then
            remember_setter(probing_resource, resource_name, export_name, set_callback)
            take_over_app_export(resource_name, export_name, probing_resource, set_callback, exported)
        end
    end)
end

TsTabletCompatibility.Providers = {
    lb = "lb_phone",
    seventeen = "17mov",
    high = "high_phone",
    quasar = "quasar_v3",
    yseries = "yseries",
}

function TsTabletCompatibility.NormalizeAtResourceUrl(owner_resource, url, error_prefix)
    if type(url) ~= "string" or url == "" then
        return nil, "invalid_" .. error_prefix
    end
    if url:sub(1, 7) == "http://" then
        return nil, "insecure_" .. error_prefix
    end
    if url:sub(1, 1) ~= "@" then
        return url
    end

    local url_owner, url_path = url:match("^@([^/]+)/(.+)$")
    if url_owner ~= owner_resource or not url_path then
        return nil, error_prefix .. "_owner_mismatch"
    end
    return owner_resource .. "/" .. url_path
end
