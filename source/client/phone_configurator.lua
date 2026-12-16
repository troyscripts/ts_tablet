local function deserialize_value(value)
    if type(value) ~= "table" then
        return value
    end

    if value.__skyType == "vector2" then
        return vector2(tonumber(value.x) or 0.0, tonumber(value.y) or 0.0)
    end
    if value.__skyType == "vector3" then
        return vector3(tonumber(value.x) or 0.0, tonumber(value.y) or 0.0, tonumber(value.z) or 0.0)
    end
    if value.__skyType == "vector4" then
        return vector4(
            tonumber(value.x) or 0.0,
            tonumber(value.y) or 0.0,
            tonumber(value.z) or 0.0,
            tonumber(value.w) or 0.0
        )
    end
    if value.__skyType == "map" then
        local decoded = {}
        for _, entry in ipairs(value.entries or {}) do
            local key = entry.keyType == "number" and tonumber(entry.key) or entry.key
            decoded[key] = deserialize_value(entry.value)
        end
        return decoded
    end

    local decoded = {}
    for key, child in pairs(value) do
        decoded[key] = deserialize_value(child)
    end
    return decoded
end

local function apply_runtime_table(current, replacement)
    for key in pairs(current) do
        if replacement[key] == nil then
            current[key] = nil
        end
    end

    for key, value in pairs(replacement) do
        local current_value = current[key]
        if type(current_value) == "table" and type(value) == "table" then
            apply_runtime_table(current_value, value)
        else
            current[key] = value
        end
    end
end

local current_revision = -1
local requested_revision = -1
local resync_running = false
local request_runtime

local function apply_runtime_config(payload)
    if type(payload) ~= "table" or payload.enabled ~= true then
        return
    end
    if type(payload.config) ~= "table" then
        error("[ts_tablet] Phone configurator received an invalid client configuration payload.")
    end
    local next_revision = tonumber(payload.revision)
    if not next_revision or next_revision <= current_revision then return end
    if payload.baseRevision ~= nil and payload.baseRevision ~= current_revision then
        requested_revision = math.max(requested_revision, next_revision)
        request_runtime()
        return
    end

    local runtime_config = deserialize_value(payload.config)
    for _, key in ipairs(payload.removed or {}) do Config[key] = nil end
    for key, value in pairs(runtime_config) do
        if type(Config[key]) == "table" and type(value) == "table" then
            apply_runtime_table(Config[key], value)
        else
            Config[key] = value
        end
    end
    current_revision = next_revision
    TriggerEvent("ts_tablet:configurator:updated", current_revision)
end

-- Tijdens het inladen van het spel kan het antwoord langer dan CallbackTimeout duren
-- (veel downloads tegelijk). Niet opgeven na één poging: opnieuw proberen op de achtergrond.
local RETRY_DELAYS = { 5000, 10000, 20000, 30000, 60000 }
local retry_scheduled = false

local function fetch_runtime()
    if resync_running then return true end
    resync_running = true
    repeat
        local before = current_revision
        local response = Bridge.Callbacks.Trigger("ts_tablet:configurator:runtime", {})
        if not response or not response.success or type(response.data) ~= "table" then
            resync_running = false
            return false
        end
        apply_runtime_config(response.data)
        if current_revision == before and current_revision < requested_revision then
            resync_running = false
            return false
        end
    until current_revision >= requested_revision
    resync_running = false
    return true
end

local function schedule_retry()
    if retry_scheduled then return end
    retry_scheduled = true
    CreateThread(function()
        local attempt = 0
        while true do
            attempt = attempt + 1
            Wait(RETRY_DELAYS[math.min(attempt, #RETRY_DELAYS)])
            if fetch_runtime() then
                Bridge.Debug("info", "[ts_tablet] Phone configurator loaded the client runtime configuration after %d retries.", attempt)
                break
            end
            Bridge.Debug("warn", "[ts_tablet] Phone configurator could not load the client runtime configuration yet (retry %d).", attempt)
        end
        retry_scheduled = false
    end)
end

request_runtime = function()
    if not fetch_runtime() then
        schedule_retry()
    end
end

RegisterNetEvent("ts_tablet:configurator:sync", function(payload)
    apply_runtime_config(payload)
end)

request_runtime()
