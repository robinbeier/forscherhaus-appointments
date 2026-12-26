# CI Test Execution

`.github/workflows/ci.yml` defines job triggers and blocking behavior.

For booking journeys and their concrete protection, see the
[booking test map](booking-test-map.md).

## Main tests and coverage

- `phpunit.xml` runs the main unit suite, including CI and operations tooling
  tests in `tests/Unit/Scripts`.
- `phpunit.coverage.unit.xml` measures the selected request-data library
  test files. Tooling tests are not repeated here: the coverage source is
  application code, not the tooling scripts.
- `phpunit.coverage.integration.xml` retains application and integration tests.
  The main suite remains necessary because not every application unit test is
  selected by the coverage configurations.
- Coverage thresholds are defined by the
  [coverage-delta policy](../scripts/ci/config/coverage_delta_policy.php).

Useful workflow checks live in `tests/Unit/Scripts/CiWorkflowContractTest.php`:
main-suite failure handling, database setup and cleanup, root deployment
checks, and explicit deterministic integration-test settings. Path selection
is tested by `tests/Unit/Scripts/CiPathFilterMatrixTest.php`.

## Independent general and root tests

In GitHub CI, `build-test` excludes the `root-deployment` group. The independent
`root-deployment-tests` job executes those classes through the existing
root regression script, plus the retained Python scanner tests. Both jobs are
blocking when selected. General tests, root tests, application PHPStan, and
request DTO checks use one conservative changed-path filter: ordinary Markdown
under `docs/` skips their runtime preparation and execution. Docs consumed by
existing contract tests are explicitly included. Every other path, including
root-level agent instructions, configuration, unknown paths, and mixed code/doc
diffs, keeps those checks. The workflow itself still runs on documentation
changes. The root job
installs only Composer dependencies; it needs no Node, application database, or
application configuration. Its database-restore fixtures use their own pinned
MariaDB image.

The group prevents ordinary tests inside those classes from running twice and
avoids rediscovering root-only tests in the general CI run. Local `phpunit.xml`
and coverage selection are unchanged; running the normal local command still
discovers all tests and applies their existing platform prerequisites.

The host-PHP `build-test`, `coverage-shard-integration`, and `deep-runtime-suite`
jobs provision four synthetic login KDF lock slots before authentication tests.
The CI-only helper uses the same root-owned directory and runner-owned slot
permissions as the deployed runtime, then exports the runner UID/GID for CLI
test processes. Docker-backed jobs use their own container provisioner. The
root-run calendar canary replaces the image command, so it invokes that
provisioner explicitly and passes the provisioned `www-data` UID/GID to its
isolated PHP test server, which otherwise inherits the root test process.

The `calendar-canary-regressions` job runs the calendar authorization,
zero-surprise canary, Customers UI fixture lifecycle, Provider UI fixture
lifecycle, and root-dependent CSP activation/status tests inside one fresh,
isolated root PHP container with a separate database where required. It fails
on skipped tests and uploads a separate JUnit receipt for each suite before
removing its owned stack. The worktree inventory Python tests run in their own
parallel job. A lightweight
`test-routing` check flags newly added test files without a reviewed CI route;
it checks workflow command text without shell comments rather than filter or
artifact mentions and requires an explicit root-script entry for newly added
`root-deployment` tests.
On a push, the check compares the full range from the event's previous commit;
renamed test destinations are checked as new paths.
The hosted receipts, rather than this static check, establish actual execution.

The calendar job reuses the bounded PHP layer archive keyed from the same
`docker/php-fpm` build input as the Defense job. A cold cache, a missing
restore, or a failed restore discards the import and performs a normal
cache-free PHP build before the root suites run. A classified missing-layer
cache import may recover in the same cache-free way; other unknown build
errors fail closed. The job publishes the `php-build` receipt with cache
state, image identity, and build phase timings; this receipt documents
preparation behavior and does not establish a warm-hit performance claim by
itself. Calendar uses a job-specific `-calendar` save-key suffix so parallel
Defense and Calendar saves cannot collide while both retain the shared recipe
restore prefix.

## Per-test receipts and skips

