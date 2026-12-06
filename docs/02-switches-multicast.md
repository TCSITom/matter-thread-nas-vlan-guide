# 2. Switches: let IPv6 multicast through

**This was the hardest problem to find, and the one most likely to bite you.**

## What goes wrong

Managed switches can filter multicast so it only goes to ports that asked for it:
- **IGMP snooping** does this for IPv4 multicast (including IPv4 mDNS).
- **MLD snooping** does it for **IPv6** multicast. Router advertisements, IPv6 neighbour discovery, and IPv6 mDNS all use it.

Snooping learns who wants which multicast from **queries**, sent by an **MLD querier** (usually a router, or the switch itself). **If MLD snooping is on and there's no MLD querier on the VLAN,** some switches gradually stop forwarding IPv6 multicast altogether. Ports age out, and nothing refreshes them.

The result: IPv4 works perfectly, Wi-Fi Matter works, ping works, and **IPv6 multicast silently vanishes** between the border router and the NAS. The NAS never hears the border router's route announcement, and Thread commissioning can't even start.

On my network, the culprit was the **core switch** (Netgear M4300-16X). The rack switch and the small TV switch were fine.

## Fix A (what I did): disable MLD snooping

Netgear M4300 (web UI): **Switching → Multicast → MLD Snooping → Configuration → MLD Snooping Admin Mode: Disable → Apply**

IPv6 multicast is then flooded within each VLAN, like broadcast. On a home network, that's a trivial amount of traffic. I left **IGMP snooping** (IPv4) as it was.

The change takes effect within seconds. I watched the Apple TV's IPv6 traffic appear right away.

## Fix B: keep snooping, add a querier

If you'd rather keep MLD snooping, enable an **MLD querier** on the IoT VLAN, either on the switch or on the router. On Netgear managed switches, look for **Switching → Multicast → MLD Snooping → Querier Configuration** (global) and **Querier VLAN Configuration** (per VLAN). Only one querier per VLAN is needed.

## Check every switch in the path

Check **every** managed switch between the border router and the NAS, not just the one you suspect. For each, check:

| Setting | Want |
|---|---|
| VLAN membership | The IoT VLAN is tagged on uplinks, and untagged (PVID) on the border router's and NAS's ports as needed |
| MLD snooping | Off, **or** on with a querier on that VLAN |
| IGMP snooping | Off, or on with a querier (for IPv4 mDNS) |
| "Block unknown multicast" / "Filter unregistered multicast" | Off |
| Storm control on multicast | Not set low enough to drop RAs or mDNS |

My path, for example:

```
Apple TV (border router) ─ GS105PE (TV switch) ─ M4300 (core) ─ MS510TXPP (rack) ─ Synology NAS
                                     ↑ MLD snooping on, no querier: the culprit
```

**Unmanaged and "plus" switches** (such as the GS105PE) usually just flood multicast, which is what you want. Their VLAN settings still have to be right.

## The NAS's own virtual switch

Synology runs **Open vSwitch** when Virtual Machine Manager is installed. Its multicast snooping is off by default. You can check over SSH:

```sh
sudo ovs-vsctl list bridge | grep -E 'name|mcast_snooping_enable'
```

It should say `mcast_snooping_enable: false`.

## How to tell whether it's fixed

From the Matter server's network, you should see the border router's router advertisement every few minutes (an Apple TV announces about every 3 minutes). See [docs/06 step 1](06-troubleshooting.md#1-can-the-matter-server-hear-the-border-router).
