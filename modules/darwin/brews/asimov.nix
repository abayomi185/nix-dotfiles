# Keeps node_modules, .venv and other rebuildable folders out of Time Machine.
{config, ...}: {
  homebrew.brews = ["asimov"];

  # Not `brew services`: its cached runs find new folders through Spotlight,
  # which never indexes hidden ones such as ~/.t3.
  launchd.user.agents.asimov.serviceConfig = {
    ProgramArguments = ["${config.homebrew.prefix}/bin/asimov" "--no-read-cache"];
    StartCalendarInterval = [
      {
        Hour = 12;
        Minute = 0;
      }
    ];
  };

  # OrbStack mounts its containers and VMs in ~/OrbStack. Markers
  # (CACHEDIR.TAG) are only on by default when there is no config file.
  home-manager.users.${config.system.primaryUser}.xdg.configFile."asimov/config".text = ''
    [markers]
    enabled = true

    [skip_paths]
    extra = ~/OrbStack
  '';
}
