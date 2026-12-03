#!/usr/bin/env bash
# Read local Ubuntu Apache process and listener evidence. Run on the server.
set -euo pipefail

if (( $# != 0 )); then
    printf 'Usage: sudo bash %s\n' "$0" >&2
    exit 2
fi

if (( EUID != 0 )); then
    printf 'Run with sudo to read the Apache process and TCP listener ownership.\n' >&2
    exit 1
fi

export LC_ALL=C
pid="$(systemctl show --property=MainPID --value apache2.service)"
if [[ ! "$pid" =~ ^[1-9][0-9]*$ ]] || [[ ! -r "/proc/$pid/maps" ]]; then
    printf 'Cannot read the running Apache main process. Check service status and run with sudo.\n' >&2
    exit 1
fi

mappings="$(awk '
    $6 ~ /\/(mod_ssl\.so|libssl\.so([.][0-9]+)*)$/ {
        print $6 ($7 == "(deleted)" ? " (deleted)" : "")
    }
' "/proc/$pid/maps" | sort -u)"
if [[ "$pid" != "$(systemctl show --property=MainPID --value apache2.service)" ]]; then
    printf 'Apache restarted while collecting mappings. Run the check again.\n' >&2
    exit 1
fi

printf 'checked_at=%s\napache_main_pid=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$pid"
printf 'Local TCP port 443 listeners and owners\n'
ss -ltnp '( sport = :443 )'
printf 'Apache TLS mappings\n%s\n' "$mappings"

if ! grep -Eq '/mod_ssl\.so$' <<< "$mappings" ||
    ! grep -Eq '/libssl\.so([.][0-9]+)*$' <<< "$mappings" ||
    grep -Fq ' (deleted)' <<< "$mappings"; then
    printf 'Expected live mod_ssl and libssl process mappings without deleted files.\n' >&2
    exit 1
fi

printf 'Package ownership of mapped Apache TLS files\n'
while IFS= read -r mapped_file; do
    dpkg-query -S -- "$mapped_file"
done <<< "$mappings"
printf 'Installed Ubuntu packages\n'
dpkg-query -W -f='${Package} ${Version}\n' apache2-bin libssl3t64
