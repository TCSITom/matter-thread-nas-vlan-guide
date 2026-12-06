# 3. Synology: Docker, macvlan and IPv6

## Why macvlan

Home Assistant and the Matter server need to be **real devices on the IoT VLAN**: their own MAC and IP addresses, with multicast received directly. The default Docker bridge network (NAT) breaks multicast and IPv6 discovery. `network_mode: host` would put them on the NAS's own LAN, not the IoT VLAN. A **macvlan** network attached to the NAS's IoT VLAN interface gives each container its own presence on that VLAN.

## 1. Give the NAS a leg on the IoT VLAN

DSM: **Control Panel → Network → Network Interface**. Add a VLAN interface for your IoT VLAN ID on the LAN port or bond, and make sure the switch port is tagged for that VLAN. With Open vSwitch enabled (Virtual Machine Manager installed), the Linux interface is named like `ovs_eth0.50` (port/bond name, then the VLAN ID). Find it over SSH:

```sh
ip -br link | grep '\.50'
```

The NAS host doesn't need its own IPv6 address on this interface.

## 2. Create the macvlan network with IPv6

Over SSH (Container Manager's UI can't create macvlan networks):

```sh
sudo docker network create -d macvlan \
  --subnet=192.168.50.0/24 --gateway=192.168.50.1 \
  --ip-range=192.168.50.0/29 \
  --ipv6 --subnet=fd00:50::/64 --gateway=fd00:50::1 \
  -o parent=ovs_eth0.50 \
  macvlan_iot
```

- `--ip-range` limits Docker to a small block (here .0–.7). **Exclude that block from the firewall's DHCP scope.**
- The IPv6 `--subnet` and `--gateway` must match the prefix the firewall announces (docs/01).
- Docker gives each container the next free address in each range. Set `ipv4_address` / `ipv6_address` in compose if you want them pinned.

## 3. Put Home Assistant and the Matter server on it

Both containers join `macvlan_iot` (marked `external: true` in compose). See [files/docker-compose.yaml](../files/docker-compose.yaml) for the Matter server. In Home Assistant, point the Matter integration at `ws://<matter-server IPv4>:5580/ws`.

Check that the Matter server has IPv6 and is listening to router advertisements:

```sh
sudo docker exec matter-server ip -6 addr show eth0          # expect an fd00:50:: address and an fe80:: address
sudo docker exec matter-server ip -6 route                   # expect "default via fe80::… proto ra" from your firewall
sudo docker exec matter-server cat /proc/sys/net/ipv6/conf/eth0/accept_ra   # 1 or 2 is fine
```

## Known macvlan quirk

**The NAS host can't talk to its own macvlan containers** (a Linux macvlan limitation). Ping or `curl` from the NAS's SSH shell to 192.168.50.3 fails even when everything works. Test from another machine, or from **inside** the container's network:

```sh
sudo docker run --rm -it --network container:matter-server alpine:3.20 sh
```

This trick is used throughout [docs/06](06-troubleshooting.md). It starts a throwaway Alpine shell that shares the Matter server's network.

## The Synology kernel limitation (why the sidecar exists)

Thread border routers announce the Thread network as a **Route Information Option** inside their router advertisements. Linux only installs those routes if the kernel supports `net.ipv6.conf.<if>.accept_ra_rt_info_max_plen`, which needs `CONFIG_IPV6_ROUTE_INFO`.

Check whether your NAS supports it:

```sh
ls /proc/sys/net/ipv6/conf/all/ | grep rt_info
```

- **Nothing printed** (Synology DSM 7.x on kernel 4.4, and some other NAS units): the kernel can't learn the route. Use the sidecar in [docs/04](04-thread-route-sidecar.md).
- **`accept_ra_rt_info_max_plen` exists:** you may not need the sidecar. Set these on the Matter server container instead, and check the result with `ip -6 route`:

  ```yaml
      sysctls:
        - net.ipv6.conf.eth0.accept_ra=1
        - net.ipv6.conf.eth0.accept_ra_rt_info_max_plen=64
  ```

  Older Docker versions reject per-interface (`eth0`) sysctls. If yours does, try `all` instead. I haven't been able to test this path, because my NAS doesn't support it.
