import "~/.config/just/config.just"

switch profile=home_profile:
    nix run "path:$PWD#home-manager" -- switch --flake "path:$PWD#"{{quote(profile)}}
