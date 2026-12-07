{ config, lib, pkgs, ... }:

let
  root = "${config.home.homeDirectory}/code/.nix-cache";
  data = "${root}/ncps-v2";
  signingKey = "${root}/signing-key";
  publicKey = lib.removeSuffix "\n" (builtins.readFile ../brix-cache-public-key);
  upstreamKey = lib.removeSuffix "\n" (builtins.readFile ../nixos-cache-public-key);
  supervisor = "/var/log/beacon/supervisor";
  supervisorctl = "${pkgs.python3Packages.supervisor}/bin/supervisorctl -c ${supervisor}/supervisord.conf";

  startNcps = pkgs.writeShellScript "start-ncps" ''
    set -eu
    # ncps also stores a copy of the signing key in SQLite.
    umask 077
    export CACHE_DATABASE_URL="sqlite:${data}/db.sqlite"
    ${pkgs.ncps}/bin/ncps migrate up

    # ncps selects verification keys by upstream URL host. A loopback
    # URL silently skips verification. Send HTTP only to the SSH forward via
    # Go's proxy transport, keeping the signed hostname. The Mac fetches HTTPS.
    unset NO_PROXY no_proxy http_proxy
    export HTTP_PROXY=http://127.0.0.1:8502
    exec ${pkgs.ncps}/bin/ncps serve \
      --server-addr=127.0.0.1:8501 \
      --cache-hostname=brix \
      --cache-storage-local=${data} \
      --cache-secret-key-path=${lib.escapeShellArg signingKey} \
      --cache-upstream-url=http://cache.nixos.org \
      --cache-upstream-response-header-timeout=30s \
      --cache-upstream-public-key=${lib.escapeShellArg upstreamKey} \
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
  # Check the runtime key before replacing the working service. Only the
  # public key and the path to the private key belong in the Nix store.
  home.activation.checkNcpsSigningKey = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
    if ! actual=$(/nix/var/nix/profiles/default/bin/nix key convert-secret-to-public < ${lib.escapeShellArg signingKey} 2>/dev/null) ||
       [ "$actual" != ${lib.escapeShellArg publicKey} ]; then
      echo "Restore the Brix signing key matching nix/brix-cache-public-key at ${signingKey} (mode 0600)." >&2
      exit 1
    fi
  '';

  home.activation.ncps = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run mkdir -p -m 0700 ${data}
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
