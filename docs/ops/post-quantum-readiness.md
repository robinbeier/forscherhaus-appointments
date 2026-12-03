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

Run the bounded, synthetic-data TLS pilot from the repository root:

```bash
bash scripts/ci/pqc_tls_smoke.sh
```

The pilot builds a disposable Debian test environment with Apache and OpenSSL.
The build requires Docker and access to the Debian image and package mirrors.
The test container runs without external networking or published ports and
generates its own certificate for `pqc.test`.

Both connections must verify the synthetic certificate and negotiate TLS 1.3.
One client offers only `X25519MLKEM768` and must negotiate that hybrid group.
The other offers only `X25519` and must negotiate that classical group. A
failed configuration, certificate check, handshake or group check exits
nonzero. The handshake checks cover key exchange. The test certificate uses RSA.

## Production acceptance after power-on

The following checks are read-only and must be completed before deciding on a
production configuration change:

1. Run `bash scripts/ops/prod_doctor.sh` and record the Apache and Certbot versions and the timestamp as baseline evidence.
2. Identify the actual public TLS termination point and confirm that the
   certificate, protocol policy, and TLS library version belong to that component.
   For host Apache, identify the library loaded by `mod_ssl`. The output of
   the standalone `openssl version` command describes the client CLI.
3. From an approved external test client, connect to the public hostname and
   record the negotiated TLS version, key-exchange group, and certificate
   signature algorithm. Test both a normal modern-client handshake and
   an explicit hybrid-only offer. Use the public hostname for SNI and
   certificate verification. Record a separate classical compatibility result. Do not record cookies, appointment data, or private
   keys.
4. Repeat the inventory for LDAP StartTLS, Tailscale/SSH, any active outbound mail hops,
   and each backup transfer path. A successful HTTPS probe alone does not establish these
   other protocol properties.
5. If the deployed stack supports a NIST-standardised hybrid key exchange,
   stage it first with a rollback plan and verify both a PQC-capable client and
   an approved classical compatibility client. Do not force an unsupported
   group or disable certificate validation to make the probe pass.

The production server is currently powered off, so steps 1–4 remain open.
The local pilot and this inventory can proceed without powering it on.
