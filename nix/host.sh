# Shared by bootstrap and the standalone installer, before Nix is available.
host_profile() {
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)
      if [ "$(id -u)" -eq 0 ] || [ "$(id -un)" != isaact ]; then
        echo 'Run the MacBook setup as isaact.' >&2
        return 2
      fi
      echo macbook
      ;;
    Linux-x86_64)
      if [ "$(id -u)" -ne 0 ]; then
        echo 'The Brix setup requires root.' >&2
        return 2
      fi
      echo brix-root
      ;;
    *)
      echo 'Supported hosts are Apple Silicon macOS and x86-64 Brix.' >&2
      return 2
      ;;
  esac
}
