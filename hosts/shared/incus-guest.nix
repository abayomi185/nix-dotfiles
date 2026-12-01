# Incus guest agent (`incus exec`, addresses in `incus list`) for VMs that
# boot under either Proxmox or Incus.
{
  virtualisation.incus.agent.enable = true;
  # The NixOS module starts the agent on every boot. Under Proxmox it has no
  # channel to the host, so it would fail and retry until systemd gives up,
  # leaving a failed unit. Skip it there; under Incus udev starts it as soon
  # as the channel appears.
  systemd.services.incus-agent.unitConfig.ConditionPathExists = "/dev/virtio-ports/org.linuxcontainers.incus";
}
