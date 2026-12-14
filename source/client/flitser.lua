-- TS Tablet: Flitser-app (client).
-- NUI-callbacks voor de app en een waarschuwing tijdens het rijden voor abonnees.

local function app_enabled()
    return type(Config.Apps) ~= "table" or Config.Apps.flitser ~= false
end

local function texts()
    local locale = TsTabletLocales.Resolve(Config.Bridge.Locale)
    return locale.Nui and locale.Nui.Apps and locale.Nui.Apps.flitser or {}
end

local state = { active = false, cameras = {} }
local warned = {}

local function apply_state(result)
    if type(result) == "table" and result.success and type(result.data) == "table" then
        state.active = result.data.active == true
        state.cameras = type(result.data.cameras) == "table" and result.data.cameras or {}
    end
end

-- Afstand (meters) vanaf de speler toevoegen en sorteren: dichtstbijzijnde bovenaan.
local function with_distances(result)
    apply_state(result)
    if type(result) ~= "table" or not result.success or type(result.data) ~= "table" then
        return result
    end
    local coords = GetEntityCoords(PlayerPedId())
    local cameras = {}
    for _, camera in ipairs(result.data.cameras or {}) do
        local copy = {}
        for key, value in pairs(camera) do copy[key] = value end
        copy.distance = math.floor(#(coords - vector3(camera.x, camera.y, camera.z)))
        local street = GetStreetNameAtCoord(camera.x, camera.y, camera.z)
        copy.street = street and GetStreetNameFromHashKey(street) or ""
        cameras[#cameras + 1] = copy
    end
    table.sort(cameras, function(left, right) return left.distance < right.distance end)
    result.data.cameras = cameras
    return result
end

local function forward(endpoint)
    RegisterNUICallback("flitser:" .. endpoint, function(data, cb)
        if not app_enabled() then
            cb({ success = false, error = "app_disabled" })
            return
        end
        local result = Bridge.Callbacks.Trigger("ts_tablet:flitser:" .. endpoint, type(data) == "table" and data or {})
        cb(with_distances(result) or { success = false, error = "request_failed" })
    end)
end

forward("state")
forward("subscribe")
forward("auto-renew")

RegisterNUICallback("flitser:waypoint", function(data, cb)
    local x, y = tonumber(type(data) == "table" and data.x), tonumber(type(data) == "table" and data.y)
    if not x or not y then
        cb({ success = false, error = "invalid_request" })
        return
    end
    SetNewWaypoint(x + 0.0, y + 0.0)
    cb({ success = true })
end)

RegisterNetEvent("ts_tablet:flitser:renew-failed", function()
    local text = texts()
    Bridge.Notifications.Show(text.name or "Flitser", text.renewFailed or "", "error", 8000)
end)

-- Ligt de flitser vóór het voertuig (in de rijrichting)?
local function is_in_front(vehicle, camera_coords, minimum_dot)
    local forward_vector = GetEntityForwardVector(vehicle)
    local direction = camera_coords - GetEntityCoords(vehicle)
    local length = #direction
    if length < 0.1 then
        return true
    end
    local dot = (forward_vector.x * direction.x + forward_vector.y * direction.y) / length
    return dot >= minimum_dot
end

local function warn(camera, distance)
    local text = texts()
    local message = (text.warning or "{name}: {limit} km/u over {distance} m")
        :gsub("{name}", function() return camera.name ~= "" and camera.name or (text.unnamed or "Flitser") end)
        :gsub("{limit}", function() return tostring(camera.speedLimit or 0) end)
        :gsub("{distance}", function() return tostring(math.floor(distance)) end)
    Bridge.Notifications.Show(text.warningTitle or "Flitser", message, "warning", 6000)
    if ((Config.Flitser or {}).Warnings or {}).Sound ~= false then
        PlaySoundFrontend(-1, "CHECKPOINT_MISSED", "HUD_MINI_GAME_SOUNDSET", true)
    end
end

-- Lijst met flitsers periodiek verversen (alleen als de app aan staat).
CreateThread(function()
    Wait(15000)
    while true do
        local warnings = (Config.Flitser or {}).Warnings or {}
        if app_enabled() and warnings.Enabled ~= false then
            apply_state(Bridge.Callbacks.Trigger("ts_tablet:flitser:state", {}))
        end
        Wait(math.max(15, tonumber(warnings.RefreshSeconds) or 60) * 1000)
    end
end)

CreateThread(function()
    while true do
        local warnings = (Config.Flitser or {}).Warnings or {}
        local sleep = 1500
        if state.active and #state.cameras > 0 and app_enabled() and warnings.Enabled ~= false then
            local ped = PlayerPedId()
            local vehicle = GetVehiclePedIsIn(ped, false)
            local in_vehicle = vehicle ~= 0
            local is_driver = in_vehicle and GetPedInVehicleSeat(vehicle, -1) == ped
            if (in_vehicle or warnings.OnlyInVehicle == false) and (is_driver or warnings.OnlyDriver == false) then
                sleep = 500
                local coords = GetEntityCoords(ped)
                local speed_kmh = in_vehicle and GetEntitySpeed(vehicle) * 3.6 or 0.0
                local notify_distance = tonumber(warnings.NotifyDistance) or 150.0
                local clear_distance = tonumber(warnings.ClearDistance) or (notify_distance + 30.0)
                for _, camera in ipairs(state.cameras) do
                    local camera_coords = vector3(camera.x, camera.y, camera.z)
                    local distance = #(coords - camera_coords)
                    if distance > clear_distance then
                        warned[camera.id] = nil
                    elseif distance <= notify_distance and not warned[camera.id]
                        and speed_kmh >= (tonumber(warnings.MinimumSpeedKmh) or 0.0)
                        and (not in_vehicle or warnings.RequireInFront == false
                            or is_in_front(vehicle, camera_coords, tonumber(warnings.InFrontDot) or 0.25)) then
                        warned[camera.id] = true
                        warn(camera, distance)
                    end
                end
            end
        end
        Wait(sleep)
    end
end)
