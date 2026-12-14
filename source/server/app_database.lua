TsTabletAppDatabase = {}

-- These stores are also used by core device/cloud lifecycle, gallery media
-- safety, administration or receiving EasyShare content. Disabling an app must
-- not break those consumers or bypass their ownership/reference checks.
local shared_tables = {
    -- Fare/refund recovery remains available while the app is disabled.
    ts_tablet_knoway_rides = true,
    ts_tablet_notes = true,
    ts_tablet_sms_messages = true,
    ts_tablet_music_youtube_songs = true,
    ts_tablet_music_playlists = true,
    ts_tablet_music_playlist_items = true,
    ts_tablet_map_markers = true,
    ts_tablet_fliptok_sessions = true,
    ts_tablet_flare_profiles = true,
    ts_tablet_flare_profile_photos = true,
    ts_tablet_skypic_profiles = true,
    ts_tablet_skypic_friendships = true,
    ts_tablet_skypic_messages = true,
    ts_tablet_skypic_stories = true,
    ts_tablet_skypic_spotlights = true,
}

local table_owners = {
    { "ts_tablet_picstagram_", "picstagram" },
    { "ts_tablet_darkchat_", "darkchat" },
    { "ts_tablet_feather_", "feather" },
    { "ts_tablet_flare_", "flare" },
    { "ts_tablet_fliptok_", "fliptok" },
    { "ts_tablet_skypic_", "skypic" },
    { "ts_tablet_marketplace_", "citymarkt" },
    { "ts_tablet_pages_", "local-pages" },
    { "ts_tablet_skyride_", "skyride" },
    { "ts_tablet_calendar_", "calendar" },
    { "ts_tablet_music_", "music" },
    { "ts_tablet_map_", "map" },
    { "ts_tablet_crewlink_", "crewlink" },
    { "ts_tablet_weazel_", "weazel-news" },
    { "ts_tablet_citywarn_", "citywarn" },
    { "ts_tablet_radio_", "radio" },
    { "ts_tablet_voice_memos", "memos" },
    { "ts_tablet_health_", "health" },
    { "ts_tablet_billing_", "billing" },
    { "ts_tablet_bank_", "banking" },
    { "ts_tablet_sms_", "messages" },
    { "ts_tablet_mail", "mail" },
    { "ts_tablet_notes", "notes" },
    { "ts_tablet_flitser_", "flitser" },
}

local callback_owners = {
    { "ts_tablet:picstagram:", "picstagram" },
    { "ts_tablet:darkchat:", "darkchat" },
    { "ts_tablet:feather:", "feather" },
    { "ts_tablet:flare:", "flare" },
    { "ts_tablet:fliptok:", "fliptok" },
    { "ts_tablet:skypic:", "skypic" },
    { "ts_tablet:marketplace:", "citymarkt" },
    { "ts_tablet:pages:", "local-pages" },
    { "ts_tablet:skyride:", "skyride" },
    { "ts_tablet:knoway:", "knoway" },
    { "ts_tablet:calendar:", "calendar" },
    { "ts_tablet:music:", "music" },
    { "ts_tablet:map:", "map" },
    { "ts_tablet:crewlink:", "crewlink" },
    { "ts_tablet:weazel-news:", "weazel-news" },
    { "ts_tablet:citywarn:", "citywarn" },
    { "ts_tablet:radio:", "radio" },
    { "ts_tablet:memos:", "memos" },
    { "ts_tablet:health:", "health" },
    { "ts_tablet:billing:", "billing" },
    { "ts_tablet:banking:", "banking" },
    { "ts_tablet:messages:", "messages" },
    { "ts_tablet:mail:", "mail" },
    { "ts_tablet:notes:", "notes" },
    { "ts_tablet:crypto:", "crypto" },
    { "ts_tablet:garage:", "garage" },
    { "ts_tablet:housing:", "house" },
    { "ts_tablet:flitser:", "flitser" },
}

local schema_by_app = {}
local full_schema = {}
local pending_sql = {}
local migrated = {}
local schema_migrated = {}
local starters = {}
local starting = {}
local managed_apps, ready_apps = {}, {}

