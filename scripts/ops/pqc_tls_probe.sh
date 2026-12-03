#!/usr/bin/env bash
# Read-only TLS 1.3 probe for an approved hostname and port.
set -euo pipefail
export LC_ALL=C

fail() {
    printf 'status=%s\n' "$1"
    exit "$2"
}

if (( $# < 3 || $# > 4 )); then
    printf 'Usage: %s HOST PORT {default|hybrid|classical} [CA_FILE]\n' "${0##*/}" >&2
    fail tool_error 2
fi
host="$1"
port="$2"
profile="$3"
ca_file="${4:-}"
if [[ ! "$host" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ || "$host" == *..* ||
    ! "$port" =~ ^[0-9]{1,5}$ ]] || (( 10#$port < 1 || 10#$port > 65535 )); then
    fail tool_error 2
fi
if [[ -n "$ca_file" && ( ! -f "$ca_file" || ! -r "$ca_file" ) ]]; then
    fail tool_error 2
fi

if ! version="$(timeout -k 2 5 openssl version 2>/dev/null)" ||
    [[ ! "$version" =~ ^OpenSSL[[:space:]]([1-9][0-9]?)\.([0-9]{1,2})\. ]]; then
    fail tool_error 2
fi
major="${BASH_REMATCH[1]}"
minor="${BASH_REMATCH[2]}"
if (( major < 3 || (major == 3 && 10#$minor < 5) )); then
    fail tool_error 2
fi

args=(s_client -connect "$host:$((10#$port))" -servername "$host" -verify_hostname "$host"
    -verify_return_error -tls1_3 -brief)
if [[ -n "$ca_file" ]]; then
    args+=(-CAfile "$ca_file")
fi
case "$profile" in
    default) ;;
    hybrid) args+=(-groups X25519MLKEM768) ;;
    classical) args+=(-groups X25519) ;;
    *) fail tool_error 2 ;;
esac

exit_code=0
output="$(timeout -k 2 15 openssl "${args[@]}" </dev/null 2>&1)" || exit_code=$?
if grep -Eqi 'verify error|certificate verify failed|hostname mismatch' <<< "$output"; then
    fail verification_error 4
fi
if grep -Eqi 'BIO_(lookup|connect)|connect:errno=|connection refused|network is unreachable' <<< "$output"; then
    fail unreachable 3
fi
if (( exit_code == 124 || exit_code == 137 )); then
    fail timeout 7
fi
if grep -Eqi 'invalid.*group|unknown.*group|group.*not available|error loading (file|store)' <<< "$output"; then
    fail tool_error 2
fi
if (( exit_code != 0 )) || ! grep -Fxq 'Protocol version: TLSv1.3' <<< "$output" ||
    ! grep -Fxq 'Verification: OK' <<< "$output"; then
    fail handshake_error 5
fi

group="$(awk '/^(Peer Temp Key|Negotiated TLS1\.3 group): / {
    sub(/^[^:]*: /, "")
    sub(/[,[:space:]].*$/, "")
    print
    exit
}' <<< "$output")"
if [[ ! "$group" =~ ^[A-Za-z0-9_-]+$ ]]; then
    fail handshake_error 5
fi
printf 'protocol=TLSv1.3\ngroup=%s\n' "$group"

case "$group" in
    X25519MLKEM768|SecP256r1MLKEM768|SecP384r1MLKEM1024) status=hybrid ;;
    X25519|X448|P-256|P-384|P-521|secp256r1|secp384r1|secp521r1|prime256v1|ffdhe2048|ffdhe3072|ffdhe4096|ffdhe6144|ffdhe8192) status=classical ;;
    *) fail unrecognized_group 6 ;;
esac
if [[ "$profile" == hybrid && "$group" != X25519MLKEM768 ||
    "$profile" == classical && "$group" != X25519 ]]; then
    fail handshake_error 5
fi
printf 'status=%s\n' "$status"
