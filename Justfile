import "~/.config/just/config.just"

refresh profile=home_profile:
    nix run "path:$PWD#home-manager" -- switch --flake "path:$PWD#"{{quote(profile)}}
