{ config, lib, pkgs, ... }:

let
  data = "${config.home.homeDirectory}/code/.nix-cache/ncps";
  publicKey = lib.removeSuffix "\n" (builtins.readFile ../nixos-cache-public-key);
  supervisor = "/var/log/beacon/supervisor";
  supervisorctl = "${pkgs.python3Packages.supervisor}/bin/supervisorctl -c ${supervisor}/supervisord.conf";

  startNcps = pkgs.writeShellScript "start-ncps" ''
    set -eu
    export DATABASE_URL="sqlite:${data}/db.sqlite"
    ${pkgs.ncps}/bin/dbmate-ncps --no-dump-schema up

    # ncps 0.9.4 selects verification keys by upstream URL host. A loopback
    # URL silently skips verification. Send HTTP only to the SSH forward via
    # Go's proxy transport, keeping the signed hostname. The Mac fetches HTTPS.
    unset NO_PROXY no_proxy http_proxy
    export HTTP_PROXY=http://127.0.0.1:8502
    exec ${pkgs.ncps}/bin/ncps serve \
      --server-addr=127.0.0.1:8501 \
      --cache-hostname=brix \
      --cache-storage-local=${data} \
      --cache-database-url="$DATABASE_URL" \
      --cache-upstream-url=http://cache.nixos.org \
      --cache-upstream-response-header-timeout=30s \
      --cache-upstream-public-key=${lib.escapeShellArg publicKey} \
      --cache-allow-put-verb=true
  '';

  supervisorConfig = pkgs.writeText "ncps-supervisor.conf" ''
    [program:ncps]
    command=${startNcps}
    directory=${data}
    autostart=true
    autorestart=true
    stopasgroup=true
    killasgroup=true
    redirect_stderr=true
    stdout_logfile=${data}/ncps.log
    stdout_logfile_maxbytes=10MB
    stdout_logfile_backups=2
  '';
in
{
  home.activation.ncps = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    # Retire only the old Home Manager tunnel. It competes with the Mac
    # reverse forward for port 8502 and can survive a profile switch.
    oldTunnel=${supervisor}/conf.d/applied-cache-tunnel.conf
    case "$(readlink "$oldTunnel" || true)" in
      /nix/store/*-applied-cache-tunnel-supervisor.conf)
        run rm "$oldTunnel"
        run ${supervisorctl} update applied-cache-tunnel
        ;;
    esac

    run mkdir -p ${data}
    run ln -sfn ${supervisorConfig} ${supervisor}/conf.d/ncps.conf
    run ${supervisorctl} update ncps
    # An unchanged supervisor config does not restart a stopped or failed process.
    if ! ${supervisorctl} status ncps >/dev/null; then
      run ${supervisorctl} start ncps
    fi
    # Wait for ncps to listen before the next activation step uploads the generation.
    run ${pkgs.curl}/bin/curl --fail --silent --show-error \
      --retry 10 --retry-connrefused --retry-delay 1 \
      http://127.0.0.1:8501/nix-cache-info >/dev/null
  '';
}