local function longest_owner(value, owners)
    local owner = nil
    local matched = 0
    for index = 1, #owners do
        local prefix = owners[index][1]
        if value:sub(1, #prefix) == prefix and #prefix > matched then
            owner = owners[index][2]
            matched = #prefix
        end
    end
    return owner
end

local function cancel_deferred(deferred_names)
    if not deferred_names or not Bridge.Callbacks or not Bridge.Callbacks.CancelDeferred then
        return
    end
    for index = 1, #deferred_names do
        Bridge.Callbacks.CancelDeferred(deferred_names[index])
    end
end

function TsTabletAppDatabase.Enabled(app_id)
    return type(Config.Apps) ~= "table" or Config.Apps[app_id] ~= false
end

function TsTabletAppDatabase.Owner(table_name)
    local name = tostring(table_name):lower()
    if shared_tables[name] or name:sub(1, #"ts_tablet_skyride_") == "ts_tablet_skyride_" then return nil end
    return longest_owner(name, table_owners)
end

function TsTabletAppDatabase.CallbackApp(name)
    return longest_owner(tostring(name), callback_owners)
end

local cleanup_callbacks = {
    ["ts_tablet:knoway:bootstrap"] = true,
    ["ts_tablet:knoway:start"] = true,
    ["ts_tablet:knoway:cancel"] = true,
    ["ts_tablet:radio:disconnect"] = true,
    ["ts_tablet:garage:valet-cancel"] = true,
    ["ts_tablet:garage:valet-complete"] = true,
    ["ts_tablet:skyride:bootstrap"] = true,
    ["ts_tablet:skyride:arrive"] = true,
    ["ts_tablet:skyride:start"] = true,
    ["ts_tablet:skyride:complete"] = true,
    ["ts_tablet:skyride:cancel"] = true,
    ["ts_tablet:skyride:rate"] = true,
}

-- Disabling an app rejects new work; it cannot prevent an already accepted
-- operation from releasing inventory, refunding money or settling its payment.
function TsTabletAppDatabase.CanCleanup(name, data)
    if cleanup_callbacks[name] then return true end
    return name == "ts_tablet:skyride:set-driver-status" and type(data) == "table" and data.online == false
end

function TsTabletAppDatabase.Initializing(app_id)
    return managed_apps[app_id] and not ready_apps[app_id]
end

local function include_parents(schema, required)
    local filtered, by_name = {}, {}
    for index = 1, #schema do
        local table_definition = schema[index]
        by_name[table_definition.name] = table_definition
    end
    -- A visible app can depend on storage owned by an invisible app. In
    -- particular Local Pages references CityMarkt listings through a foreign key.
    local visited = {}
    local function require_parents(name)
        if visited[name] then return end
        visited[name] = true
        local definition = by_name[name]
        for _, foreign_key in ipairs(definition and definition.foreignKeys or {}) do
            local parent = foreign_key.references:match("^`([^`]+)`")
            if parent and by_name[parent] then
                required[parent] = true
                require_parents(parent)
            end
        end
    end
    local roots = {}
    for name in pairs(required) do roots[#roots + 1] = name end
    for _, name in ipairs(roots) do require_parents(name) end
    for index = 1, #schema do
        if required[schema[index].name] then filtered[#filtered + 1] = schema[index] end
    end
    return filtered
end

function TsTabletAppDatabase.Filter(schema)
    local required = {}
    for _, definition in ipairs(schema) do
        local owner = TsTabletAppDatabase.Owner(definition.name)
        if not owner or TsTabletAppDatabase.Enabled(owner) then required[definition.name] = true end
    end
    return include_parents(schema, required)
end

function TsTabletAppDatabase.Remember(schema)
    full_schema = schema
    schema_by_app = {}
    for index = 1, #schema do
        local table_definition = schema[index]
        local owner = TsTabletAppDatabase.Owner(table_definition.name)
        if owner then
            local tables = schema_by_app[owner]
            if not tables then
                tables = {}
                schema_by_app[owner] = tables
            end
            tables[#tables + 1] = table_definition
        end
    end
    for app_id in pairs(schema_by_app) do
        if TsTabletAppDatabase.Enabled(app_id) then
            migrated[app_id] = true
            schema_migrated[app_id] = true
        end
    end
end

function TsTabletAppDatabase.Run(app_id, statement)
    local entries = pending_sql[app_id]
    if not entries then
        entries = {}
        pending_sql[app_id] = entries
    end
    local entry = { statement = statement, ran = false }
    entries[#entries + 1] = entry
    if TsTabletAppDatabase.Enabled(app_id) then
        entry.statement()
        entry.ran = true
    end
end

function TsTabletAppDatabase.Ensure(app_id, force)
    if not force and not TsTabletAppDatabase.Enabled(app_id) then
        return false
    end
    if migrated[app_id] then
        return true
    end
    local tables = schema_by_app[app_id]
    if not schema_migrated[app_id] and tables and tables[1] then
        local required = {}
        for _, definition in ipairs(tables) do required[definition.name] = true end
        Bridge.Database.Migrate("ts_tablet_app_" .. app_id:gsub("[^%w]", "_"), include_parents(full_schema, required))
    end
    schema_migrated[app_id] = true
    local entries = pending_sql[app_id] or {}
    for index = 1, #entries do
        local entry = entries[index]
        if not entry.ran then
            entry.statement()
            entry.ran = true
        end
    end
    migrated[app_id] = true
    return true
end

function TsTabletAppDatabase.WhenEnabled(app_id, start, deferred_names)
    managed_apps[app_id] = true
    local function attempt()
        if starters[app_id] or starting[app_id] then
            return
        end
        if not TsTabletAppDatabase.Enabled(app_id) then
            cancel_deferred(deferred_names)
            return
        end
        starting[app_id] = true
        local ok, reason = pcall(TsTabletAppDatabase.Ensure, app_id)
        starting[app_id] = nil
        if not ok then error(reason, 0) end
        if not TsTabletAppDatabase.Enabled(app_id) then return end
        starters[app_id] = true
        start()
        ready_apps[app_id] = true
    end
    Bridge.Database.AfterMigration("ts_tablet", attempt)
    AddEventHandler("ts_tablet:configurator:serverUpdated", attempt)
end

function TsTabletAppDatabase.Bind(app_id, deferred_names)
    return function(start)
        TsTabletAppDatabase.WhenEnabled(app_id, start, deferred_names)
    end
end
