# K-Node

Kubernetes cluster runs in Proxmox VMs.

Current roles:
- `knode1`: k3s server
- `knode2`: k3s agent
- `knode3`: k3s agent
- `knode4`: k3s agent
- `knode6`: k3s agent, dedicated NVIDIA GPU node (taint `dedicated=gpu:NoSchedule`,
  label `yomitosh.media/gpu=nvidia`). An Incus VM on YHLD-SERV1 with the RTX 3090
  passed through; see nix-dotfiles `hosts/yhld-serv1/instances.nix`.

Initial install is done with `nixos-anywhere`.

SOPS decrypts `k3s_token` with `/root/.ssh/id_ed25519`, so you must copy the
shared private key to the node before re-running activation.

```bash
export NODE_NUM=1 # Replace with the node number you want to update (1, 2, 3, 4)
ssh root@knode${NODE_NUM}.internal.yomitosh.media "install -d -m 700 /root/.ssh"
rsync -avP id_ed25519 id_ed25519.pub root@knode${NODE_NUM}.internal.yomitosh.media:/root/.ssh/

# If additional authorized_keys are needed, you can copy them to the node and then run the following command to set correct permissions. Otherwise, you can skip this step.
# ssh root@knode${NODE_NUM}.internal.yomitosh.media "chown -R root:root /root/.ssh /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys"
ssh root@knode${NODE_NUM}.internal.yomitosh.media "chmod 600 /root/.ssh/id_ed25519 && chmod 644 /root/.ssh/id_ed25519.pub && /run/current-system/bin/switch-to-configuration switch"
```

To apply configuration changes from this repo:

```bash
export NODE_NUM=1 # Replace with the node number you want to update (1, 2, 3, 4)
sudo nixos-rebuild switch \
  --flake .#knode${NODE_NUM} \
  --target-host root@knode${NODE_NUM}.internal.yomitosh.media
```

To run from macOS:

```sh
export NODE_NUM=1 # Replace with the node number you want to update (1, 2, 3, 4)
nix run nixpkgs#nixos-rebuild -- switch \
  --flake .#knode${NODE_NUM} \
  --target-host root@knode${NODE_NUM}.internal.yomitosh.media
```

## etcd snapshots

k3s servers snapshot etcd every 6h to R2 bucket `home-lab-etcd-snapshots`
(home Cloudflare account) and keep 28. Manual snapshot on knode1:

```sh
k3s etcd-snapshot save --config /run/secrets/rendered/k3s-config.yaml
```

A restore needs `k3s_token` and `k3s_encryption_config`
(`/var/lib/rancher/k3s/server/cred/encryption-config.json`) from nix-secrets
`hosts/knode/default.enc.yaml`. See
[k3s backup and restore](https://docs.k3s.io/datastore/backup-restore).

To test intel gpu passthrough on knode4:

```bash
nix shell nixpkgs#intel-media-driver -c bash
intel_gpu_top
```

To check the NVIDIA GPU and its CDI spec on knode6:

```bash
nvidia-smi
nvidia-ctk cdi list
```
