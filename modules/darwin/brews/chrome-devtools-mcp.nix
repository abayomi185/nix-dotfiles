{
  homebrew.brews = [
    "chrome-devtools-mcp"
    # Its dependency; keep it off PATH so the shell uses Node from Nix
    {
      name = "node";
      link = false;
    }
  ];
}
