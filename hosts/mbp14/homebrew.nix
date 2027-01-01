{outputs, ...}: {
  imports = [
    # Add main homebrew module
    outputs.darwinModules.homebrew

    # Brews - See ../../modules/darwin/brews/default.nix
    outputs.darwinModules.brews.group_armDev
    outputs.darwinModules.brews.group_mobileDev
    outputs.darwinModules.brews.group_awsDev
    # outputs.darwinModules.brews.group_azureDev
    # outputs.darwinModules.brews.docker # Using OrbStack
    outputs.darwinModules.brews.asimov
    outputs.darwinModules.brews.chrome-devtools-mcp
    outputs.darwinModules.brews.elevenlabs
    outputs.darwinModules.brews.hf
    outputs.darwinModules.brews.imagemagick
    outputs.darwinModules.brews.omlx
    outputs.darwinModules.brews.opencode
    outputs.darwinModules.brews.sdl2

    # Casks - See ../../modules/darwin/casks/default.nix
    outputs.darwinModules.casks.affinity
    outputs.darwinModules.casks.antigravity-cli
    outputs.darwinModules.casks.audacity
    outputs.darwinModules.casks.autodesk-fusion
    outputs.darwinModules.casks.bambu-studio
    outputs.darwinModules.casks.blender
    outputs.darwinModules.casks.bruno
    outputs.darwinModules.casks.calibre
    outputs.darwinModules.casks.chatgpt
    outputs.darwinModules.casks.claude
    outputs.darwinModules.casks.claude-code
    outputs.darwinModules.casks.coconutbattery
    outputs.darwinModules.casks.codex
    outputs.darwinModules.casks.codex-app
    outputs.darwinModules.casks.devtoys
    outputs.darwinModules.casks.diffusionbee
    outputs.darwinModules.casks.etcher
    outputs.darwinModules.casks.expo-orbit
    outputs.darwinModules.casks.firefox
    outputs.darwinModules.casks.freecad
    outputs.darwinModules.casks.google-chrome
    outputs.darwinModules.casks.handbrake
    outputs.darwinModules.casks.handy
    outputs.darwinModules.casks.heroic
    outputs.darwinModules.casks.hex
    outputs.darwinModules.casks.home-assistant
    outputs.darwinModules.casks.iina
    outputs.darwinModules.casks.jlcone
    outputs.darwinModules.casks.karabiner-elements
    outputs.darwinModules.casks.kicad
    outputs.darwinModules.casks.losslesscut
    outputs.darwinModules.casks.macs-fan-control
    outputs.darwinModules.casks.moonlight
    outputs.darwinModules.casks.obs
    outputs.darwinModules.casks.obsidian
    outputs.darwinModules.casks.ocenaudio
    outputs.darwinModules.casks.orbstack
    outputs.darwinModules.casks.orcaslicer-nightly
    outputs.darwinModules.casks.propresenter
    outputs.darwinModules.casks.protonvpn
    outputs.darwinModules.casks.raspberry-pi-imager
    outputs.darwinModules.casks.raycast
    outputs.darwinModules.casks.scroll-reverser
    outputs.darwinModules.casks.solidcraft
    outputs.darwinModules.casks.spotify
    outputs.darwinModules.casks.steam
    outputs.darwinModules.casks.stremio
    outputs.darwinModules.casks.sublime-text
    outputs.darwinModules.casks.t3-code-nightly
    outputs.darwinModules.casks.textream
    outputs.darwinModules.casks.thinkorswim
    outputs.darwinModules.casks.xcodes-app
    outputs.darwinModules.casks.zen
  ];

  nix-homebrew = {
    enable = true;
    enableRosetta = true;
    user = "yomi";
    autoMigrate = true;
    extraEnv = {
      HOMEBREW_NO_ANALYTICS = "1";
    };
  };

  homebrew.onActivation.cleanup = "uninstall";
}
