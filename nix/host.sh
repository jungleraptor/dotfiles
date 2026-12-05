# Bootstrap, the installer and just switch must agree before activation.
host_profile() {
  local profile
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
      if [ "$(id -u)" -eq 0 ] || [ "$(id -un)" != isaact ]; then
        echo 'Run the MacBook setup as isaact.' >&2
        return 2
      fi
      profile=macbook
      ;;
    Linux-x86_64)
      if [ "$(id -u)" -ne 0 ]; then
        echo 'The Brix setup requires root.' >&2
        return 2
      fi
      profile=brix-root
      ;;
    *)
      echo 'Supported hosts are Apple Silicon macOS and x86-64 Brix.' >&2
      return 2
      ;;
  esac
  if [ -n "${1:-}" ] && [ "$1" != "$profile" ]; then
    echo "Expected profile '$profile' on this host, got '$1'." >&2
    return 2
  fi
  echo "$profile"
}
