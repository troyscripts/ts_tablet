local previous_payload

function TsTabletCellular.GetPayload()
    local level = Config.CellTowers.Enabled and TsTabletCellular.Level(GetEntityCoords(PlayerPedId())) or 1.0
    return {
        enabled = Config.CellTowers.Enabled,
        bars = math.ceil(level * 4),
        hasSignal = level > 0,
        offlineApps = Config.CellTowers.OfflineApps,
        onlineActions = Config.CellTowers.OnlineActions,
        systemNamespaces = TsTabletCellular.SystemNamespaces,
        cleanupActions = TsTabletCellular.CleanupActions,
        appNamespaces = TsTabletCellular.AppNamespaces,
    }
end

AddEventHandler("ts_tablet:client:nuiReady", function()
    SendNUIMessage({ type = "cellular:update", data = TsTabletCellular.GetPayload() })
end)

CreateThread(function()
    while true do
        local payload = TsTabletCellular.GetPayload()
        local encoded = json.encode(payload)
        if encoded ~= previous_payload then
            SendNUIMessage({ type = "cellular:update", data = payload })
            previous_payload = encoded
        end
        Wait(1000)
    end
end)
