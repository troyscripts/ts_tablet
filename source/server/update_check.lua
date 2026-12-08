-- TS Tablet: versiecontrole via de openbare TroyScripts changelog-site
-- (dezelfde bron als de andere TroyScripts-scripts, zonder ts_bridge nodig).
local VERSIONS_URL = "https://troyscripts.github.io/troyscripts-changelog/api/versions.json"
local CHANGELOG_URL = "https://troyscripts.github.io/troyscripts-changelog/scripts/ts_tablet/"
local DOWNLOAD_URL = "https://github.com/troyscripts/ts_tablet/releases/latest"
local REQUEST_TIMEOUT_MS = 15000

local function parse_version(version)
    if type(version) ~= "string" or #version > 50 then
        return nil
    end

    local major, minor, patch = version:match("^%s*v?(%d+)%.(%d+)%.(%d+)%s*$")
    if not major then
        return nil
    end

    return tonumber(major), tonumber(minor), tonumber(patch)
end

local function compare_versions(installed_version, release_version)
    local installed_major, installed_minor, installed_patch = parse_version(installed_version)
    local release_major, release_minor, release_patch = parse_version(release_version)
    if not installed_major or not release_major then
        return nil
    end

    if installed_major ~= release_major then
        return installed_major < release_major and -1 or 1
    end

    if installed_minor ~= release_minor then
        return installed_minor < release_minor and -1 or 1
    end

    if installed_patch ~= release_patch then
        return installed_patch < release_patch and -1 or 1
    end

    return 0
end

local function print_update_notice(installed_version, release_version, changelog_url)
    local border = "======================================================================"
    print(([[
^1%s^0
^1                 TS TABLET UPDATE AVAILABLE                         ^0
^1%s^0
^3 Installed version: ^1%s^0
^3 Latest version:    ^2%s^0

^5 Changelog: %s^0
^5 Download:  %s^0
^1%s^0]]):format(border, border, installed_version, release_version, changelog_url, DOWNLOAD_URL, border))
end

-- Read at load time: Config.UpdateCheck is file-owned (Part 1), before the configurator loads SQL values.
local UPDATE_CHECK_SETTINGS = type(Config) == "table" and Config.UpdateCheck or nil

local function update_check_enabled()
    return not (type(UPDATE_CHECK_SETTINGS) == "table" and UPDATE_CHECK_SETTINGS.Enabled == false)
end

local function check_for_update()
    if not update_check_enabled() then
        return
    end

    local resource_name = GetCurrentResourceName()
    local installed_version = GetResourceMetadata(resource_name, "version", 0)
    if not parse_version(installed_version) then
        print(("^3[ts_tablet] Update check skipped because fxmanifest.lua has an invalid version: %s.^0")
            :format(tostring(installed_version)))
        return
    end

    local finished = false
    SetTimeout(REQUEST_TIMEOUT_MS, function()
        if finished then
            return
        end
        finished = true
        print("^3[ts_tablet] Update check timed out.^0")
    end)

    PerformHttpRequest(VERSIONS_URL, function(status_code, response_body)
        if finished then
            return
        end
        finished = true

        if status_code ~= 200 then
            print(("^3[ts_tablet] Update check failed with HTTP %s.^0"):format(tostring(status_code)))
            return
        end

        if type(response_body) ~= "string" or #response_body < 2 or #response_body > 131072 then
            print("^3[ts_tablet] Update check returned an invalid response.^0")
            return
        end

        local decoded, catalog = pcall(json.decode, response_body)
        local scripts = decoded and type(catalog) == "table" and catalog.scripts or nil
        -- Altijd de ts_tablet-entry, ook als de resource-map een andere naam heeft.
        local info = type(scripts) == "table" and scripts.ts_tablet or nil
        if type(info) ~= "table" then
            return
        end

        local release_version = info.version
        local comparison = compare_versions(installed_version, release_version)
        if not comparison then
            print(("^3[ts_tablet] Update check returned an invalid version: %s.^0")
                :format(tostring(release_version)))
            return
        end

        if comparison < 0 then
            local changelog_url = type(info.changelog) == "string" and info.changelog:match("^https://") and info.changelog
                or CHANGELOG_URL
            print_update_notice(installed_version, release_version, changelog_url)
        elseif comparison > 0 then
            print(("^3[ts_tablet] Installed version %s is newer than the latest published version %s.^0")
                :format(installed_version, release_version))
        else
            print(("^2[ts_tablet] Version %s is up to date.^0"):format(installed_version))
        end
    end, "GET", "", {
        ["Accept"] = "application/json",
        ["User-Agent"] = "TroyScripts-ts_tablet",
    })
end

CreateThread(function()
    Wait(3000)
    check_for_update()
end)
