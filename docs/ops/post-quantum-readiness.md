# Post-quantum cryptography readiness

The spring rebuild is the target for production acceptance. The old booking
host is out of service until the rebuild. The local pilots establish package
behavior, and the acceptance checks below establish what the new service
actually negotiates.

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
| Public web HTTPS | The previous production baseline used Apache and Certbot. The local nginx fixture is HTTP-only on `127.0.0.1:80`. See `docs/ops/agent-operations.md` and `docker/nginx/nginx.conf`. | Which component terminates public TLS, which TLS library and version does it use, and which TLS 1.3 key-exchange group is negotiated? | Verify on the rebuilt host and from an external client. |
| LDAP authentication | The application requires LDAP StartTLS and certificate verification. The local fixture uses port 389. See `docs/ldap.md` and `application/libraries/Ldap_client.php`. | Which OpenLDAP and TLS library versions are deployed, and can the directory path use a supported hybrid key exchange? | Local protocol contract is known. Production versions and negotiation are open. |
| SSH and overlay access | The documented production access path is SSH over the Tailscale overlay. See `docs/ops/agent-operations.md`. | Which SSH implementation and cryptographic algorithms protect administrative sessions? | Collect the facts on the rebuilt host. |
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

## Spring rebuild and release acceptance

Before provisioning, record the intended TLS termination point, distribution
and TLS stack, public hostname, and certificate issuance and renewal path.
If a proxy or CDN terminates public TLS, document the edge and origin as
separate hops, including origin certificate verification and the evidence
available for each hop. Identify who can change and roll back each policy.

Run the local pilot for the chosen stack where available, and stage the intended virtual host
and proxy policy with synthetic data. Start with the package defaults and
change group policy only if testing shows a need. Use the same probe profiles
in staging and at the new public endpoint. The public endpoint may be reachable
for acceptance while the booking service is still closed to users.

Before opening bookings, collect the following read-only evidence:

1. If the rebuilt origin uses Ubuntu Apache, run the following from the
   operator checkout over the enrolled SSH host key. Save the timestamp,
   TCP port 443 listener ownership, Apache mappings and package versions.

   ```bash
   ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=10 \
     root@booking-server 'bash -s' < scripts/ops/pqc_apache_tls_facts.sh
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

   Use the new service hostname if it changes. The probe verifies the
   certificate for that hostname and sends no application data. Record the
   target, termination point, time, client OpenSSL version and results.
   The default and hybrid-only profiles must negotiate
   `X25519MLKEM768`. The classical-only profile must still complete verified
   TLS 1.3 with `X25519`. All three results are required before opening
   bookings. A classical result from the default profile means hybrid
   negotiation still needs investigation, even if the hybrid-only profile
   succeeds. Fix a failed result in staging and rerun acceptance after any
   relevant change.

The release evidence covers public TLS key exchange. Record certificate
signature algorithms and the supported migration path separately. Update the
inventory for LDAP StartTLS, SSH over Tailscale, active mail relays and backup
transfers with the versions, protections and owners of the rebuilt service.
For each in-use path, record the remaining migration decision and what
triggers its review.

### Backup protection

The repository currently defines a closed backup-set producer. It writes one
gzip-compressed MariaDB dump and one canonical `backup.env` manifest per set
under `/root/backups/easyappointments/<id>/`. Use the existing
[producer and restore contract](production-backup-set-producer.md) when
designing encryption, transfers and retention. Keep the published set format
and its integrity checks intact.

For every planned copy, record the location, owner, retention period, data
sensitivity, transport path, encryption at rest, key owner, and restore path.
Cover the host-local backup root, every off-host or removable copy, and any
provider-managed snapshot. Classify the SQL dump as potentially containing
booking and account data. Record the sensitivity and protection of the
metadata separately.

Before release, verify the following:

- Transport encryption is identified for every transfer. Record the protocol,
  endpoint identity and whether the negotiated key exchange is hybrid.
  Prioritise off-host transfers of data that must remain confidential long
  after the transfer. Assign any remaining migration work to an owner.
- Each copy has a documented at-rest protection policy. Record the scope,
  algorithm or provider-managed mode, and whether the manifest and integrity
  evidence receive the same protection as the dump.
- Keys have a named custodian, independent access control, rotation or
  replacement procedure, and a tested way to recover access. Store key
  material only in the designated key store or recovery location.
- Retention and deletion are documented per copy and preserve the immutable
  set and restore-attestation contracts.
- Retrieve and decrypt a synthetic set through the intended recovery path,
  then restore it into an isolated MariaDB instance. Check the dump digest,
  the manifest binding and the restored schema and data.

Keep a redacted inventory and the restore result with timestamps, software or
provider versions, and the relevant configuration identifiers. Do not record
passwords, key material, protected set identifiers in general-purpose logs, or
SQL contents.

#### Local backup pilot on 2026-12-03

The pilot used `age` 1.4.0 with a hybrid ML-KEM-768 and X25519 recipient.
It encrypted a synthetic SQL dump and its manifest together using only the
public recipient key. The separate private recovery key was used to decrypt
the archive. The repository verifier checked the manifest binding, sizes and
SHA-256 against a separately retained test handoff.

A fresh, isolated MariaDB 10.11.19 instance restored all three synthetic
bookings with matching customer data and the expected foreign-key
constraint. Decryption rejected a wrong key and modified ciphertext.
The repository verifier also rejected a separately modified dump before
import. The temporary keys and test instances were removed.

The spring rebuild still needs a backup destination, retention policy and
named recovery-key custodian. Rehearse retrieval and recovery through the
intended transfer path with a synthetic set before opening bookings.