The `build-test`, `root-deployment-tests`, and
`calendar-canary-regressions` jobs save PHPUnit JUnit and Open Test Reporting
(OTR) XML plus a compact
`*.cases.json` CI artifact. Each entry records job, GitHub run, suite, class,
test name, and the actual `pass`, `fail`, `error`, or `skip` status. PHPUnit's
JUnit logger omits skip reasons, so the paired OTR report supplies them;
test-specific warning output is associated with the case. The root job also
uses PHPUnit's `--display-warnings`; its existing gate log retains the named
warning details without adding them to the normal passing-case output.
Missing, invalid, or inconsistent reports fail the receipt step. The
existing Defense per-test receipts remain unchanged.
If PHPUnit emits an OTR method start without a finish event while JUnit
records the matching case as passed, the case remains a JUnit pass and carries
`otr_result: started_without_finish` so that this evidence limit is visible.

A skip is not a passed test. A separate test path counts as a counterpart only
when its own run and case receipt show that it executed. Runner warnings
without a test association and full PHPUnit output remain visible in the
existing gate logs. Timing comparisons must include receipt generation and
upload in the total time to merge readiness, not just PHPUnit duration.
The Calendar/Canary job retains the first failure result while running its
remaining isolated suites, so a failed case does not prevent the other case
reports from being produced.

Architecture/ownership documentation and CODEOWNERS checks continue to run.
The architecture-boundaries job skips PHP setup and Composer installation for
ordinary docs; its existing Deptrac selector still produces the normal skipped
report, and the Python component-boundary check still runs.

## PHP-only job preparation

The application PHPStan, request DTO, and request-contract jobs install only
Composer dependencies. Their analysis, unit tests, and adoption checks do not
consume generated frontend assets. `build-test` installs its JavaScript test
dependencies without building assets. Only browser checks prepare runtime assets.

The changed-JavaScript job uses a [shared selector](../scripts/ci/js-lint-changed.sh)
before setting up Node or installing packages. It selects changed, existing
non-minified files under `assets/js/` for ESLint. Frontend build-tooling and
compiler-test changes can also require Node even when no application JavaScript
changed. Whenever Node is needed, the job runs the compiler regression tests;
ESLint runs only on the selected source files. `npm ci --ignore-scripts` installs
their dependencies without building application assets. A failed diff check
fails the job instead of reporting no changes.

## Integration coverage preparation

The integration coverage shard runs PHP with Xdebug directly on the GitHub
runner, as the main test job already does. Only MySQL runs in Compose. Its
local `config.php` points to `127.0.0.1`; the repository sample remains unchanged
for normal Docker development.

After database readiness, `APP_ENV=testing php index.php console install fixture` creates the seeded
instance using the existing bounded retry loop. Installation failure stops
the job before coverage runs. Diagnostics and unconditional Compose cleanup
remain in place. The coverage shards install their own locked Composer
dependencies after setting up PHP. The standalone `coverage-delta` job uses
PHP to merge the downloaded Clover/XML reports and evaluate the policy; it does
not need a Composer vendor tree. Coverage result artifacts still pass between
the coverage shards and their merge job.

