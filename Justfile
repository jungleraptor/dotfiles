[script('bash', '-eu')]
switch profile="":
    source ./nix/host.sh
    profile=$(host_profile {{ quote(profile) }})
    exec nix run .#home-manager -- switch --flake ".#$profile"
