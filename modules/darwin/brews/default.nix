{
  group_armDev = import ./groups/arm-dev.nix;
  group_mobileDev = import ./groups/mobile-dev.nix;
  group_awsDev = import ./groups/aws-dev.nix;
  group_azureDev = import ./groups/azure-dev.nix;

  asimov = import ./asimov.nix;
  chrome-devtools-mcp = import ./chrome-devtools-mcp.nix;
  docker = import ./docker.nix;
  elevenlabs = import ./elevenlabs.nix;
  hf = import ./hf.nix;
  imagemagick = import ./imagemagick.nix;
  llama-swap = import ./llama-swap.nix;
  omlx = import ./omlx.nix;
  opencode = import ./opencode.nix;
  sdl2 = import ./sdl2.nix;

  # Default brews that don't fit into a specific group
  homebrew.brews = ["python@3.12"];
}
