# Keeps node_modules, .venv and other rebuildable folders out of Time Machine.
{config, ...}: {
  homebrew.brews = ["asimov"];

  # Not `brew services`: its cached runs find new folders through Spotlight,
  # which never indexes hidden ones such as ~/.t3.
  launchd.user.agents.asimov.serviceConfig = {
    ProgramArguments = ["${config.homebrew.prefix}/bin/asimov" "--no-read-cache" "--quiet"];
    StartCalendarInterval = [
      {
        Hour = 12;
        Minute = 0;
      }
    ];
    ProcessType = "Background";
  };
}
