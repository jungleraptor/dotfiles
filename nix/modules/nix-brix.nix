{ lib, pkgs, ... }:

let
  cache = "http://127.0.0.1:8501";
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
    run env OUT_PATHS="$newGenPath" ${hook}
  '';
}
