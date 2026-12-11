#!/bin/zsh
cd -- "${0:A:h}" || exit 1
if (( ${+argv[(r)--steam]} )); then
    support="$HOME/Library/Application Support/Slotbound Mod API"
    mkdir -p -- "$support" || exit 1
    exec >> "$support/steam-launch.log" 2>&1
    printf '\n[%s] Launch requested by Steam\n' "$(date '+%F %T')"
fi
if [[ -x .venv/bin/python3 ]]; then
    exec .venv/bin/python3 -B ./build.py "$@"
fi
if command -v python3 >/dev/null && python3 -B -c 'from cryptography.hazmat.primitives.ciphers.aead import AESGCM' 2>/dev/null; then
    exec python3 -B ./build.py "$@"
fi
for python in /opt/homebrew/bin/python3 /usr/local/bin/python3; do
    if [[ -x "$python" ]] && "$python" -B -c 'from cryptography.hazmat.primitives.ciphers.aead import AESGCM' 2>/dev/null; then
        exec "$python" -B ./build.py "$@"
    fi
done
printf '%s\n' 'Slotbound Mod API requires Python 3.10+ with cryptography. See README.md.' >&2
exit 1
