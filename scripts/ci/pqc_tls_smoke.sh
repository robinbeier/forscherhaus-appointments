#!/usr/bin/env bash
# Standalone Apache TLS compatibility smoke using only a synthetic certificate.
set -euo pipefail

build_context="$(mktemp -d)"
trap 'rm -rf -- "$build_context"' EXIT

image_id="$(
    docker build --pull --quiet -f - "$build_context" <<'DOCKERFILE'
FROM debian:trixie-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends apache2 openssl \
    && rm -rf /var/lib/apt/lists/* \
    && a2enmod ssl \
    && a2dissite 000-default
DOCKERFILE
)"
docker run --rm --network none --interactive "$image_id" bash -se <<'CONTAINER'
set -euo pipefail
export LC_ALL=C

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
    SSLProtocol -all +TLSv1.3
    SSLOpenSSLConfCmd Groups X25519MLKEM768:X25519
    SSLCertificateFile /tmp/pqc.crt
    SSLCertificateKeyFile /tmp/pqc.key
    DocumentRoot /var/www/html
</VirtualHost>
APACHE

apache2ctl configtest
apache2ctl start
trap 'apache2ctl stop' EXIT

probe() {
    local group="$1" result
    if ! result="$(timeout 10 openssl s_client -connect 127.0.0.1:8443 \
        -servername pqc.test -verify_hostname pqc.test -verify_return_error \
        -CAfile /tmp/pqc.crt -tls1_3 -groups "$group" -brief </dev/null 2>&1)"; then
        printf '%s\n' "$result" >&2
        return 1
    fi

    if ! grep -Fxq 'Protocol version: TLSv1.3' <<< "$result" ||
        ! grep -Fxq 'Verification: OK' <<< "$result" ||
        ! grep -Eiq "^(Negotiated TLS1\\.3 group|Peer Temp Key): ${group}([,[:space:]]|$)" <<< "$result"; then
        printf 'Expected verified TLS 1.3 with %s, got:\n%s\n' "$group" "$result" >&2
        return 1
    fi

    printf 'PASS verified TLS 1.3 with %s\n' "$group"
}

probe X25519MLKEM768
probe X25519
CONTAINER
