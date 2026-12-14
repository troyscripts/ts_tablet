-- TS Tablet: Flitser-app (server).
-- Abonnement per character in ts_tablet_flitser_subscriptions. Flitsers komen uit de
-- tabel van een speedcam-script (standaard sky_policejob) en/of Config.Flitser.ExtraCameras.

TsTabletFlitser = {}

(TsTabletAppDatabase and TsTabletAppDatabase.Bind("flitser") or function(start)
    Bridge.Database.AfterMigration("ts_tablet", start)
end)(function()

local camera_cache = { expires = 0, cameras = {} }
local existing_tables = {}

local function settings()
    return Config.Flitser or {}
end

local function subscription_settings()
    local subscription = settings().Subscription or {}
    -- Standaardwaarden gelden als Config.Flitser ontbreekt (bijv. een oude config.lua na een update).
    return {
        price = math.max(0, math.floor(tonumber(subscription.Price) or 15000)),
        days = math.max(1, math.floor(tonumber(subscription.IntervalDays) or 7)),
        account = subscription.Account == "cash" and "cash" or "bank",
        allowAutoRenew = subscription.AllowAutoRenew ~= false,
        acceptSky = subscription.AcceptSkySubscription ~= false,
        skyTable = type(subscription.SkyTable) == "string" and subscription.SkyTable
            or "sky_job_speed_camera_app_subscriptions",
    }
end

-- Tabelnamen komen uit de config en gaan in een query: alleen veilige namen toestaan.
local function safe_table_name(name)
    return type(name) == "string" and name:match("^[%w_]+$") ~= nil
end

-- Bestaat een (externe) tabel? Resultaat wordt onthouden tot een herstart.
local function table_exists(name)
    if not safe_table_name(name) then
        return false
    end
    if existing_tables[name] == nil then
        local ok, rows = pcall(Bridge.Database.Query, [[
            SELECT 1 FROM information_schema.tables
            WHERE table_schema = DATABASE() AND table_name = ? LIMIT 1
        ]], { name })
        existing_tables[name] = ok and type(rows) == "table" and rows[1] ~= nil
    end
    return existing_tables[name]
end

local function load_cameras()
    local now = os.time()
    if camera_cache.expires > now then
        return camera_cache.cameras
    end

    local cameras = {}
    local source_settings = settings().Source or {}
    local table_name = source_settings.Table
    if table_name == nil then
        table_name = "sky_job_speedcams"
    end
    if type(table_name) == "string" and table_name ~= "" and table_exists(table_name) then
        local where = source_settings.SkipBroken ~= false and " WHERE `durability` > 0" or ""
        local ok, rows = pcall(Bridge.Database.Query, ([[
            SELECT `id`, `name`, `x`, `y`, `z`, `heading`, `speed_limit` FROM `%s`%s LIMIT 500
        ]]):format(table_name, where), {})
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                cameras[#cameras + 1] = {
                    id = "db-" .. tostring(row.id),
                    name = tostring(row.name or ""),
                    x = tonumber(row.x) or 0.0,
                    y = tonumber(row.y) or 0.0,
                    z = tonumber(row.z) or 0.0,
                    heading = tonumber(row.heading) or 0.0,
                    speedLimit = math.floor(tonumber(row.speed_limit) or 0),
                }
            end
        elseif not ok then
            Bridge.Debug("warn", "[ts_tablet] Flitser: kon tabel '%s' niet lezen.", table_name, { always = true })
        end
    end

    for index, camera in ipairs(settings().ExtraCameras or {}) do
        local coords = camera.coords
        if coords then
            cameras[#cameras + 1] = {
                id = "extra-" .. index,
                name = tostring(camera.name or ""),
                x = coords.x + 0.0,
                y = coords.y + 0.0,
                z = coords.z + 0.0,
                heading = tonumber(camera.heading) or 0.0,
                speedLimit = math.floor(tonumber(camera.speedLimit) or 0),
            }
        end
    end

    camera_cache.cameras = cameras
    camera_cache.expires = now + math.max(5, tonumber(source_settings.CacheSeconds) or 30)
    return cameras
end

local function read_subscription(identifier)
    local rows = Bridge.Database.Query([[
        SELECT UNIX_TIMESTAMP(`paid_until`) AS `paid_until`, `auto_renew`,
            (`paid_until` IS NOT NULL AND `paid_until` > NOW()) AS `active`
        FROM `ts_tablet_flitser_subscriptions` WHERE `identifier` = ? LIMIT 1
    ]], { identifier })
    local row = rows and rows[1]
    if not row then
        return { active = false, paidUntil = nil, autoRenew = false }
    end
    return {
        active = row.active == 1 or row.active == true,
        paidUntil = tonumber(row.paid_until),
        autoRenew = row.auto_renew == 1 or row.auto_renew == true,
    }
end

-- Telt een actief abonnement in de Speed Cams-app van sky_policejob ook? (alleen lezen)
local function read_sky_subscription(identifier, config)
    if not config.acceptSky or not table_exists(config.skyTable) then
        return nil
    end
    local ok, rows = pcall(Bridge.Database.Query, ([[
        SELECT UNIX_TIMESTAMP(`paid_until`) AS `paid_until` FROM `%s`
        WHERE `identifier` = ? AND `active` = 1 AND `paid_until` > NOW() LIMIT 1
    ]]):format(config.skyTable), { identifier })
    if ok and rows and rows[1] then
        return tonumber(rows[1].paid_until)
    end
    return nil
end

-- Een periode afrekenen en paid_until verlengen (vanaf nu, of vanaf de huidige einddatum).
local function charge_period(source, identifier, config, auto_renew)
    if config.price > 0 and not Bridge.Framework.RemoveMoney(source, config.account, config.price) then
        return false, "insufficient_funds"
    end
    Bridge.Database.Query([[
        INSERT INTO `ts_tablet_flitser_subscriptions` (`identifier`, `paid_until`, `auto_renew`, `last_charge_at`)
        VALUES (?, DATE_ADD(NOW(), INTERVAL ? DAY), ?, NOW())
        ON DUPLICATE KEY UPDATE
            `paid_until` = DATE_ADD(GREATEST(COALESCE(`paid_until`, NOW()), NOW()), INTERVAL ? DAY),
            `auto_renew` = VALUES(`auto_renew`),
            `last_charge_at` = NOW()
    ]], { identifier, config.days, auto_renew and 1 or 0, config.days })
    return true
end

-- Verlopen abonnement met automatisch verlengen: nu afrekenen. Lukt dat niet, dan gaat
-- automatisch verlengen uit en krijgt de speler een melding.
local function renew_if_needed(source, identifier, config, subscription)
    if subscription.active or not subscription.autoRenew or not subscription.paidUntil then
        return subscription
    end
    if not config.allowAutoRenew then
        return subscription
    end
    local charged = charge_period(source, identifier, config, true)
    if not charged then
        Bridge.Database.Query(
            "UPDATE `ts_tablet_flitser_subscriptions` SET `auto_renew` = 0 WHERE `identifier` = ?",
            { identifier }
        )
        TriggerClientEvent("ts_tablet:flitser:renew-failed", source)
    end
    return read_subscription(identifier)
end

local function build_state(source, identifier)
    local config = subscription_settings()
    local subscription = renew_if_needed(source, identifier, config, read_subscription(identifier))
    local sky_until = nil
    if not subscription.active then
        sky_until = read_sky_subscription(identifier, config)
    end
    local active = subscription.active or sky_until ~= nil
    return {
        active = active,
        via = subscription.active and "tablet" or (sky_until and "sky" or nil),
        paidUntil = subscription.active and subscription.paidUntil or sky_until or subscription.paidUntil,
        autoRenew = subscription.autoRenew,
        price = config.price,
        days = config.days,
        account = config.account,
        allowAutoRenew = config.allowAutoRenew,
        cameras = active and load_cameras() or {},
    }
end

local function guarded(name, handler)
    Bridge.Callbacks.Register("ts_tablet:flitser:" .. name, function(source, data)
        if not TsTablet.AllowOperation(source, "flitser", tonumber(settings().RequestsPerMinute) or 30, 60) then
            return { success = false, error = "rate_limited" }
        end
        local identifier = Bridge.Framework.GetIdentifier(source)
        if type(identifier) ~= "string" or identifier == "" then
            return { success = false, error = "flitser_unavailable" }
        end
        return handler(source, identifier, type(data) == "table" and data or {})
    end)
end

-- Status + flitsers. Werkt ook met de tablet dicht (voor de waarschuwingen tijdens het rijden).
guarded("state", function(source, identifier)
    return { success = true, data = build_state(source, identifier) }
end)

guarded("subscribe", function(source, identifier, data)
    local session, error_response = TsTablet.RequireSession(source)
    if not session then
        return error_response
    end
    local config = subscription_settings()
    local auto_renew = config.allowAutoRenew and data.autoRenew == true
    local charged, charge_error = charge_period(source, identifier, config, auto_renew)
    if not charged then
        return { success = false, error = charge_error }
    end
    return { success = true, data = build_state(source, identifier) }
end)

guarded("auto-renew", function(source, identifier, data)
    local session, error_response = TsTablet.RequireSession(source)
    if not session then
        return error_response
    end
    local config = subscription_settings()
    local enabled = config.allowAutoRenew and data.enabled == true
    Bridge.Database.Query(
        "UPDATE `ts_tablet_flitser_subscriptions` SET `auto_renew` = ? WHERE `identifier` = ?",
        { enabled and 1 or 0, identifier }
    )
    return { success = true, data = build_state(source, identifier) }
end)

TsTabletFlitser.LoadCameras = load_cameras

end)
