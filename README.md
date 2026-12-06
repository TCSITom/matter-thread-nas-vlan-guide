# Matter over Thread → Home Assistant on a NAS, across VLANs

**How I got Thread (Matter) smart plugs paired with Apple Home working in Home Assistant, when Home Assistant runs in Docker on a Synology NAS, on a separate IoT VLAN behind a SonicWall.**

If your Matter **Wi-Fi** devices work in Home Assistant but your Matter **Thread** devices won't pair ("commissioning failed", timeouts, or devices that pair and then go unavailable), this guide is for you.

---

**Note: Diagnosed and written up with help from Claude (Anthropic's AI). Every fix here was tested on my own network (December 2026). Menu paths, other hardware and the untested alternatives may differ on your setup, so check before you change things, and please open an issue if something's wrong.**

## The short version

Thread devices don't live on your normal network. They sit on a small, separate IPv6 mesh behind a **Thread border router** (an Apple TV 4K, HomePod mini, Google Nest Hub, and so on). To reach them, Home Assistant's Matter server has to:

1. **Hear the border router's IPv6 announcements.** These are multicast, so every switch between the two has to pass IPv6 multicast.
2. **Learn the route to the Thread network** from those announcements. Some NAS kernels can't, so a tiny helper container does it.
3. **Be reachable back.** The border router has to know that the Matter server's IPv6 address is on its own network, which takes a router advertising your IoT VLAN's IPv6 prefix.

Wi-Fi Matter devices skip all three, which is why they work while Thread devices don't. In my case, **all three** were broken at once.

## My setup (yours can differ)

| Piece | What I use | What matters |
|---|---|---|
| Firewall / router | SonicWall TZ470 | VLANs for Home and IoT, mDNS between VLANs, IPv6 router advertisements on the IoT VLAN |
| Core switch | Netgear M4300-16X | **MLD snooping** (IPv6 multicast filtering) |
| Other switches | Netgear MS510TXPP, GS105PE | Pass VLAN tags, don't filter IPv6 multicast |
| NAS | Synology DS1019+, DSM 7.x | Docker (Container Manager), **macvlan** network on the IoT VLAN |
| Home Assistant | HA Container (Docker) | Matter integration |
| Matter server | `python-matter-server` container | Must be on the IoT VLAN with IPv6 |
| Thread border router | Apple TV 4K (3rd gen) | Announces the Thread network's route |
| Devices | Eve Energy plugs (Matter over Thread), Meross plugs (Matter over Wi-Fi) | |

## The three fixes

| # | Problem | Symptom | Fix | Details |
|---|---|---|---|---|
| 1 | The switch was dropping IPv6 multicast (MLD snooping with no querier) | The NAS never sees the Apple TV's IPv6 traffic, and `tcpdump` shows nothing | Turn off MLD snooping, or add an MLD querier | [docs/02-switches-multicast.md](docs/02-switches-multicast.md) |
| 2 | No IPv6 router advertisements on the IoT VLAN | The border router can't answer back to the Matter server | Enable IPv6 and router advertisements on the IoT VLAN | [docs/01-firewall-vlans-ipv6.md](docs/01-firewall-vlans-ipv6.md) |
| 3 | The NAS kernel ignores the Thread route in the announcements | No `fdxx…` Thread route in the Matter server's routing table | Run the `thread-route` sidecar container | [docs/04-thread-route-sidecar.md](docs/04-thread-route-sidecar.md) |

## Guide

1. [Firewall, VLANs, mDNS and IPv6](docs/01-firewall-vlans-ipv6.md)
2. [Switches: let IPv6 multicast through](docs/02-switches-multicast.md)
3. [Synology: Docker, macvlan and IPv6](docs/03-synology-docker-macvlan.md)
4. [The thread-route sidecar](docs/04-thread-route-sidecar.md)
5. [Pairing Thread devices into Home Assistant](docs/05-pairing-matter-multi-admin.md)
6. [Troubleshooting toolkit](docs/06-troubleshooting.md)

Files:
- [files/docker-compose.yaml](files/docker-compose.yaml): Matter server plus the sidecar
- [files/thread-route.sh](files/thread-route.sh): the sidecar script

## Do the steps in this order

1. Prove the problem first. Capture router advertisements from inside the Matter server's network ([docs/06](docs/06-troubleshooting.md#1-can-the-matter-server-hear-the-border-router)). If you see nothing, fix the switches (docs/02) and the firewall (docs/01) before anything else.
2. Once you can see the border router's announcement, add the route by hand and pair one device as a test (docs/04, step 1, and docs/05).
3. If that works, deploy the sidecar so it survives restarts (docs/04, step 2).

## Things that may surprise you

- **Wi-Fi Matter working proves nothing about Thread.** Different path, different requirements.
- **IPv4 working proves nothing about IPv6 multicast.** Switches filter the two separately (IGMP vs MLD).
- **You don't need IPv6 internet.** Everything here uses private `fd…` addresses. My ISP IPv6 still isn't working, and none of this needed it.
- **Apple Home may show Home Assistant as "Matter Test".** That's how Apple labels the Matter server's controller, not a mistake on your part.
- **Turn on pairing mode from the app that already owns the device** (Apple Home, Google Home…), then paste the code into Home Assistant. Both keep working (Matter "multi-admin").

## Credits and related work

- Home Assistant community thread on the same Synology kernel issue: [Matter over Thread with Apple TV TBR on Synology NAS (kernel 4.4)](https://community.home-assistant.io/t/matter-over-thread-with-apple-tv-tbr-on-synology-nas-kernel-4-4-fix-for-missing-accept-ra-rt-info-max-plen/1011565)
- An alternative route listener: [astubbs/ipv6-route-listener](https://github.com/astubbs/ipv6-route-listener)
- [Home Assistant Matter integration docs](https://www.home-assistant.io/integrations/matter/)
