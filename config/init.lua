Config = Config or {}
Locales = Locales or {}
TsTabletLocales = TsTabletLocales or {}

local resolved_locales = {}
local locale_aliases = { zh = "cn", cs = "cz", jp = "ja", sr = "rs", sv = "se" }

local function clone_locale(value)
    if type(value) ~= "table" then
        return value
    end

    local copied = {}
    for key, nested in pairs(value) do
        copied[key] = clone_locale(nested)
    end
    return copied
end

local function merge_locale(target, values)
    for key, value in pairs(values) do
        if type(value) == "table" and type(target[key]) == "table" then
            merge_locale(target[key], value)
        else
            target[key] = clone_locale(value)
        end
    end
end

local branded_locales = {}

local function apply_cloud_name(value, cloud_name)
    if type(value) == "string" then
        return (value:gsub("{CloudName}", (cloud_name:gsub("%%", "%%%%"))))
    end
    if type(value) ~= "table" then
        return value
    end
    local copied = {}
    for key, nested in pairs(value) do
        copied[key] = apply_cloud_name(nested, cloud_name)
    end
    return copied
end

-- TS Tablet: the cloud account name is configurable via Config.Bridge.CloudName.
local function brand_locale(locale, locale_name)
    local cloud_name = Config.Bridge and type(Config.Bridge.CloudName) == "string" and Config.Bridge.CloudName ~= "" and Config.Bridge.CloudName or "TS Cloud"
    local cached = branded_locales[locale_name]
    if not cached or cached.source ~= locale or cached.cloud_name ~= cloud_name then
        cached = { source = locale, cloud_name = cloud_name, value = apply_cloud_name(locale, cloud_name) }
        branded_locales[locale_name] = cached
    end
    return cached.value, locale_name
end

function TsTabletLocales.Resolve(requested_locale)
    local normalized = type(requested_locale) == "string" and requested_locale:lower():gsub("_", "-") or "en"
    local base = normalized:match("^([^-]+)") or "en"
    base = locale_aliases[base] or base
    -- The server loads only requested languages; clients retain their bundled locales.
    if TsTabletLocales.Load then
        TsTabletLocales.Load("en")
        if not locale_aliases[normalized] then TsTabletLocales.Load(normalized) end
        if base ~= normalized then TsTabletLocales.Load(base) end
    end
    local locale_name = Locales[normalized] and normalized or (Locales[base] and base or "en")
    local selected = Locales[locale_name] or Locales.en or {}
    local english = Locales.en or {}

    if selected == english then
        return brand_locale(english, "en")
    end

    if not resolved_locales[locale_name] then
        resolved_locales[locale_name] = clone_locale(english)
        merge_locale(resolved_locales[locale_name], selected)
    end

    return brand_locale(resolved_locales[locale_name], locale_name)
end

