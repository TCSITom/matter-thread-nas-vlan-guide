# 6. Troubleshooting toolkit

Work from the bottom up: first can we hear the border router, then do we have the route, then can it answer back. Every command below runs **over SSH on the NAS** and looks at the network **from inside the Matter server container**. The NAS's own shell can't see macvlan traffic properly (docs/03).

Throwaway shell inside the Matter server's network:

```sh
sudo docker run --rm -it --cap-add NET_ADMIN --network container:matter-server alpine:3.20 sh
apk add --no-cache tcpdump iproute2 ndisc6 iputils
```

## 1. Can the Matter server hear the border router?

Capture router advertisements (ICMPv6 type 134) for about 11 minutes, which is several announcement intervals:

```sh
sudo docker run --rm -it --network container:matter-server alpine:3.20 \
  sh -c "apk add --no-cache tcpdump >/dev/null && timeout 660 tcpdump -n -vv -i eth0 'icmp6 and ip6[40] == 134'"
```

**Good:** two kinds of announcement:
- From the **border router**: `route info option … fdxx:xxxx:xx::/64 … lifetime=1800s`, every 3 minutes or so.
- From the **firewall**: `prefix info option … fd00:50::/64, Flags [onlink, auto]`.

**Nothing at all:** IPv6 multicast isn't reaching the NAS. Check MLD snooping on **every** switch (docs/02).

**Only the firewall's:** the border router is on a different VLAN, has no IPv6, or is on a path that still filters multicast.

**Only the border router's:** router advertisements are off on the firewall's IoT VLAN (docs/01).

To capture **all** IPv6 traffic from the border router while you toggle a device (to see whether it speaks IPv6 at all):

```sh
tcpdump -n -i eth0 'ip6 and ether host <border-router-MAC>'
```

## 2. Does the Matter server have the route?

```sh
sudo docker exec matter-server ip -6 route
```

You want a line like this one:

```
fdxx:xxxx:xx::/64 via fe80::<border-router> dev eth0 ...
```

If it's missing, see docs/04 (or the sysctls in docs/03).

## 3. Can it reach the Thread network?

From the throwaway shell:

```sh
ping -6 -c 3 <border-router-fe80>%eth0            # the border router itself, link-local
ip -6 route get <a Thread device address>          # should say "via fe80::<border-router>"
```

You can find Thread device addresses with Bonjour from a Mac on the same network:

```sh
dns-sd -B _matter._tcp            # list Matter operational instances (Ctrl-C to stop)
dns-sd -L <instance> _matter._tcp # look up one instance's SRV hostname
dns-sd -G v4v6 <hostname>         # its addresses: Thread devices have fdxx:xxxx:xx:: addresses
```

## 4. Is the IoT VLAN prefix on-link for the border router?

The border router needs the firewall's announcement (step 1, "prefix info option") to reply to `fd00:50::/64`. In SonicWall: **Monitor → Tools & Monitors → Packet Monitor**, with an IPv6 / ICMPv6 filter, shows the firewall's own RAs and neighbour discovery with the border router. "Generated" and "Received" rows between the firewall and the border router's `fe80::` mean they see each other.

## 5. Matter server logs

```sh
sudo docker logs --tail 100 -f matter-server
```

| Log line | Meaning |
|---|---|
| `Established secure session with Device` | Reached the device over Thread |
| `Commissioning complete` / `successful` | Paired |
| `Subscription failed … Timeout` then `Re-Subscription succeeded` | A brief Thread hiccup that recovered. Fine if it happens occasionally |
| Timeouts before any session | Route or multicast problem (steps 1–3) |

## Quick checklist

- [ ] Border router and Matter server are on the same VLAN
- [ ] MLD snooping is off (or has a querier) on every switch in the path
- [ ] The firewall sends RAs for the IoT VLAN's ULA prefix
- [ ] The Matter server has an `fd…` address and a default route `proto ra`
- [ ] The border router's RA with a route info option is visible from the Matter server
- [ ] The `fdxx…` Thread route is in the Matter server's routing table (sidecar or sysctl)
- [ ] Pairing mode was turned on from the app that already owns the device
