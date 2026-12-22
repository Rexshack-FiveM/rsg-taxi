# rsg-taxi

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

Book an AI-driven taxi from the phone and ride to a destination you choose on the map.

- Open the **Taxi** app in rsg-phone (the app only shows while rsg-taxi is running).
- Choose the destination: **Choose on map** opens the pause map (place a waypoint, close the map), **Use my map waypoint** takes the waypoint you already have, or pick one of the **popular destinations**.
- Pick a ride type (Standard or Limousine), check the fare, press **Request taxi**.
- A taxi with a driver spawns on a road nearby and drives to you. Get in (walk up and use your enter key, or press **E** when the prompt shows), and the fare is paid (cash first, then bank). The driver takes you to the destination and stops there.
- If you get out early or the taxi breaks down, the unused share of the fare is refunded. A receipt is mailed to your phone when the ride is completed.

## Install
1. Requires rsg-core and rsg-inventory. rsg-phone is needed for the Taxi app and the receipt. Add `ensure rsg-taxi` to server.cfg after them.
2. No database tables and nothing to import.
3. rsg-phone in this framework already has the Taxi app. If you use another copy of rsg-phone, its `client/main.lua`, `html/app.js` and locales need the same small change.

## Car parks
In a multi-storey car park (or under any roof) the taxi cannot reach you. It waits on the nearest open-air street instead, a route to it is shown on your map, and you get extra time to walk there. A destination inside a car park is moved to the nearest open-air street. Cover is found by a ray cast upwards; `Config.CarPark.Points` can fix the pickup street for a specific car park.

## Use
- Phone > **Taxi**. Cancel from the same screen, or with `/canceltaxi`.
- Optional: set `Config.Command = 'taxi'` to open the booking screen with a command too (the phone item is still needed).

Settings: `shared/config.lua` (prices, ride types, destinations, driver behaviour). Language: `setr rsg_locale "en"`.

See DOCS.md for details.

## Discord log
Uses the shared webhook system of rsg-core, channel `taxi`. Set `set rsg_webhook_taxi "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Each paid ride when it ends: distance, fare, refund, account and how it ended. Turn it off with `Config.LogRides = false`.

## 1.3.1: fixes

- The close button has a label. New text key `close`.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## Notifications (1.3.0)
Messages to the player now use rsg-core's notification system (needs rsg-core 2.11.0 or newer): each one has a type (info, success, warning or error) and, where it helps, an icon, and players can review them with `/notifications` or silence the quiet ones with `/dnd`. No settings or behaviour changed.
