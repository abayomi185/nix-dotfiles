{
  description = "NixOS configuration, Yay!";

  inputs = {
    # Nixpkgs
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.11";

    # Also see the 'unstable-packages' overlay at 'overlays/default.nix'.
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    # For bleeding edge packages
    nixpkgs-master.url = "github:nixos/nixpkgs/master";

    # Darwin
    nixpkgs-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    nix-homebrew.url = "github:zhaofengli-wip/nix-homebrew";
    homebrew-bundle = {
      url = "github:homebrew/homebrew-bundle";
      flake = false;
    };
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };

    # Home manager
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs-unstable";

    home-manager-stable.url = "github:nix-community/home-manager/release-26.11";
    home-manager-stable.inputs.nixpkgs.follows = "nixpkgs-stable";

    # Hardware support
    hardware.url = "github:nixos/nixos-hardware";

    # AGS
    ags = {
      url = "github:Aylur/ags";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # Dev
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # Sops
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # Nix Colors
    nix-colors.url = "github:misterio77/nix-colors";

    compose2nix = {
      url = "github:aksiksi/compose2nix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    sonamesh = {
      url = "git+ssh://git@github.com/abayomi185/sonamesh.git?rev=70f64342d99f284267d5089397f2119ec2dc5999&shallow=1";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # UniFi OS Server
    unifi-os-server.url = "github:rcambrj/unifi-os-server";

    # Terraform JSON from Nix (infra/)
    terranix = {
      url = "github:terranix/terranix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Secrets
    nix-secrets = {
      url = "git+ssh://git@github.com/abayomi185/nix-secrets.git?ref=main&shallow=1";
      flake = false;
    };

    # Wezterm
    wezterm = {
      url = "github:wez/wezterm?dir=nix";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # llama.cpp
    llama-cpp = {
      url = "github:ggml-org/llama.cpp";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Raspberry Pi
    # Tracking the develop branch: main is still on 6.12, develop has
    # 6.18.33 (see nvmd/nixos-raspberrypi#191). Switch back to `main`
    # once nvmd cuts a release that brings 6.18 to main.
    nixos-raspberrypi = {
      url = "github:nvmd/nixos-raspberrypi/develop";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # Intel iGPU SR-IOV driver (knode4 guest). Keep the tag in step with the
    # i915-sriov-dkms .deb installed on the pve-firewall host.
    i915-sriov = {
      url = "github:strongtz/i915-sriov-dkms/2026.11.26";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # Nitora
    nitora = {
      url = "github:abayomi185/nitora";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };

  outputs = {
    self,
    home-manager,
    nix-homebrew,
    rust-overlay,
    sops-nix,
    ...
  } @ inputs: let
    inherit (self) outputs;
    # Supported systems for your flake packages, shell, etc.
    systems = [
      "aarch64-linux"
      "x86_64-linux"
      "aarch64-darwin"
      "x86_64-darwin"
    ];
    # This is a function that generates an attribute by calling a function you
    # pass to it, with each system as an argument
    forAllSystems = inputs.nixpkgs-stable.lib.genAttrs systems;
  in {
    # Your custom packages
    # Accessible through 'nix build', 'nix shell', etc
    packages = forAllSystems (
      system: let
        pkgs = import inputs.nixpkgs-stable {
          inherit system;
          overlays = [(import rust-overlay)];
        };
      in
        import ./pkgs {inherit pkgs;}
    );

    # 'nix flake check' evaluates every NixOS host and builds the checks below
    checks = forAllSystems (
      system: let
        pkgs = inputs.nixpkgs-stable.legacyPackages.${system};
        inherit (pkgs) lib;
      in
        {
          # Also run by CI, so it must not touch the private inputs
          lint =
            pkgs.runCommand "lint" {
              nativeBuildInputs = with pkgs; [alejandra deadnix shellcheck statix];
            } ''
              cd ${self}
              fail=0
              generated=pkgs/_sources
              alejandra --check --exclude ./$generated . || fail=1
              deadnix --fail --exclude $generated -- . || fail=1
              statix check . || fail=1
              # yabai scripts are vendored
              find . -name '*.sh' -not -path '*/yabai/*' -exec shellcheck {} + || fail=1
              if grep -rnE 'with (lib|config);' --include='*.nix' .; then
                echo "Name the attributes (lib.x, config.x) rather than opening the whole scope"
                fail=1
              fi
              [ $fail = 0 ] && touch $out
            '';

          # 'nix flake check' skips these outputs; evaluate them without building
          eval-hosts = pkgs.writeText "eval-hosts" (lib.concatMapStringsSep "\n"
            (drv: builtins.unsafeDiscardStringContext drv.drvPath)
            (lib.mapAttrsToList (_: h: h.config.system.build.toplevel) self.darwinConfigurations
              ++ lib.mapAttrsToList (_: h: h.activationPackage) self.homeConfigurations));
        }
        # VM tests, run with 'nix build .#checks.x86_64-linux.<name>'
        // lib.optionalAttrs (system == "x86_64-linux") {
          yhld-serv1 = import ./hosts/yhld-serv1/test.nix {inherit inputs outputs;};
        }
    );

    # Formatter for your nix files, available through 'nix fmt'
    # Other options beside 'alejandra' include 'nixpkgs-fmt'
    formatter = forAllSystems (system: inputs.nixpkgs-stable.legacyPackages.${system}.alejandra);

    # OpenTofu stacks rendered by terranix
    # Usage: nix run .#unifi -- plan
    apps = forAllSystems (system: let
      pkgs = inputs.nixpkgs-unstable.legacyPackages.${system};
      tofuStack = name: providers: let
        config = inputs.terranix.lib.terranixConfiguration {
          inherit system;
          modules = [./infra/${name}];
        };
        tofu = pkgs.opentofu.withPlugins providers;
      in {
        type = "app";
        program = toString (pkgs.writeShellScript "tofu-${name}" ''
          set -euo pipefail
          cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)/infra/${name}"
          install -m 644 ${config} config.tf.json
          export PATH=${tofu}/bin:$PATH
          exec ${pkgs.sops}/bin/sops exec-env secrets.enc.yaml \
            "tofu init -input=false -upgrade >/dev/null && tofu $(printf '%q ' "$@")"
        '');
      };
    in {
      # NOTE: pinned ahead of nixpkgs (0.59) for unifi_device_port and port
      # override fixes; switch back to p.ubiquiti-community_unifi once >= 0.65.
      unifi = tofuStack "unifi" (p: [
        (p.mkProvider {
          owner = "ubiquiti-community";
          repo = "terraform-provider-unifi";
          rev = "v0.65.0";
          hash = "sha256-Sjmg3WIQ9nyKNZllfUKK4zJfdxGABIMx6HLWwiDKuBM=";
          vendorHash = "sha256-UBxcPzgxYweXQ5x67zzO/lRY9YlHzOo09Hz531WmLuw=";
          homepage = "https://registry.terraform.io/providers/ubiquiti-community/unifi";
          spdx = "MPL-2.0";
        })
      ]);
    });

    # Your custom packages and modifications, exported as overlays
    overlays = import ./overlays {inherit inputs;};
    # Reusable nixos modules you might want to export
    # These are usually stuff you would upstream into nixpkgs
    nixosModules = import ./modules/nixos;
    # Reusable home-manager modules you might want to export
    # These are usually stuff you would upstream into home-manager
    homeManagerModules = import ./modules/home-manager;
    # For darwin-specific modules
    darwinModules = import ./modules/darwin;

    # NixOS configuration entrypoint
    # Available through 'nixos-rebuild --flake .#your-hostname'
    nixosConfigurations = {
      # NOTE: x1c6 is retired (device gone); kept for reference.
      # x1c6 = inputs.nixpkgs-stable.lib.nixosSystem {
      #   specialArgs = {inherit inputs outputs;};
      #   modules = [
      #     # > Our main nixos configuration file <
      #     ./hosts/x1c6/configuration.nix
      #     home-manager.nixosModules.home-manager
      #     {
      #       # home-manager.useGlobalPkgs = true;
      #       home-manager.useUserPackages = true;
      #       home-manager.extraSpecialArgs = {inherit inputs outputs inputs.nix-colors;};
      #       home-manager.users.yomi = import ./hosts/x1c6/home.nix;
      #       home-manager.sharedModules = [
      #         inputs.sops-nix.homeManagerModules.sops
      #       ];
      #     }
      #   ];
      # };

      firewall = inputs.nixpkgs-stable.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules = [
          ./hosts/firewall/configuration.nix
          inputs.disko.nixosModules.disko
          sops-nix.nixosModules.sops
          outputs.nixosModules.sops
        ];
      };
    };

    # Kubernetes cluster definition
    nixosConfigurations = {
      knode1 = import ./hosts/knode/default.nix {
        inherit inputs outputs;
        pNodeId = "1";
        pClusterAddress = "10.0.7.41";
        pK3sRole = "server";
        pK3sClusterInit = true;
        pK3sServerId = "";
      };
      knode2 = import ./hosts/knode/default.nix {
        inherit inputs outputs;
        pNodeId = "2";
        pClusterAddress = "10.0.7.42";
        pK3sRole = "agent";
        pNodeLabels = ["yomitosh.media/ingress=true"];
      };
      knode3 = import ./hosts/knode/default.nix {
        inherit inputs outputs;
        pNodeId = "3";
        pClusterAddress = "10.0.7.43";
        pK3sRole = "agent";
        pNodeLabels = ["yomitosh.media/ingress=true"];
      };
      knode4 = import ./hosts/knode/default.nix {
        inherit inputs outputs;
        pNodeId = "4";
        pK3sRole = "agent";
      };
      # Dedicated NVIDIA GPU node; see hosts/knode/nvidia.nix.
      knode6 = import ./hosts/knode/default.nix {
        inherit inputs outputs;
        pNodeId = "6";
        pClusterAddress = "10.0.7.46";
        pK3sRole = "agent";
        pNodeLabels = ["yomitosh.media/gpu=nvidia"];
        pNodeTaints = ["dedicated=gpu:NoSchedule"];
      };
    };

    # Server and LXC node definitions
    nixosConfigurations = {
      # YHLD-SERV1: Incus host, NAS
      yhld-serv1 = import ./hosts/yhld-serv1/default.nix {
        inherit inputs outputs;
      };
      sonamesh = import ./hosts/sonamesh/default.nix {
        inherit inputs outputs;
      };
      # TODO: Unable to get this working in LXC due to Nix driver installation
      # machine-learning = import ./hosts/lxc/machine-learning/default.nix {
      #   inherit inputs outputs;
      # };
      home-assistant = import ./hosts/home-assistant/default.nix {
        inherit inputs outputs;
      };
      video-recorder = import ./hosts/video-recorder/default.nix {
        inherit inputs outputs;
      };
      agent-host = import ./hosts/agent-host/default.nix {
        inherit inputs outputs;
      };

      yhld-vpsr1 = import ./hosts/yhld-vpsr1/default.nix {
        inherit inputs outputs;
      };

      # NixOS Anywhere targets
      nixos-anywhere-generic = inputs.nixpkgs-stable.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules = [
          inputs.disko.nixosModules.disko
          ./hosts/nixos-anywhere/configuration.nix
        ];
      };
      nixos-anywhere-generic-nvme = inputs.nixpkgs-stable.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules = [
          inputs.disko.nixosModules.disko
          ./hosts/nixos-anywhere/configuration.nix
          ./hosts/nixos-anywhere/disk-config-nvme.nix
        ];
      };

      # LiveCD target
      livecd = inputs.nixpkgs-stable.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {inherit inputs outputs;};
        modules = [
          ./hosts/livecd/configuration.nix
        ];
      };
    };

    # Raspberry Pi 4 travel router
    nixosConfigurations = {
      travel-router = import ./hosts/travel-router/default.nix {
        inherit inputs outputs;
      };
    };

    darwinConfigurations = {
      # Mac 13,1
      Mac-Studio = inputs.nixpkgs-darwin.lib.darwinSystem {
        specialArgs = {
          inherit inputs outputs;
        };
        modules = [
          # > Our main nixos configuration file <
          ./hosts/mstdo/configuration.nix
          home-manager.darwinModules.home-manager
          nix-homebrew.darwinModules.nix-homebrew
          {
            nixpkgs.hostPlatform = "aarch64-darwin";

            # home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = {inherit inputs outputs;};
            home-manager.users.yomi = import ./hosts/mstdo/home.nix;
            home-manager.sharedModules = [
              inputs.sops-nix.homeManagerModules.sops
            ];
          }
        ];
      };

      # MacBook Pro 18,4
      MacBook-Pro-14 = inputs.nixpkgs-darwin.lib.darwinSystem {
        specialArgs = {
          inherit inputs outputs;
        };
        modules = [
          # > Our main nixos configuration file <
          ./hosts/mbp14/configuration.nix
          home-manager.darwinModules.home-manager
          nix-homebrew.darwinModules.nix-homebrew
          {
            nixpkgs.hostPlatform = "aarch64-darwin";

            # Use nixpkgs-unstable as the default pkgs for this host
            # NOTE: nixpkgs.config is ignored when nixpkgs.pkgs is set;
            # overlays from nixpkgs.overlays are still applied
            nixpkgs.pkgs = import inputs.nixpkgs-unstable {
              system = "aarch64-darwin";
              config.allowUnfree = true;
            };

            # home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = {inherit inputs outputs;};
            home-manager.users.yomi = import ./hosts/mbp14/home.nix;
            home-manager.sharedModules = [
              inputs.sops-nix.homeManagerModules.sops
            ];
          }
        ];
      };
    };

    # Standalone home-manager configuration entrypoint
    # Available through 'home-manager --flake .#your-username@your-hostname'
    homeConfigurations = {
      "yomi@A-MacBook-Pro-eth" = home-manager.lib.homeManagerConfiguration {
        pkgs = inputs.nixpkgs-stable.legacyPackages.aarch64-darwin; # Home-manager requires 'pkgs' instance
        extraSpecialArgs = {inherit inputs outputs;};
        modules = [
          ./hosts/mstdo/home.nix
          inputs.sops-nix.homeManagerModules.sops
        ];
      };

      "yomi@MacBook-Pro-14" = home-manager.lib.homeManagerConfiguration {
        pkgs = inputs.nixpkgs-unstable.legacyPackages.aarch64-darwin;
        extraSpecialArgs = {inherit inputs outputs;};
        modules = [
          ./hosts/mbp14/home.nix
          inputs.sops-nix.homeManagerModules.sops
        ];
      };

      "ml@machine-learning" = home-manager.lib.homeManagerConfiguration {
        pkgs = import inputs.nixpkgs-unstable {
          system = "x86_64-linux";
          overlays = [
            outputs.overlays.unstable-packages
            outputs.overlays.stable-packages
          ];
        };
        extraSpecialArgs = {
          inherit inputs outputs;
          llamaServerApiKeyFile = "/home/ml/.config/llama-server/api-keys";
        };
        modules = [
          ./hosts/lxc/machine-learning/home.nix
        ];
      };
    };
  };
}
