# pft-validator-hardening

**Firewall hardening for a Post Fiat validator node — closes the admin RPC port
that Docker silently exposes past your firewall.**

## The problem this solves

When you run a Post Fiat validator with Docker, Docker publishes the container's
ports by writing its **own** iptables rules at a layer *below* `ufw`. The
practical consequence: a published port can be reachable from the public
internet **even when `ufw` is active and set to deny by default**, and even
though the port never appears in your `ufw` allow list.

For a validator this is a real security exposure. The admin RPC port (**5005**)
ends up reachable from the open internet unless you explicitly restrict it in
Docker's own chain, `DOCKER-USER`. `ufw deny 5005` does **not** fix it, because
Docker never consults ufw for published ports.

This kit fixes that, and also rate-limits the public peer port to blunt
connection-flood abuse.

## What it does

1. **Waits for the `DOCKER-USER` chain** to exist (it only appears after Docker
   starts).
2. **Rate-limits the public peer port (2559)** — caps new-connection rate and
   per-source concurrent connections.
3. **Blocks external access to the admin RPC port (5005)** while still allowing
   `localhost` and the internal Docker bridge network (`172.16.0.0/12`), so a
   local healthcheck sidecar keeps working.

Because iptables rules do not survive a reboot, the included **systemd unit**
re-applies them on every boot, and is ordered to run **after** Docker so the
`DOCKER-USER` chain is present.

## Files

| File | Purpose |
|------|---------|
| `pft-iptables.sh` | The rules script. |
| `pft-iptables.service` | systemd unit that runs the script on boot, after Docker. |

## Requirements

- A Linux validator host using Docker (tested on Ubuntu 22.04)
- `iptables` and `systemd` (standard on Ubuntu)
- Root / sudo access

## Install

```bash
# 1. Place the script and make it executable
sudo cp pft-iptables.sh /usr/local/bin/pft-iptables.sh
sudo chmod +x /usr/local/bin/pft-iptables.sh

# 2. Install the systemd unit
sudo cp pft-iptables.service /etc/systemd/system/pft-iptables.service

# 3. Enable it so it runs on every boot
sudo systemctl enable pft-iptables.service

# 4. Run it now (no reboot needed)
sudo systemctl start pft-iptables.service

# 5. Confirm it ran
sudo systemctl status pft-iptables.service   # expect: active (exited)
```

### Change the ports (optional)

The script defaults to peer port `2559` and admin port `5005`. Override without
editing the file:

```bash
sudo PFT_PEER_PORT=2559 PFT_ADMIN_PORT=5005 /usr/local/bin/pft-iptables.sh
```

## Verify the fix worked

From **another machine** (not the validator), check that the admin port is no
longer reachable:

```bash
curl -s --max-time 5 http://YOUR_VALIDATOR_IP:5005/   # should time out / no response
```

On the **validator itself**, confirm the chain has the expected rules:

```bash
sudo iptables -L DOCKER-USER -n --line-numbers
```

You should see the `ACCEPT` rules for localhost and `172.16.0.0/12` on the admin
port, followed by a `DROP` for everyone else, plus the rate-limit rules on the
peer port.

## Notes

- This restricts Docker-published ports specifically; it does not replace your
  normal `ufw` configuration for non-Docker traffic. Keep both.
- The internal bridge allow-rule (`172.16.0.0/12`) is what lets a local
  healthcheck/monitoring sidecar reach the admin port. Remove it only if you
  have no such sidecar.

## License

MIT
