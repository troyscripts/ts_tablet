local esx_dead = false
local last_status, last_reason

function Bridge.PlayerState.Get()
    local context = {
        isServer = false,
        ped = PlayerPedId(),
        state = LocalPlayer.state,
        framework = Bridge.Framework.GetStatusData() or {},
        report = {},
        legacyDead = esx_dead and Bridge.Framework.GetName() == "esx",
    }
    return {
        dead = PhoneFunctions.IsDead(context),
        cuffed = PhoneFunctions.IsHandcuffed(context),
    }
end

function Bridge.PlayerState.GetBlockReason()
    if Config.Phone.BlockWhenDead == false and Config.Phone.BlockWhenCuffed == false then return nil end
    return Bridge.PlayerState.Reason(Bridge.PlayerState.Get())
end

local function refresh(force)
    local status = Bridge.PlayerState.Get()
    local reason = Bridge.PlayerState.Reason(status)
    if reason and reason ~= last_reason then TriggerEvent("ts_tablet:client:restricted", reason) end
    last_reason = reason
    if force or not last_status or last_status.dead ~= status.dead or last_status.cuffed ~= status.cuffed then
        last_status = status
        TriggerServerEvent("ts_tablet:player:status", status)
    end
end

RegisterNetEvent("ts_tablet:player:restricted", function(reason)
    TriggerEvent("ts_tablet:client:restricted", reason)
end)
AddEventHandler("ts_tablet:client:restricted", function()
    TriggerEvent("ts_tablet:client:forceClose")
    TriggerEvent("ts_tablet:animation:reset")
end)
AddEventHandler("esx:onPlayerDeath", function() esx_dead = true; refresh() end)
AddEventHandler("esx:onPlayerSpawn", function() esx_dead = false; refresh() end)
AddEventHandler("playerSpawned", function() esx_dead = false; refresh(true) end)
RegisterNetEvent("esx:playerLoaded", function() esx_dead = false; refresh(true) end)
RegisterNetEvent("QBCore:Player:SetPlayerData", function() SetTimeout(0, function() refresh() end) end)
AddEventHandler("ts_tablet:configurator:updated", function() last_reason = nil; refresh(true) end)

-- No per-frame scan or inventory work. Native cuffs also catch legacy ESX's
-- uncuff timer and allow correct detection after a phone resource restart.
CreateThread(function()
    Wait(1000)
    refresh(true)
    while true do
        Wait(250)
        refresh()
    end
end)
