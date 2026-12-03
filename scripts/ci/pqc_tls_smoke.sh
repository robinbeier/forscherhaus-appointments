#!/usr/bin/env bash
# Standalone Apache TLS compatibility smoke using only a synthetic certificate.
set -euo pipefail

case "${1:-debian}" in
    debian) base_image=debian:trixie-slim; policy=explicit ;;
    ubuntu) base_image=ubuntu:26.04; policy=default ;;
    *) printf 'Usage: %s [debian|ubuntu]\n' "$0" >&2; exit 2 ;;
esac
if (( $# > 1 )); then
    printf 'Usage: %s [debian|ubuntu]\n' "$0" >&2
    exit 2
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
build_context="$(mktemp -d)"
trap 'rm -rf -- "$build_context"' EXIT
cp "$script_dir/../ops/pqc_tls_probe.sh" "$build_context/"

image_id="$(
    docker build --pull --quiet --build-arg "BASE_IMAGE=$base_image" -f - "$build_context" <<'DOCKERFILE'
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends apache2 openssl \
    && rm -rf /var/lib/apt/lists/* \
    && a2enmod ssl \
    && a2dissite 000-default
COPY pqc_tls_probe.sh /usr/local/bin/pqc_tls_probe.sh
DOCKERFILE
)"
docker run --rm --network none --interactive \
    --add-host pqc.test:127.0.0.1 --add-host wrong.test:127.0.0.1 \
    "$image_id" bash -se -- "$policy" <<'CONTAINER'
set -euo pipefail
export LC_ALL=C

printf 'Apache TLS group policy: %s\n' "$1"
openssl version
apache2 -v
openssl req -x509 -newkey rsa:2048 -noenc -days 1 \
    -subj '/CN=pqc.test' -addext 'subjectAltName=DNS:pqc.test' \
    -keyout /tmp/pqc.key -out /tmp/pqc.crt 2>/dev/null

printf 'Listen 127.0.0.1:8443\n' > /etc/apache2/ports.conf
cat > /etc/apache2/sites-enabled/pqc.conf <<'APACHE'
ServerName pqc.test
<VirtualHost 127.0.0.1:8443>
    ServerName pqc.test
    SSLEngine on
    SSLCertificateFile /tmp/pqc.crt
    SSLCertificateKeyFile /tmp/pqc.key
    DocumentRoot /var/www/html
</VirtualHost>
APACHE
if [[ "$1" == explicit ]]; then
    sed -i '/SSLEngine on/a\    SSLProtocol -all +TLSv1.3\n    SSLOpenSSLConfCmd Groups X25519MLKEM768:X25519' \
        /etc/apache2/sites-enabled/pqc.conf
fi

apache2ctl configtest
apache2ctl start
trap 'apache2ctl stop' EXIT

expect() {
    local expected="$1" host="$2" port="$3" profile="$4" group="${5:-}"
    local result exit_code=0
    result="$(bash /usr/local/bin/pqc_tls_probe.sh "$host" "$port" "$profile" /tmp/pqc.crt)" || exit_code=$?
    printf 'Probe %s %s:%s\n%s\n' "$profile" "$host" "$port" "$result"

    if ! grep -Fxq "status=$expected" <<< "$result"; then
        return 1
    fi
    if [[ -n "$group" ]]; then
        [[ "$exit_code" -eq 0 ]] && grep -Fxq "group=$group" <<< "$result"
    else
        [[ "$exit_code" -ne 0 ]]
    fi
}

if [[ "$1" == default ]]; then
    expect hybrid pqc.test 8443 default X25519MLKEM768
fi
expect hybrid pqc.test 8443 hybrid X25519MLKEM768
expect classical pqc.test 8443 classical X25519
expect verification_error wrong.test 8443 default
expect unreachable pqc.test 8444 default
CONTAINER
