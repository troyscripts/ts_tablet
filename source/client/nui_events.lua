local relays_with_data = {
    ["ts_tablet:skypic:changed"] = "skypic:changed",
    ["ts_tablet:mail:changed"] = "mail:changed",
    ["ts_tablet:easyshare:changed"] = "easyshare:changed",
    ["ts_tablet:marketplace:changed"] = "marketplace:changed",
    ["ts_tablet:companies:changed"] = "companies:changed",
    ["ts_tablet:fliptok:verification-changed"] = "fliptok:verification-changed",
    ["ts_tablet:picstagram:verification-changed"] = "picstagram:verification-changed",
    ["ts_tablet:banking:changed"] = "banking:changed",
    ["ts_tablet:crewlink:changed"] = "crewlink:changed",
    ["ts_tablet:messages:changed"] = "messages:changed",
    ["ts_tablet:darkchat:changed"] = "darkchat:changed",
}

local relays_without_data = {
    ["ts_tablet:gallery:changed"] = "gallery:changed",
    ["ts_tablet:contacts:changed"] = "contacts:changed",
    ["ts_tablet:calls:changed"] = "calls:changed",
    ["ts_tablet:crypto:account-changed"] = "crypto:account-changed",
    ["ts_tablet:billing:changed"] = "billing:changed",
}

for event_name, nui_type in pairs(relays_with_data) do
    RegisterNetEvent(event_name, function(data)
        SendNUIMessage({ type = nui_type, data = data })
    end)
end

for event_name, nui_type in pairs(relays_without_data) do
    RegisterNetEvent(event_name, function()
        SendNUIMessage({ type = nui_type })
    end)
end

RegisterNetEvent("ts_tablet:crypto:changed", function(data)
    if type(data) ~= "table" or type(data.markets) ~= "table" then
        Bridge.Debug("error", "[ts_tablet] Rejected invalid crypto market data.")
        return
    end
    SendNUIMessage({ type = "crypto:changed", data = data })
end)
