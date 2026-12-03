# Codex Production Operations Harness

Purpose: make production operations legible to Codex without storing secrets,
live data, or long-lived operational state in Git.

Codex normally runs from the local macOS workspace and reaches production over
SSH. The repository is the system of record; the production server only carries
a short pointer file for emergency orientation.

For a scheduled night operation in a local Codex thread, confirm that the
execution Mac can stay awake for the whole window. A scheduler trigger is not
proof that the task is executing: macOS may briefly enter DarkWake and then
sleep again. Record the first actual preflight time in the issue Workpad and
compare it with the approved timezone and window. Recheck the clock immediately
before each planned production write; do not start when the remaining window
cannot cover the write, verification, and possible rollback. An already needed
rollback must be completed safely even after the cutoff. Only an operator with
a verified time guard enforces a cutoff automatically; do not assume that the
general scripts do. If execution resumes after the cutoff without active
recovery, perform only read-only classification and leave the change for a
later window.

## Default Workflow

1. Start read-only.
   Run `bash scripts/ops/prod_doctor.sh` before deciding whether a production
   change is needed.
2. Inspect logs through the redacted summary.
   Run `bash scripts/ops/prod_logs_summary.sh` instead of printing raw logs.
3. Make only narrow, explicit changes.
   Destructive or write-capable commands require direct operator approval and a
   clear rollback or stop condition.
4. Validate after every change.
   Run `bash scripts/ops/prod_validate_after_change.sh` and record the
   high-signal result in Linear or the relevant runbook.
5. Keep secrets out of normal output.
   Never print DB rows, Push URLs, tokens, passwords, `config.php`, Kuma DB
   contents, health-token values, or `/etc/fh` file contents.

The doctor reports the current host and health state; the separate
`prod_cleanup_inventory.sh` reports the active release marker and protected
storage classes. Post-change validation enforces the
existing health and resource requirements. Both deliberately sample again:
a pre-change result does not prove the post-change state. For application logs,
the doctor counts all error-like entries in recently modified files, while
validation distinguishes new actionable errors from historical entries.

### Verify production facts before designing production tooling

Before implementation relies on a production path, runtime, service, identity,
permission, or configuration, capture a small read-only production-facts record.
Compose it from the existing commands instead of adding another broad doctor:

- start with `prod_doctor.sh` for the redacted host, service, runtime,
  listener, and health classes;
- use `prod_cleanup_inventory.sh` when an active release marker or protected
  storage fact is needed;
- add only the narrow read-only preflight for the affected operation, such as
  the CSP preflight below or `prod_cleanup_inventory.sh` for protected storage;
- record the observed release binding, capture time, source command, redacted
  result class, and the boundary that invalidates the observation.

Classify every fact consumed by the design as:

- `confirmed`: directly observed from the named source and still inside its
  stated release, configuration, and time boundary;
- `stale`: previously observed, but a relevant release/configuration change or
  the recorded time boundary has passed;
- `open`: not observed, contradictory, or unavailable.

Keep the compact record in the existing private run evidence or Linear Workpad;
do not add raw production output or a second changing status ledger. A fact
without an explicit invalidation boundary is `open`. If implementation or a
production check contradicts the record, return to preparation, refresh the
affected facts, and reassess the design before another production attempt.

Doctor, validation, and the log summary send their needed log-classification
functions from the reviewed local `scripts/ops/lib/app_log_classification.sh`
over SSH. They do not load those rules from the installed application or
maintain a fallback copy. No server-side installation of this library is needed
for these commands.

The operator decides when a deploy or Customers UI smoke may run. Explicit
operator approval is the timing decision; access-log classification and active
HTTP connections do not veto it. Keep functional validation, concurrency locks,
and rollback checks.

Default target over Tailscale MagicDNS:

```bash
root@booking-server
```

All production SSH helpers require `StrictHostKeyChecking=yes` and therefore
use only an already enrolled entry in the operator's SSH `known_hosts` file.
Before the first use on a workstation, independently verify the server's host
key fingerprint through a trusted channel and enroll that exact key; the
helpers never accept a new or changed key automatically and never run
`ssh-keyscan` to create trust.

