{
  homebrew.taps = [
    {
      name = "anomalyco/tap";
      trusted = true;
    }
  ];
  # Upstream's tap; homebrew-core's `opencode` formula lags behind releases
  homebrew.brews = ["anomalyco/tap/opencode-v2"];
}
