[script('bash', '-eu')]
switch profile="":
    source ./nix/host.sh
    profile=$(host_profile {{ quote(profile) }})
    exec nix run "path:$PWD#home-manager" -- switch --flake "path:$PWD#$profile"