Override it with:

```bash
bash scripts/ops/prod_doctor.sh --prod-ssh-target root@booking-server
```

For the tailnet-only SSH cutover completed and verified on 2026-10-30, see the
[ROB-809 Tailscale SSH cutover runbook](../security/ROB-809-tailscale-ssh-cutover.md).

## Production Map

For the spring rebuild, use the [PQC planning and release acceptance
criteria](post-quantum-readiness.md#spring-rebuild-and-release-acceptance)
before opening the new booking service.

Current accepted baseline:

- Ubuntu 26.04 LTS on host `booking-server`
- App: `https://dasforscherhaus-leg.de/`
- Monitor: `https://monitor.dasforscherhaus-leg.de/`
- Active app path: `/var/www/html/easyappointments`
- Release archive path: `/root/releases`
- Ordinary probe bundle staging/archive path:
  `/root/fh-ordinary-probe-bundles` (root:root `0700`; artifacts root:root
  `0600`; outside release retention)
- Host-local protected inputs: `/etc/fh`, `/etc/fh/healthz.token`,
  `/root/backups/uptime-kuma-push.env`
- Core services: `apache2`, `php8.5-fpm`, `mariadb`, `docker`, `fail2ban`,
  `cron`, `unattended-upgrades`, `fh-pdf-renderer`
- PDF renderer: Docker-backed `fh-pdf-renderer`, bound to `127.0.0.1:3003`
- Uptime Kuma: Docker Compose project `uptime-kuma`, bound to `127.0.0.1:3001`
- Host Node/npm: intentionally absent while artifact deploy remains in use

Release-dependent runtime resource (observed absent before deployment on
2026-11-17):

The stable login KDF path is `/var/www/html/.fh-login-kdf`. It is a
root-controlled runtime resource, not release content. `deploy_ea.sh` prepares
it before an atomic release switch and keeps the four `www-data`-owned `0600`
slot files in place across stage preparation, activation, and rollback.
The PHP-FPM hardening boundary already permits writes under `/var/www/html`;
the path remains available when
`/var/www/html/easyappointments` is renamed. Local Docker startup creates the
same directory for the bind-mounted development tree. The files contain no
secrets and must not be copied into a release archive or application backup.

For a production change, include this resource in the redacted preflight:
confirm the directory is a non-symlink `0755` directory owned by `root`,
each slot is a non-hardlinked regular `0600` file owned by `www-data`, and the
device/inode pair for every slot is unchanged after stage normalization. If any
check is open or contradictory, stop before the release switch and repair only
through the root-controlled deployment helper. Runtime authentication refuses
to do password work when the path is missing or unsafe; that refusal is a
protective failure state, not evidence that the resource has been deployed.

Log and signal sources:

- Apache logs: `/var/log/apache2`
- App logs: `/var/www/html/easyappointments/storage/logs`
- PHP-FPM journal: `php8.5-fpm`
- MariaDB journal: `mariadb`
- PDF renderer journal: `fh-pdf-renderer`
- Cron journal: `cron`
- Kuma data: `/var/lib/uptime-kuma-data`

## Commands

Read-only overall status:

```bash
bash scripts/ops/prod_doctor.sh
```

`prod_doctor.sh` includes an advisory `posture` section for security posture
classes. These facts are read-only and redacted: header presence, selected SSH
effective policy flags, UFW status, expected listener classes, loopback-only
internal service classes, and unexpected public listener count. Missing headers
or inactive UFW are hardening hints, not doctor failures. Addresses bound only
to the local Tailscale overlay are reported as a separate aggregate listener
class; raw overlay addresses and dynamic ports remain suppressed.

For an approved ROB-586 CSP phase, combine those header classes with the
class-only collector state:

```bash
bash scripts/ops/prod_csp_report_only_status.sh --phase preflight
bash scripts/ops/prod_csp_report_only_status.sh --phase active
bash scripts/ops/prod_csp_report_only_pilot.sh --phase preflight
```

The preflight commands are fully read-only. They verify the root-controlled
release binding, reviewed candidate, pre-existing production lock, activation
and run-state paths, health token, and HTTP client before installation. The
active status command adds one bounded, immediately removed write-readiness
probe through the actual web process. The pilot's productive mode remains a
separate approval and performs one activation, release-bound 0/15/60-minute
evidence, and run-owned removal without automatic retry. While its server-side
lease exists, the normal deployment entry point refuses a release switch under
the shared production lock, so the reviewed cleanup helper remains available.
The general production doctor and post-change gate also call token-protected
deep health only over numeric loopback with proxy use disabled and require a
loopback peer. None of these commands sends a CSP report; see the
[ROB-586 production plan](../security/ROB-586-production-csp-report-only-plan.md).

Redacted recent logs:

```bash
bash scripts/ops/prod_logs_summary.sh
bash scripts/ops/prod_logs_summary.sh --since "24 hours ago"
```

Post-change validation:

```bash
bash scripts/ops/prod_validate_after_change.sh
```

Runtime config permission verification is metadata-only and must be run as
root so it can test readability as the configured web user without printing
the file:

```bash
bash /root/deploy_ea.sh --runtime-config-permissions verify \
  --app-root /var/www/html/easyappointments --runtime-user www-data
```

The host deploy script must be a root-owned regular non-symlink file with no
group/world write bit beneath a canonical root-controlled ancestor chain. Never
run a privileged permission or rollback mode from a deployed release tree.

Storage transfer does not collect additional per-file or byte-count statistics.
A non-zero storage `rsync` exit still aborts deployment before the atomic switch.

Optional Certbot renewal simulation:

```bash
bash scripts/ops/prod_validate_after_change.sh --with-certbot-dry-run
```

The Certbot dry-run uses `--no-random-sleep-on-renew` because Certbot 4 may
otherwise wait several minutes before doing useful work.

Install or refresh the server-local pointer file:

```bash
bash scripts/ops/install_prod_agent_readme.sh
bash scripts/ops/install_prod_agent_readme.sh --execute
```

Default mode is dry-run. The installed file is `/etc/fh/AGENT_README.md` and
must not contain secret values.

## Incident Playbooks

App route is down:

- Run `prod_doctor.sh`.
- Check `apache2`, `php8.5-fpm`, deep health, and recent Apache/app/PHP logs.
- Do not restart services until logs identify a plausible service-level issue.
- After any restart or config change, run `prod_validate_after_change.sh`.

Deep health fails:

- Confirm the app homepage and PDF renderer health separately.
- Separate failure modes before changing anything:
  - `401`: Kuma or the probe is missing the `X-Health-Token` header or using
    the wrong host-local value.
  - `503` with JSON dependency details: inspect the named dependency and app
    logs.
  - connection/TLS failure: route as availability or proxy issue before app
    debugging.
- Check PHP-FPM env wiring and app log summary after the status class is known.
- Do not print the health token, Kuma header value, `/etc/fh` file contents,
  Push URLs, Kuma DB rows, or raw production config. Record only whether the
  header is present/configured and which sanitized status class was observed.

PDF rendering fails:

- Check `fh-pdf-renderer`, container status, and `http://127.0.0.1:3003/healthz`.
- Review redacted PDF renderer logs.
- Confirm the app still uses `PDF_RENDERER_URL=http://127.0.0.1:3003`.

Kuma is red:

- Compare public HTTP checks with Push monitor freshness.
- Run the relevant fixed
  `/usr/local/libexec/fh-kuma-push-runtime-v1/scripts/ops/kuma_push_*.sh`
  entrypoint manually only when the env file exists on the host and output can
  stay redacted. See `docs/ops/production-kuma-push-runtime.md`.
- Preserve the intentionally disabled retention-success Env setting
  (`KUMA_RELEASE_RETENTION_MONITOR_ENABLED=0`). For separately approved future
  reactivation, follow `docs/uptime-kuma.md`; never print the protected Env or
  overwrite it with the example configuration.
- Never print Push URLs or tokens.

Disk, memory, or swap pressure:

- Use `prod_doctor.sh` for resource facts first.
- Use `prod_cleanup_inventory.sh` for read-only cleanup classification before
  proposing any deletion.
- Use `prod_dump_producer_admission.sh` only for the separate ROB-483
  aggregate, read-only registry/manifest observation. Installation, monitoring
  activation, and every object mutation remain separate approvals; see
  `docs/ops/production-dump-producer-admission.md`.
- Use `prod_build_cache_retention.sh` for the separate, read-only Docker
  build-cache policy snapshot. Its execute path still requires an explicit
  ROB-450 live-write confirmation; see
  `docs/ops/production-build-cache-retention.md`.
- Use `prod_release_archive_dump_retention.sh` only for the separate ROB-453
  release-directory, archive-pair, and verified-dump snapshot. Its default is
  read-only; helper installation, execute approval, monitoring activation, and
  timer enablement remain separate production changes. See
  `docs/ops/production-release-archive-dump-retention.md`.
- When an unrelated unsafe stage blocks general retention, use the separately
  reviewed release-only manual path in
  `docs/ops/production-manual-release-cleanup.md`; do not bypass a blocked
  helper with a broad filesystem delete.
- For an approved one-time cleanup of complete historical release archive and
  provenance pairs, follow `docs/ops/production-manual-archive-cleanup.md`;
  the disabled general retention service remains unchanged.
- Retain ordinary probe bundles and matching `.provenance` files under
  `/root/fh-ordinary-probe-bundles`; keep `/root/releases` for application
  release pairs and any valid legacy holds. This path rule does not authorize
  moving or deleting production files, and the new directory is outside automatic
  retention and deletion.
- For native journal rotation, aggregate inspection, and approved manual cleanup,
  see `docs/ops/production-journald-retention.md`.
- For aggregate daily application-log inspection and approved manual cleanup,
  see `docs/ops/production-app-log-retention.md`.
- Avoid broad cleanup commands. Identify the path or service causing growth.
- Do not delete backup, release, or Kuma data paths without explicit approval.

If an older host snapshot contains unverifiable archive-only releases:

- Keep any valid hold record with its exact archives until separately authorized
  disposition; see `docs/ops/production-legacy-release-hold.md`.
- Never reconstruct historical provenance. New release artifacts continue to
  receive provenance through the normal build path.

Certbot or TLS issue:

- Check certificate expiry and timers through `prod_validate_after_change.sh`.
- For hybrid TLS key exchange, see the [post-quantum readiness inventory and
  acceptance procedure](post-quantum-readiness.md).
- Use `--with-certbot-dry-run` only when needed; it talks to Let's Encrypt.
- Do not replace certs manually unless the Apache vhost state is understood.

Suspicious log spike:

- Start with `prod_logs_summary.sh --since "60 min ago"`.
- Use raw logs only when the redacted summary is insufficient, and redact before
  pasting anything into chat, docs, or Linear.

Session accumulation or a stale retention marker:

- Read `docs/ops/production-session-retention.md` before doing anything.
- Start with the default read-only `prod_session_retention.sh` and the cleanup
  inventory. Installation, execute mode, monitoring activation, and timer
  enablement are four separate production changes and require explicit scope.

## Stop Conditions

Stop and ask for operator direction if:

- a command would delete or overwrite DB dumps, Kuma data, release archives, or
  provider snapshot evidence;
- a command would print secret-bearing file contents;
- a posture check would need raw Apache, SSH, firewall, listener-address, or
  `/etc/fh` config instead of classes/flags;
- app health and rollback direction are both unclear;
- the observed server shape differs from the accepted Ubuntu 26.04 baseline;
- a fix requires changing deployment model, host Node policy, Kuma monitor
  definitions, database schema, or provider snapshot retention.

## Anti-Drift Rule

Keep this file as the human and agent entry point for production operations.
Move details into scripts when they can be checked mechanically. Keep
`AGENTS.md` and `docs/agent-harness-index.md` as short maps.
