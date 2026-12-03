{ lib, ... }:
{
  imports = [ ../platforms/linux.nix ];
  home.username = "isaact";
  home.homeDirectory = "/home/dev-user";

  # Let Home Manager retire the former ncps user unit on the next switch.
  systemd.user.enable = lib.mkForce true;
  systemd.user.startServices = true;
}
