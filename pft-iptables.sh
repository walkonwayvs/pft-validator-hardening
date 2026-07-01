#!/bin/bash
#
# pft-iptables.sh - firewall hardening for a Post Fiat validator node
#
# Why this exists:
#   Docker publishes container ports by writing its own iptables rules at a
#   layer BELOW ufw. This means a container port can be reachable from the
#   public internet even when ufw is active and denying by default. On a Post
#   Fiat validator this exposes the admin RPC port (5005) to the world unless
#   you explicitly restrict it in Docker's own chain, DOCKER-USER.
#
# What this does:
#   1. Waits for the DOCKER-USER chain to exist (it only appears after Docker
#      starts).
#   2. Rate-limits the public peer port (2559) to blunt connection-flood abuse.
#   3. Blocks external access to the admin RPC port (5005) while still allowing
#      localhost and the internal Docker bridge network (so the local
#      healthcheck sidecar keeps working).
#
# iptables rules do NOT survive a reboot on their own. This script is meant to
# be run on every boot by the companion systemd unit (pft-iptables.service),
# which waits for Docker before running it.
#
# Ports are set as variables below - change them if your setup differs.

set -u

PEER_PORT="${PFT_PEER_PORT:-2559}"    # public peer port
ADMIN_PORT="${PFT_ADMIN_PORT:-5005}"  # admin RPC - must NOT be public

# --- Wait for the DOCKER-USER chain to exist -------------------------------
for i in {1..30}; do
  iptables -L DOCKER-USER -n &>/dev/null && break
  sleep 2
done

# --- Rate limiting on the public peer port ---------------------------------
iptables -I DOCKER-USER -j RETURN
iptables -I DOCKER-USER -p tcp --dport "$PEER_PORT" -m state --state NEW -j DROP
iptables -I DOCKER-USER -p tcp --dport "$PEER_PORT" -m state --state NEW -m limit --limit 100/second --limit-burst 50 -j ACCEPT
iptables -I DOCKER-USER -p tcp --dport "$PEER_PORT" -m connlimit --connlimit-above 50 -j DROP
iptables -I DOCKER-USER -p tcp --dport "$PEER_PORT" -m state --state ESTABLISHED,RELATED -j ACCEPT

# --- Block external access to the admin RPC port ---------------------------
# Allow localhost and the internal Docker bridge network; drop everything else.
iptables -I DOCKER-USER -p tcp --dport "$ADMIN_PORT" -s 127.0.0.1 -j ACCEPT
iptables -I DOCKER-USER -p tcp --dport "$ADMIN_PORT" -s 172.16.0.0/12 -j ACCEPT
iptables -I DOCKER-USER -p tcp --dport "$ADMIN_PORT" -j DROP

echo "pft-iptables: rules applied (peer port $PEER_PORT rate-limited, admin port $ADMIN_PORT restricted to local)."
