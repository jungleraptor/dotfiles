{ config, lib, pkgs, ... }:

let
  home = config.home.homeDirectory;
  data = "${home}/code/.nix-cache/ncps";
  logs = "${home}/Library/Logs";
  publicKey = lib.removeSuffix "\n" (builtins.readFile ../nixos-cache-public-key);
  startNcps = pkgs.writeShellScript "start-macbook-ncps" ''
    set -eu
    umask 077
    /bin/mkdir -p ${lib.escapeShellArg data}
    export DATABASE_URL=${lib.escapeShellArg "sqlite:${data}/db.sqlite"}
    ${pkgs.ncps}/bin/dbmate-ncps --no-dump-schema up
    # Preserve the NixOS signatures so neither Brix nor a fresh bootstrap
    # needs to trust a machine-specific signing key from this Mac.
    exec ${pkgs.ncps}/bin/ncps --log-level=warn serve \
      --server-addr=127.0.0.1:8501 \
      --cache-hostname=macbook \
      --cache-storage-local=${lib.escapeShellArg data} \
      --cache-database-url="$DATABASE_URL" \
      --cache-upstream-url=https://cache.nixos.org \
      --cache-upstream-public-key=${lib.escapeShellArg publicKey} \
      --cache-sign-narinfo=false \
      --cache-allow-put-verb=false \
      --cache-allow-delete-verb=false \
      --cache-max-size=10G --cache-lru-schedule=@hourly
  '';
  agent = name: command: {
    enable = true;
    config = {
      ProgramArguments = command;
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 30;
      EnvironmentVariables.PATH = lib.concatStringsSep ":" [
        "${home}/.openai/bin"
        "${home}/.brix/bin"
        "${home}/.local/bin"
        "${home}/.nix-profile/bin"
        "/opt/homebrew/bin"
        "/usr/local/bin"
        "/usr/bin"
        "/bin"
        "/usr/sbin"
        "/sbin"
      ];
      StandardOutPath = "${logs}/${name}.log";
      StandardErrorPath = "${logs}/${name}.log";
    };
  };
in
{
  home.activation.ncpsLogs = lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
    run mkdir -p ${lib.escapeShellArg logs}
  '';

  launchd.agents.ncps = agent "ncps" [ "${startNcps}" ];

  # Keep Brix's writable cache on 8501. Only its loopback port 8502 reaches
  # this Mac, and launchd can reconnect independently of the cache process.
  launchd.agents.brix-cache-relay = agent "brix-cache-relay" [
    "/usr/bin/env" "brix" "ssh"
    "-c" "fleet-research-agent-hub-0"
    "-n" "isaact"
    "-N" "-R" "127.0.0.1:8502:127.0.0.1:8501"
    "codex-box-0" "--"
    "-o" "BatchMode=yes"
    "-o" "ExitOnForwardFailure=yes"
    "-o" "ServerAliveInterval=15"
    "-o" "ServerAliveCountMax=4"
    "-o" "ControlMaster=no"
    "-o" "ControlPath=none"
  ];
}
