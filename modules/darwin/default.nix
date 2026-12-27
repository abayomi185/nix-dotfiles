{
  apps = import ./apps;

  brews = import ./brews;

  casks = import ./casks;

  desktop = import ./desktop;

  homebrew = import ./homebrew.nix;

  linux-builder = import ./linux-builder.nix;

  spotlight = import ./spotlight.nix;
}
