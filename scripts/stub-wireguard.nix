# Placeholder for nix-secrets shared/wireguard.nix, used by check-hosts --stub.
# Keep the shape in step with the real file. All values are fake.
let
  peer = n: {
    address = "10.13.13.${toString n}";
    publicKey = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  };
in {
  hub = {
    publicKey = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
    endpoint = "vpn.example.com:51820";
    listenPort = 51820;
    address = "10.13.13.1";
  };
  peers = {
    firewall = peer 2 // {allowedIPs = ["10.0.0.0/16"];};
    mbp14 = peer 14;
    mstdo = peer 15;
    travel-router = peer 20;
  };
}
