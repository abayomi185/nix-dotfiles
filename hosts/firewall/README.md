# Firewall (NixOS router)

NixOS router running as Proxmox VM 506 on `pve-firewall`. The OPNsense
it replaced (VM 505) is stopped and kept as a rollback target — only one
runs at a time.

## Network map

| Segment            | Bridge / VLAN iface | Subnet         | Gateway     |
| ------------------ | ------------------- | -------------- | ----------- |
| WAN                | `wan0`              | DHCP           | —           |
| Native (untagged)  | `br-native`          | 10.1.1.0/24    | 10.1.1.1    |
| Infra (VLAN 5)     | `vlan-infra`         | 10.1.5.0/24    | 10.1.5.1    |
| Main (VLAN 10)     | `br-main`            | 10.1.10.0/24   | 10.1.10.1   |
| Guest (VLAN 20)    | `vlan-guest`         | 10.1.20.0/24   | 10.1.20.1   |
| IoT (VLAN 50)      | `br-iot`             | 10.1.50.0/24   | 10.1.50.1   |
| WireGuard to VPS   | `wg0`               | 10.13.13.2/32  | 10.13.13.1  |

Logical L3 interfaces use role-based names: `br-*` for bridged networks and
`vlan-*` for directly routed VLANs. Physical interfaces retain connector-based
names. `br-main` and `br-iot` bridge VLAN 10 / 50 across both trunks
(`sfp1` + `lan1`). `lan3` is an untagged `br-main` access port for the Windows
box. Guest VLAN 20 is tagged on `lan1` and permits internet access only;
configure the access point uplink to tag guest traffic with VLAN ID 20.

Services: nftables (router firewall + WAN masquerade), CAKE on `wan0`
(caps this network at 300/45 Mbit to leave room on the shared house line;
rates in `shaping.nix`), Unbound (`:53` recursive) + Dnsmasq (`:53053` local
zone + DHCP), avahi mDNS reflector (main↔infra↔IoT), chrony NTP,
qemu-guest-agent, SSH (key-only, from `br-main` + `vlan-infra`).

The k3s cluster network (10.0.7.0/24) is a Proxmox-internal bridge the
firewall does not route; only static DNS records point at it.

## UniFi forwarding

Podman translates published ports before the router filters forwarded traffic.
The following permissions apply to new connections through the published ports.

| Source | TCP host ports | UDP host ports |
| --- | --- | --- |
| Native (inform and STUN for adoption) | 8080 | 3478 |
| Main | 11443 (container 443), 8443, 6789 | — |
| Infra | 11443 (container 443), 8443, 8080 | 3478, 10001 |

Guest and other unlisted sources, direct container addresses and unlisted publications (including
5671, 28082 and the unused portal ports 8843 and 8880) are denied. Local UDP discovery on Infra remains in input.
Denied forwarding to the bridge is logged with the `nft-podman-drop:` prefix
at a limited rate. Existing tracked sessions can continue until they expire.

UniFi is the only workload on `podman0`. The bridge can initiate DNS, NTP and
HTTPS to the WAN. Review these permissions before adding another container.
No new connections from the bridge to the internal VLANs are allowed.

## Deploy

From the admin Mac. Build on yhld-serv1, never on the router: the VM has 2
cores and 2 GB, and a build there takes the network down.

```bash
nix shell nixpkgs#nixos-rebuild -c nixos-rebuild switch \
  --flake .#firewall \
  --target-host root@10.1.10.1 \
  --build-host root@yhld-serv1.internal.yomitosh.media
```

## Rebuilding from scratch (disaster recovery)

The firewall decrypts sops secrets with its own `/root/.ssh/id_ed25519`
(generated to `~/firewall-root-key/id_ed25519` on the admin box, age
recipient `&firewall` in `.sops.yaml`). Stage it so nixos-anywhere drops
it in before first boot:

```bash
mkdir -p extra-files/root/.ssh
install -m 600 ~/firewall-root-key/id_ed25519     extra-files/root/.ssh/id_ed25519
install -m 644 ~/firewall-root-key/id_ed25519.pub extra-files/root/.ssh/id_ed25519.pub

nix run github:nix-community/nixos-anywhere -- \
  --flake .#firewall \
  --extra-files extra-files \
  --generate-hardware-config nixos-generate-config \
    ./hosts/firewall/hardware-configuration.nix \
  --target-host root@firewall.<internal-domain> \
  --build-host root@firewall.<internal-domain>

rm -rf extra-files
```

## Rollback to OPNsense

VM 505 is stopped but preserved. To fall back:

```bash
# On pve-firewall
sudo qm stop  506
sudo qm start 505
```

Only one router runs at a time — they share the same physical NIC plumbing.

## Operational notes

- **DHCP pools** are `.100–.250` per subnet. Static reservations are unchanged.
- **SSH** is allowed from Main and Infra (not just Main) to avoid lockout.
- **Guest DNS** uses a dedicated unbound-guest process at `10.1.20.1:53`.
  It shares the public Blocky upstream, with a separate Unbound cache and no
  access to private resolvers. Check `systemctl status unbound-guest` separately.
- **DNS split**: Unbound on `:53` forwards `internal.yomitosh.media` and
  reverse zones to Dnsmasq on `127.0.0.1:53053`, which auto-registers DHCP
  hostnames. `do-not-query-localhost = false` must be set in Unbound, otherwise
  the loopback forward is silently blocked.
- **Cluster DNS**: `knodeN.cluster.*` → 10.0.7.4x (cluster net); bare
  `knodeN.*` → 10.1.5.7x (mgmt, via DHCP reservation).

## UniFi after a firewall reload

NixOS manages only `inet filter` and `ip nat`. Podman maintains `inet netavark`
for the UniFi controller's published ports. A full ruleset flush removes those
ports even when the container still appears healthy.

On the first switch from the old configuration, NixOS also runs the previous
deletion rules from `/run/nftables/deletions.nft`. These can flush all tables
once more. After switching, check `nft list table inet netavark` on the router.
If the UniFi forwarding rules are missing, run
`podman network reload unifi-os-server` and check for TCP 8080 again.
Verify that both the switch and AP report fresh timestamps in UniFi.
