local server_bridge = TsTabletCompatibilityServer

AddEventHandler("ts_tablet:server:phoneNumberChanged", function(player_source, phone_number)
    TriggerEvent("lb-phone:numberChanged", player_source, phone_number)
end)

AddEventHandler("ts_tablet:server:phoneNumberGenerated", function(player_source, phone_number)
    TriggerEvent("lb-phone:phoneNumberGenerated", player_source, phone_number)
end)

AddEventHandler("ts_tablet:server:factoryReset", function(player_source, phone_number)
    TriggerEvent("lb-phone:factoryReset", player_source, phone_number)
end)

AddEventHandler("ts_tablet:server:galleryMediaDeleted", function(player_source, phone_number, link)
    TriggerEvent("lb-phone:deletedFromGallery", player_source, phone_number, link)
end)

local function notify_compatibility_ready()
    Bridge.Debug(
        "debug",
        "[ts_tablet] Phone compatibility server exports are ready.",
        { always = true }
    )
    TriggerEvent("ts_tablet:server:compatReady")
end

server_bridge.AfterPhoneReady(notify_compatibility_ready)
