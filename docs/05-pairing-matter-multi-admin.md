# 5. Pairing Thread devices into Home Assistant (Matter multi-admin)

Matter lets a device belong to several "controllers" (ecosystems) at once. Here, the device stays in Apple Home (which also provides the Thread network through the Apple TV), and **Home Assistant is added as a second controller**.

## Steps (device already in Apple Home)

1. **Apple Home** → long-press the device → settings (gear) → scroll down → **Turn On Pairing Mode**. Copy the **setup code** it shows. The window lasts about 15 minutes.
2. **Home Assistant** (companion app or web) → **Settings → Devices & services → Add device → Add Matter device** → **"It's already in use by another app/hub"** (wording varies by HA version) → enter or paste the code.
3. Wait. Thread commissioning takes 10 to 60 seconds.

In the Matter server log (`sudo docker logs -f matter-server`), success looks like this:

```
Starting Matter commissioning with code using Node ID 26.
Established secure session with Device
Commissioning complete
Matter commissioning of Node ID 26 successful.
<Node:26> Subscription succeeded with report interval [1, 60]
```

If it stalls before "Established secure session", the Matter server can't reach the device. Recheck the route (docs/04) and multicast (docs/02). If it fails after that point, check the IPv6 router advertisement on your VLAN (docs/01).

## Afterwards

- **Apple Home** sends an "Accessory added to another home" notification naming the new controller. With the stock Matter server this may say **"Matter Test"**, which is how Apple labels this controller. It's harmless, but it's the only name you'll see for Home Assistant in Apple Home's "Connected Services" list.
- Control works from both sides. Apple Home may show the on/off state a few seconds late after Home Assistant switches it.
- In Home Assistant, the device appears with its sensors. For an Eve Energy plug, that's power (W), energy (kWh), voltage and current, with extra diagnostic entities disabled by default.

## Swapping a new device into existing automations

If you're replacing another plug that automations already use, rename **entity IDs**, not YAML:
1. Rename the old device's entities to something else (e.g. `sensor.old_plug_power`).
2. Rename the new device's entities to the old IDs (e.g. `sensor.office_desk_power`).
3. Automations, dashboards and the Energy dashboard follow the entity ID. History stays with whichever entity holds that ID from now on.
