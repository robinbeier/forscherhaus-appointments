# Post-quantum cryptography readiness

This document records the repository-level preparation for the transition to
post-quantum cryptography (PQC). It is an inventory and acceptance plan. It
does not claim that the currently powered-off production host negotiates a PQC
key exchange.

The joint statement calls for migration to the NIST PQC standards and for
accelerating that migration. NIST recommends beginning with a cryptographic
inventory, prioritising data with a long confidentiality lifetime, and planning
for the “harvest now, decrypt later” risk.

Sources:

- [OpenAI joint statement on the transition to post-quantum cryptography](https://openai.com/index/joint-statement-post-quantum-cryptography/)
- [NIST, Transition to Post-Quantum Cryptography Standards](https://www.nist.gov/publications/transition-post-quantum-cryptography-standards)
- [NIST, What Is Post-Quantum Cryptography?](https://www.nist.gov/cybersecurity-and-privacy/what-post-quantum-cryptography)

## Repository inventory

| Surface | Repository evidence | PQC-relevant question | Current status |
| --- | --- | --- | --- |
| Public web HTTPS | Production uses Apache and Certbot. The local nginx fixture is HTTP-only on `127.0.0.1:80`. See `docs/ops/agent-operations.md` and `docker/nginx/nginx.conf`. | Which component terminates public TLS, which TLS library and version does it use, and which TLS 1.3 key-exchange group is negotiated? | Open until the host and an external connection are checked. |
| LDAP authentication | The application requires LDAP StartTLS and certificate verification. The local fixture uses port 389. See `docs/ldap.md` and `application/libraries/Ldap_client.php`. | Which OpenLDAP and TLS library versions are deployed, and can the directory path use a supported hybrid key exchange? | Local protocol contract is known. Production versions and negotiation are open. |
| SSH and overlay access | The documented production access path is SSH over the Tailscale overlay. See `docs/ops/agent-operations.md`. | Which SSH implementation and cryptographic algorithms protect administrative sessions? | Open until the host is powered on and read-only facts are collected. |
| Outbound mail | No active outbound mail transport is documented in the checked-in operating instructions. | If booking data leaves through a mail relay, which hops use TLS and which key exchange can they negotiate? | Confirm whether this path is in service before assigning a migration task. |
| Backup transfer and storage | The backup producer writes a fixed database dump and metadata set under the host-local backup root. See `docs/ops/production-backup-set-producer.md`. | Is backup data encrypted at rest or during any off-host transfer, and where are keys managed? | Open. The repository contract does not establish encryption at rest. |
| Application secrets and passwords | Passwords use Argon2id and random tokens use the operating system CSPRNG. See `application/helpers/password_helper.php` and the appointment models. | Does any long-lived public-key operation or encrypted application payload require migration? | No PQC change is proposed from the repository evidence. |

## Local pilot

Run either synthetic TLS pilot from the repository root:

```bash
bash scripts/ci/pqc_tls_smoke.sh          # Debian, explicit group policy
bash scripts/ci/pqc_tls_smoke.sh ubuntu   # Ubuntu 26.04, default group policy
```

Docker needs the selected base image and its package mirrors during the build.
The test containers run without external networking or published ports and
generate their own RSA certificate for `pqc.test`.

Both variants require a verified TLS 1.3 handshake with the hybrid-only
(`X25519MLKEM768`) and classical-only (`X25519`) client profiles. Ubuntu also
requires the default OpenSSL client profile to negotiate `X25519MLKEM768` with
the Ubuntu Apache package's default group policy. The fixture supplies a TLS
virtual host and leaves Ubuntu's group and protocol directives at their package
defaults. This is representative of the documented production distribution.
The live virtual host and any proxy or edge still require acceptance.

Both variants also check that the probe distinguishes a certificate hostname
mismatch from an unreachable TCP port and exits nonzero for both.

## Production acceptance after power-on

The following checks are read-only and must be completed before deciding on a
production configuration change:

1. On the booking server, run the following command and save its timestamp,
   TCP port 443 listener ownership, Apache process mappings and package
   versions as operator evidence.

   ```bash
   sudo bash scripts/ops/pqc_apache_tls_facts.sh
   ```

   Linux process mappings show the TLS module and library actually loaded by
   Apache. The package versions describe the installed packages. A mapping
   marked deleted can indicate a running process still using an older file.
   Use `scripts/ops/prod_doctor.sh` as a supplementary baseline for Certbot.

2. Confirm the public TLS termination point against the routing, any
   CDN/proxy configuration and the Apache virtual host. The TCP listener and
   process mappings describe host-local evidence. If public TLS terminates
   upstream, obtain the corresponding runtime evidence for that component
   through its operator interface.

3. From an approved external Linux client with OpenSSL 3.5 or newer, a current
   system trust store and GNU `timeout`, run the three profiles:

   ```bash
   bash scripts/ops/pqc_tls_probe.sh dasforscherhaus-leg.de 443 default
   bash scripts/ops/pqc_tls_probe.sh dasforscherhaus-leg.de 443 hybrid
   bash scripts/ops/pqc_tls_probe.sh dasforscherhaus-leg.de 443 classical
   ```

   The probe uses the given DNS hostname for SNI and certificate verification
   and sends no application data. Record all three results with the run time
   and client OpenSSL version. The default profile measures normal OpenSSL
   TLS 1.3 negotiation. The restricted profiles establish hybrid support and
   classical compatibility separately. Retain the negotiated group and
   distinguish an unreachable endpoint, a time budget exhausted before a
   result, a trust failure, and other handshake errors. The probe returns
   success for a verified hybrid or classical result and a nonzero exit
   status for an error or an unrecognized group. The transport result
   covers key exchange. Record the leaf
   certificate signature algorithm separately if needed for the signature
   migration inventory.

4. Repeat the inventory for LDAP StartTLS, Tailscale/SSH, any active outbound mail hops,
   and each backup transfer path. A successful HTTPS probe alone does not establish these
   other protocol properties.
5. If the deployed stack supports a NIST-standardised hybrid key exchange,
   stage it first with a rollback plan and verify both a PQC-capable client and
   an approved classical compatibility client. Do not force an unsupported
   group or disable certificate validation to make the probe pass.

The production server is currently powered off, so steps 1–4 remain open.
The local pilot and this inventory can proceed without powering it on.
