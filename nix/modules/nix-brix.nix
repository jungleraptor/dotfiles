{ config, lib, pkgs, ... }:

let
  cache = "http://127.0.0.1:8501";
  include = "!include ${config.xdg.configHome}/nix/nix.conf";
  hook = pkgs.writeShellScript "ncps-post-build" ''
    set -eu
    set -f
    export IFS=' '
    echo "Caching build outputs in ${cache}"
    /nix/var/nix/profiles/default/bin/nix copy \
      --to "${cache}/upload?compression=zstd" $OUT_PATHS
  '';
in
{
  xdg.configFile."nix/nix.conf".text = ''
    substituters = ${cache}
    extra-trusted-public-keys = brix:tWgx+Wc0+XPT/OuuTlQ3dsaoztQzB6iutLgx3tEiwWY=
    narinfo-cache-negative-ttl = 0
    post-build-hook = ${hook}

    builders =
    max-jobs = 1
  '';

  home.activation.ncpsPostBuild = lib.hm.dag.entryAfter [ "ncps" ] ''
    if ! grep -qxF '${include}' /etc/nix/nix.custom.conf; then
      run tee -a /etc/nix/nix.custom.conf >/dev/null <<'EOF_INCLUDE'

    ${include}
    EOF_INCLUDE
    fi
    run env OUT_PATHS="$newGenPath" ${hook}
  '';
}
