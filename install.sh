#!/usr/bin/env bash
# Install disk-janitor system-wide (/usr/local/bin) or for your user only (--user → ~/.local/bin).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

if [[ ${1:-} == --user ]]; then
    dest="$HOME/.local/bin"; sudo=()
else
    dest=/usr/local/bin; sudo=(sudo); [[ $EUID -eq 0 ]] && sudo=()
fi

if ! command -v jq >/dev/null; then
    echo "Installing jq…"
    "${sudo[@]:-sudo}" apt-get install -y jq
fi

"${sudo[@]}" install -D -m 0755 disk-janitor "$dest/disk-janitor"
echo "Installed: $dest/disk-janitor"

case ":$PATH:" in
    *":$dest:"*) ;;
    *) echo "Note: $dest is not on your PATH. Add it with:  echo 'export PATH=\"$dest:\$PATH\"' >> ~/.bashrc" ;;
esac

cat <<'NEXT'

Next steps:
  disk-janitor init             # create a config to edit
  disk-janitor plan             # preview what would be deleted
  disk-janitor run              # clean
  disk-janitor schedule 02:30   # clean every night at 02:30
NEXT
