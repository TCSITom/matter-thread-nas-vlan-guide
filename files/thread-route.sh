#!/bin/sh
# thread-route: a tiny sidecar that teaches a Docker container how to reach
# a Thread network announced by a Thread border router (Apple TV, HomePod,
# Google Nest, OTBR...).
#
# Runs inside the Matter server's network namespace
# (network_mode: "service:matter-server" in docker-compose).
#
# Why it exists: some NAS kernels (for example Synology DSM 7.x on kernel 4.4)
# accept IPv6 Router Advertisements but ignore the "Route Information Option"
# inside them. That option is how a Thread border router says "the Thread
# network (fdxx:xxxx:xxxx::/64) is reachable through me". Without it, the
# Matter server can't reach Thread devices, so commissioning and control fail.
#
# What it does: listens for Router Advertisements on eth0. For every route
# information option with an fd00::/8 prefix, from a link-local (fe80::)
# sender, it installs:
#     ip -6 route replace <prefix> via <router> dev eth0 expires <lifetime>
# A lifetime of 0 removes the route. Nothing else is touched (default
# route, on-link prefix).
#
# Settings (environment variables, all optional):
#   IFACE        interface to watch            (default eth0)
#   SKIP_PREFIX  your VLAN's own ULA prefix, which is never touched (default none)

IFACE="${IFACE:-eth0}"
SKIP_PREFIX="${SKIP_PREFIX:-}"

apk add --no-cache tcpdump iproute2 ndisc6 >/dev/null 2>&1 || {
  echo "$(date) apk add failed (does this container have internet access?), retrying in 60s"
  sleep 60; exit 1
}

echo "$(date) thread-route listening on $IFACE"

# Ask routers to announce right away, so we don't wait for the next periodic one.
( sleep 5; rdisc6 -w 3000 "$IFACE" >/dev/null 2>&1 ) &

tcpdump -l -n -vv -i "$IFACE" 'icmp6 and ip6[40] == 134' 2>/dev/null | awk -v ifc="$IFACE" -v skip="$SKIP_PREFIX" '
/router advertisement/ { src=""; for (i=1;i<=NF;i++) if ($i==">") { src=$(i-1); break }; next }
/route info option/ {
  pfx=""; lt=""
  for (i=1;i<=NF;i++) {
    if ($i ~ /\/[0-9]+,$/) { pfx=$i; sub(/,$/,"",pfx) }
    if ($i ~ /^lifetime=/) { lt=$i; sub(/^lifetime=/,"",lt); sub(/s,?$/,"",lt) }
  }
  if (pfx !~ /^fd/ || pfx == skip || src !~ /^fe80:/) next
  if (lt == "0") cmd = "ip -6 route del " pfx " dev " ifc
  else if (lt ~ /^[0-9]+$/) cmd = "ip -6 route replace " pfx " via " src " dev " ifc " expires " lt
  else cmd = "ip -6 route replace " pfx " via " src " dev " ifc
  rc = system(cmd " 2>/dev/null")
  print (rc == 0 ? "OK: " : "FAILED: ") cmd
  fflush()
}'

# tcpdump only exits when eth0 disappears, which happens when the Matter
# server container stops or restarts. Wait before exiting: if Docker restarts
# us while the Matter server is still down, the restart fails with "cannot join
# network of a non running container" and Docker gives up for good.
echo "$(date) tcpdump exited (Matter server restarting?), waiting 45s before exit"
sleep 45
exit 1
