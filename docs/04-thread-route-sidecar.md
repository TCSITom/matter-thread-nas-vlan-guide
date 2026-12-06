# 4. The thread-route sidecar

A tiny Alpine container that shares the Matter server's network, listens for the Thread border router's route announcements, and installs the route the kernel won't install itself.

- No changes to the Matter server container (no extra capabilities, no custom image).
- Only the sidecar gets `NET_ADMIN`.
- Learns the prefix and border router automatically. If your Thread network or border router changes, there's nothing to edit.
- Only touches `fd…` routes from `fe80::` (link-local) senders. It never touches your default route or your own VLAN prefix.

Files: [thread-route.sh](../files/thread-route.sh), [docker-compose.yaml](../files/docker-compose.yaml)

## Step 1: prove it by hand first (temporary, harmless)

1. Find your border router's announcement (see [docs/06 step 1](06-troubleshooting.md#1-can-the-matter-server-hear-the-border-router)). Note two things: the **sender** (`fe80::…`) and the **route info option** prefix (`fdxx:xxxx:xxxx::/64`).

   Example from mine:
   ```
   fe80::xxxx:xxxx:xxxx:xxxx > ff02::1: ICMP6, router advertisement, length 40
       hop limit 0, Flags [ipv6 only], pref medium, router lifetime 0s, ...
         route info option (24), length 16 (2):  fdxx:xxxx:xx::/64, pref=medium, lifetime=1800s
   ```
   "router lifetime 0s" is normal: a Thread border router announces a route to the Thread network, and it isn't your default router.

2. Add the route inside the Matter server's network:
   ```sh
   sudo docker run --rm --cap-add NET_ADMIN --network container:matter-server alpine:3.20 \
     sh -c "apk add --no-cache iproute2 >/dev/null && \
            ip -6 route add <THREAD_PREFIX>/64 via <BORDER_ROUTER_FE80> dev eth0 && ip -6 route"
   ```
3. Pair a Thread device ([docs/05](05-pairing-matter-multi-admin.md)). If it works, the diagnosis is confirmed.

A restart of the Matter server container removes this route, so continue to step 2.

## Step 2: deploy the sidecar

1. Copy `files/thread-route.sh` to the NAS, for example `/volume1/docker/matter-server/thread-route.sh`.
   - Check it's a **file**: `ls -l /volume1/docker/matter-server/thread-route.sh`. If the path doesn't exist when the container starts, Docker creates an empty **folder** with that name, and the sidecar crash-loops.
   - If you edit it on Windows, save with Unix (LF) line endings.
2. Add the `thread-route` service from `files/docker-compose.yaml` to your Matter server project. In Synology **Container Manager → Project → your project → YAML**, paste, save and build.
3. Set `SKIP_PREFIX` to your IoT VLAN's own prefix (e.g. `fd00:50::/64`).
4. Check it:
   ```sh
   sudo docker logs -f matter-thread-route
   # ... thread-route listening on eth0
   # OK: ip -6 route replace fdxx:xxxx:xx::/64 via fe80::... dev eth0 expires 1800

   sudo docker exec matter-server ip -6 route
   # fdxx:xxxx:xx::/64 via fe80::... dev eth0 metric 1024 pref medium
   ```
   The first `OK:` usually shows up within seconds (the script asks routers to announce), or at most one announcement interval (about 3 minutes for an Apple TV).

## Step 3: test that it survives a restart

```sh
sudo docker restart matter-server
# wait ~90 seconds
sudo docker ps --filter name=matter           # both containers "Up"
sudo docker logs --tail 5 matter-thread-route # fresh "listening" + "OK:" lines
```

**Why the 45-second wait is in the script:** the sidecar shares the Matter server's network. When the Matter server stops, the sidecar's `eth0` disappears, `tcpdump` exits, and the sidecar exits so Docker restarts it into the new network. If it exits too fast, Docker tries to restart it while the Matter server is still down, and fails with **"cannot join network of a non running container"**. When that happens, Docker **gives up permanently**. Waiting 45 seconds before exiting avoids it. I found this the hard way during testing.

## Notes

- **"expires 1800" may not show** in `ip -6 route` on older kernels (DSM's 4.4 ignores it on manually added routes). That's harmless, because the route is refreshed on every announcement (about 3 minutes).
- **More than one border router?** Each announces the same Thread prefix. The sidecar uses whichever announced most recently. That's fine, since any border router can forward to the Thread mesh.
- **Internet access:** the sidecar runs `apk add` on every start, so the container needs outbound internet (IPv4 is fine). If yours doesn't have it, build a tiny image with `tcpdump iproute2 ndisc6` baked in.
- **NAS reboot:** both containers start in order (`depends_on`), so no special handling is needed.

## Alternatives

- [astubbs/ipv6-route-listener](https://github.com/astubbs/ipv6-route-listener) does the same job with a different approach.
- If your kernel supports `accept_ra_rt_info_max_plen`, use the `sysctls` in [docs/03](03-synology-docker-macvlan.md#the-synology-kernel-limitation-why-the-sidecar-exists) instead.
