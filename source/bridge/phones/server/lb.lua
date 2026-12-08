local server_bridge = TsTabletCompatibilityServer
local phone
local PROVIDER_NAME = "lb-phone"

local function register_aliases(ready_phone)
    phone = ready_phone
    TsTabletCompatibility.RegisterExportAlias(
        PROVIDER_NAME,
        "GetEquippedPhoneNumber",
        phone.GetEquippedPhoneNumber
    )
    TsTabletCompatibility.RegisterExportAlias(
        PROVIDER_NAME,
        "GetSourceFromNumber",
        phone.GetSourceFromNumber
    )
    TsTabletCompatibility.RegisterExportAlias(PROVIDER_NAME, "FormatNumber", phone.FormatNumber)
end

server_bridge.AfterPhoneReady(register_aliases)
