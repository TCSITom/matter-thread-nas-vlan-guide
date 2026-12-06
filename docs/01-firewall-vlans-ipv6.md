# 1. Firewall: VLANs, mDNS and IPv6

Example values used throughout this guide (replace with yours):

| Thing | Example |
|---|---|
| IoT VLAN ID | 50 |
| IoT IPv4 subnet | 192.168.50.0/24, gateway 192.168.50.1 |
| IoT IPv6 prefix (ULA) | `fd00:50::/64`, gateway `fd00:50::1` |
| Home Assistant | 192.168.50.2 / `fd00:50::2` |
| Matter server | 192.168.50.3 / `fd00:50::3` |
| Thread border router (Apple TV) | 192.168.50.20 (DHCP reservation) |

My firewall is a SonicWall TZ470 running SonicOS 7. The ideas apply to any router: pfSense/OPNsense, UniFi, MikroTik, and others.

## Where things should live

**Put the Thread border router on the same VLAN as the Matter server.** For me, that's the Apple TV and the NAS's macvlan containers, both on the IoT VLAN.

Matter-over-Thread traffic from the Matter server goes **directly** to the border router over IPv6, using link-local next hops. That doesn't cross a router. Your phones can stay on the Home VLAN: Apple Home controls devices through the home hub (the Apple TV), and finds it with mDNS (see Step 2).

## Step 1: IPv6 on the IoT VLAN (required)

Give the IoT VLAN interface a **ULA** IPv6 address and turn on **router advertisements** for that prefix.

SonicWall (SonicOS 7): **Network → System → Interfaces → edit the IoT VLAN sub-interface (e.g. `X0:V50`) → IPv6 tab**
- IP assignment: Static, `fd00:50::1/64`
- **Enable Router Advertisement: on**
- Prefix `fd00:50::/64` with **On-link** and **Autonomous** flags (the defaults)
- The other RA settings can stay at their defaults

**Why this is needed:** the Thread border router has to send replies back to the Matter server's `fd00:50::3` address. If nobody announces `fd00:50::/64` as on-link, the border router doesn't know that address is next door. It sends replies to its default router, or drops them. Commissioning then fails part-way, often at "Established secure session" or the CASE step.

**What "working" looks like:** from the Matter server's network, you'll see the firewall's router advertisement carrying `prefix info option … fd00:50::/64, Flags [onlink, auto]`. See [docs/06](06-troubleshooting.md#1-can-the-matter-server-hear-the-border-router).

> You don't need ISP IPv6 (a global prefix) for this. ULA (`fd…`) is enough. A side effect: devices on the IoT VLAN will start picking up `fd00:50::` addresses. That's normal.

## Step 2: mDNS / Bonjour between VLANs

Apple Home and the Home Assistant companion app find devices with mDNS (Bonjour), and mDNS doesn't cross VLANs on its own. If your phones are on the Home VLAN and your devices are on the IoT VLAN, the firewall needs to **forward/reflect mDNS** between them.

- SonicWall: see SonicWall's KB article [Configuring Multicast DNS for Apple (Bonjour) on SonicWall](https://www.sonicwall.com/support/knowledge-base/configuring-multicast-dns-for-apple-bonjour-on-sonicwall-with-ios-airprint-support/kA1VN0000000G4s0AE) for your SonicOS generation.
- Other platforms: the "mDNS repeater", "mDNS reflector" or "Avahi" setting.
- Add firewall rules allowing Home → IoT traffic for the apps you use (HomeKit, AirPlay, the HA web UI).

The Matter server and the border router are on the **same** VLAN, so the Thread path itself doesn't depend on mDNS forwarding. You need forwarding for the apps on your phone.

## Step 3: firewall rules you don't need

Within the same VLAN, the firewall isn't in the path, so no access rules are needed between the Matter server and the border router. Don't be alarmed by **"Dropped" IPv6 multicast** in the SonicWall packet monitor (for example to `ff02::16`, `ff02::1:ffxx:xxxx`, or the Apple TV's RAs to `ff02::1`). The firewall is just discarding its own copy of local traffic. The switch still delivers it to everyone else.

## Gotchas

- **Firewall clock/time zone:** check it before comparing packet captures. Mine was an hour off, which made the timestamps confusing.
- **The border router's IPv6 must be enabled.** On an Apple TV this is automatic and there's no setting. If your border router is on Wi-Fi, check that the Wi-Fi isn't filtering IPv6 multicast either.