The selected suite needs neither a PHP-FPM web server nor a browser. PDF and
health controller unit tests use test doubles for network calls. The separate
deep runtime and browser checks use the host PHP test server described in
[the Docker guide](docker.md#github-integration-runtime).

Use actual GitHub runs to compare elapsed time and covered statement lines;
local full validation still uses Docker.

## Deep runtime failures and reruns

The shared deep runtime job prepares the environment once, runs every selected
suite, and saves the complete manifest before checking its results. A failed
suite also fails this executing job. GitHub's **Re-run failed jobs** therefore
reruns the tests, rather than only rereading a failed report. Each executing
attempt publishes its own named artifact, which the verdict jobs receive through
the producer's output. Missing reports fail closed instead of falling back to an
older attempt. Upload and cleanup still run on failure.

The separate verdict jobs retain the individual blocking check names and read
that manifest. They do not execute tests. If retrying one job manually, choose
`deep-runtime-suite`, not an individual verdict job. Locally, the full gate uses
the executing command's exit code and no longer repeats each verdict separately.

## Local quick and full checks

`pre_pr_full.sh` runs `pre_pr_quick.sh` first and stops if it fails. The quick
check owns the application PHPStan run, so the full check does not repeat it.

| Check | Quick alone | Full |
| --- | --- | --- |
| Application PHPStan | Once | Once, through quick |
| Request DTO checks | Included | Included through quick |
| Broader request-contract checks | Not included | Included after quick |
| Deep integration and optional coverage | Not included | Included |

Request DTO and request-contract suites overlap but have different scopes.
The local full check runs the complete Deptrac analysis once in Docker. A
successful full analysis already rules out violations in changed files, so
the local check does not repeat the narrower changed-file analysis on the
host. GitHub CI retains its changed-file gate and report. CODEOWNERS and
component-boundary checks remain separate. Each stage keeps its existing
Docker cleanup, including failure handling.

## Comparing CI duration

Use GitHub Actions job and step timestamps for a specific before/after
comparison. Record both run links and the changed workload. A shorter parallel
job does not necessarily shorten the overall workflow by the same amount.
Do not describe two runs as an established statistical baseline.

## Defense job selection and build timing

The `defense-cycle-ordinary-flows-shard-1` and
`defense-cycle-ordinary-flows-shard-2` jobs each depend on `changes`, claim a
fresh Docker/MySQL stack, and run disjoint halves of the ordinary Defense
suite. The required `defense-cycle-ordinary-flows` aggregator fails closed
unless both shard jobs succeed and each supplies one passing receipt. Each
shard uses its own cache-save key and receipt artifact; the aggregator retains
the existing required-check name and publishes the combined receipts.

Both jobs fetch the pinned MySQL image if missing while building PHP. The
build step waits for both commands and fails if either fails. Only the
isolated runner starts services. Compare the combined build step plus
`compose_start` with the previous serial sum. The PHP cache report times
BuildKit alone, so it cannot establish a workflow speedup.

Baseline on 2026-12-24, from [run 51530899107](https://github.com/robinbeier/forscherhaus-appointments/actions/runs/51530899107)
through [run 51584719452](https://github.com/robinbeier/forscherhaus-appointments/actions/runs/51584719452):
34 of 35 PR runs passed, one failed in build-test, none reran. Each success
had the same 800 distinct passing Defense class/case pairs (433 + 367).
The aggregator finished last in all 34. Median / nearest-rank P95 in seconds:

| Measurement | Shard 1 | Shard 2 |
| --- | ---: | ---: |
| Job creation to start | 10.5 / 53 | 12 / 51 |
| Job start to isolated step | 38 / 45 | 37.5 / 49 |
| PHP build step | 15 / 19 | 15 / 17 |
| Compose start within isolated step | 13.8 / 16.3 | 13.6 / 16.9 |
| PHPUnit within isolated step | 120 / 152.4 | 116 / 146.1 |
| Whole job | 202 / 237 | 194.5 / 242 |

Workflow elapsed time was 252 / 324 seconds. Summed job time was 16.08 /
18.43 runner-minutes before billing rounding. Compare like routes separately:
32 successes ran 16 jobs and only two ran 24 of 25 (18.65 runner-minutes
median). Shard 2 finished later in 10 runs, with one tie. Moving 14 seconds from the first
finish time to the second with all other timings fixed raised the modeled
workflow median to 259 seconds. Keep the partition and remeasure on natural
runs before moving classes.

Both shards reuse the existing `runtime_checks_required` output without a
separate allowlist or draft exception.
Ordinary Markdown under `docs/` skips the complete job; runtime, contract,
unknown and mixed changes select it. The same filter includes both rename paths
and deleted files. A scope like PR #571 remains selected.

Workflow triggers stay unchanged: pull requests compare against their base,
while pushes to `main` compare against the preceding push through
[paths-filter's existing defaults](https://github.com/dorny/paths-filter/tree/v3).
The workflow still starts for prose changes, so its job-level skip can finish
without leaving a path-filtered workflow pending. GitHub documents this
[job-condition behavior](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions).
A skip is not evidence that tests passed. Failed, pending or missing required
checks still block landing; a failed `changes` job must not be mistaken for a
legitimate prose skip.

Measure the `changes` dependency and the complete workflow as well as the
selected Defense job. A local selector matrix verifies routing, not a real
hosted prose skip: retain that evidence gap until a regular prose change occurs.

Each Defense shard retains its isolated application/session checks and fresh
Docker data lifecycle. Only PHP image preparation uses the
[bounded layer cache](docker.md#defense-ci-php-layer-cache). The shard-specific
`php-build-defense-cycle-ordinary-flows-shard-*` artifact contains the cache state,
recipe key, loaded image ID and measured phase times. Existing gate evidence
and cleanup failure handling are unchanged.

The job also checks the actual ordinary production CLI entrypoint with PHPStan.
Its bootstrap loads only the libraries explicitly required by that entrypoint
and rejects imports without a corresponding runtime class; PHPStan catches
unresolved source references before a production probe starts. The existing
isolated tests continue to cover fixture recovery and interruption cleanup.
The summary records this as
`ordinary_operator_entrypoint` so its time cost remains visible.
The signal regression covers TERM delivered while the account child is active
and cleanup after that child returns. It does not establish bounded recovery
from a permanently hung child; the retained marker and independent timer still
require operator-controlled recovery if the shared lock never becomes free.

The pre-change observation was 182 seconds for the job, including 111.9 seconds
for PHP build and 22.2 seconds for 97 tests / 668 assertions. This single run is
not a statistical baseline. The provisional warm-job target is at most 100
seconds, including transfers and setup; implementation and contract tests do
not prove that target. Use regular PR/main runs only. Record cold, warm and
unavailable-cache runs separately; if ROB-564 has no natural warm observation,
carry that measurement gap into ROB-565. Report the job and complete workflow
separately rather than treating their durations as interchangeable.


### PHP cache reliability follow-up (2026-09-16)

Natural hosted runs showed a real earlier cache hit, followed by repeated
missing-layer failures with the same Buildx 0.37.0 / BuildKit 0.32.2 versions.
These are observations, not a controlled benchmark:

| Run | Event | PHP helper total | Cache attempt | Recovery build | Export |
| --- | --- | ---: | ---: | ---: | ---: |
| [34758769174](https://github.com/robinbeier/forscherhaus-appointments/actions/runs/34758769174) | PR #572 | 24.809 s | 24.550 s, hit | — | — |
| [34801289293](https://github.com/robinbeier/forscherhaus-appointments/actions/runs/34801289293) | PR #599 | 180.743 s | 45.272 s, timeout | 124.632 s | 10.651 s |
| [34801868088](https://github.com/robinbeier/forscherhaus-appointments/actions/runs/34801868088) | main | 182.916 s | 45.277 s, timeout | 127.809 s | 9.575 s |
| [34802719894](https://github.com/robinbeier/forscherhaus-appointments/actions/runs/34802719894) | main | 166.801 s | 45.245 s, timeout | 108.696 s | 12.551 s |
| [34936824102](https://github.com/robinbeier/forscherhaus-appointments/actions/runs/34936824102) | PR #601 | 175.742 s | 45.248 s, timeout | 118.863 s | 11.272 s |
| [34937299471](https://github.com/robinbeier/forscherhaus-appointments/actions/runs/34937299471) | main | 192.876 s | 45.273 s, timeout | 127.234 s | 20.023 s, timeout |

Run 34936824102 took 302 seconds for the Defense job, including 176 seconds
for the build step and 65 seconds for the test step. The historical 122-second
job is not directly comparable because suite and setup costs have changed.
The repeated 45-second attempts followed cached-vertex missing-blob errors;
successful optional exports did not establish reuse in the next run.

The archive transport change must be measured on its ordinary PR run and later
natural main/PR runs. Record restore/save step durations alongside helper phases,
cache outcome, exact SHA and total Defense/workflow duration. The first archive
miss is a cold observation, not warm-cache proof. Acceptance requires repeated
natural warm reuse without missing-blob recovery and lower total PHP preparation
including transport. Keep this evidence gap open until those runs exist; do not
create no-op changes or rerun CI solely to generate measurements. An unavailable
cache must still permit the normal build, tests and cleanup to finish.
