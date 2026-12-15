# Sends the hottest JBOD drive temperature to the fan controller (ESPHome
# yhld-dkfn1) every minute. The controller runs the fan curve and goes to
# full speed when updates stop, so an incomplete reading sends nothing.
{
  config,
  pkgs,
  ...
}: {
  sops.secrets.jbod-fan-password = {};

  systemd.services.jbod-cooling = {
    startAt = "minutely";
    path = [pkgs.util-linux pkgs.smartmontools pkgs.jq pkgs.curl];
    serviceConfig.TimeoutStartSec = "50s";
    script = ''
      hottest=0 drives=0
      for d in $(lsblk -dnpo NAME,TRAN | awk '$2 == "sas" {print $1}'); do
        t=$(smartctl -A -j "$d" | jq -e .temperature.current) || continue
        drives=$((drives + 1))
        if [ "$t" -gt "$hottest" ]; then hottest=$t; fi
      done
      if [ "$drives" -ne 8 ]; then
        echo "read $drives of 8 drives" >&2
        exit 1
      fi
      printf 'user = "jbod:%s"\n' "$(<${config.sops.secrets.jbod-fan-password.path})" |
        curl -fsS -m 10 -K - -X POST \
          "http://yhld-dkfn1.internal.yomitosh.media/number/Hottest%20drive/set?value=$hottest"
    '';
  };
}
