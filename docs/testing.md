# Testing

**Test fixtures**

Build the full test project to include `process_group_helper`. The POSIX
tests use it for raw output, signals, child cleanup, exit statuses and
executable lookup. Run the `basic`, `file` and `xargs` suites separately.

The `posix_tools_tests` crate is the home for unit, command, root, adapter,
integration, conformance, and regression tests. It uses an AUnit aggregate
suite exposed by `All_Suites.Suite`.

The executable accepts:

- `test`
- `test --suite <name>`
- `test --suite property`
- `test --suite text`
- `test --category unit`
- `test --category integration`
- `test --category regression`
- `test --category locale`
- `test --category presentation`
- `test --list` with any of the selectors above
- `build`
- `check`
- `format-check`
- `docs`
- `generate-encoding-data`
- `conformance`
- `prove`
- `package`
- `release-check`
- `release`

Invoking `posix_tools_tests` with no arguments runs the normal AUnit suite.
The `--suite` selector names a group of tests or one command's tests. The
groups `basic` (or `common`), `streams`, `text`, `regression`, `locale`,
`presentation`, `property`, and `command` (all command-package tests) select
every test whose name starts with the group. A command name such as `wc`,
`tail`, or `root` selects that command's tests by their whole name: `tr` selects
`command:tr ...` but not `command:true ...`, and `id` does not select
`command:identity ...`. `awk`, `sed`, and `explore` are not AUnit selectors in
this driver. Explore's separate test crates run through the build and release
gates on POSIX hosts. AWK and sed have executable help, version, identity, and
catalog-fallback checks in the release gates; their former standalone suites
are not included or run here. Unknown suite names fail with usage status
instead of running an empty AUnit selection, as do external-only
suite names. Category selectors divide the suite between
them: `unit` selects the `basic`, `streams`, `text`, and `property` groups,
`integration` the `command` group (registered command-package entry points),
`regression` the regression-prefixed tests, `locale` the locale-dependent help
and diagnostic tests, and `presentation` the terminal styling boundary tests.
Regression selectors are generated from rows of `generated/regressions.csv`
that name canonical AUnit tests; when several regression rows share one test,
that scenario still executes only once. Executable-only regressions name the
`release-check` validation artifact instead and run in its integration stage.
Conformance is checked by the `conformance` subcommand, not by a test category.
`--list` prints the name of each test the selectors choose, one per line, and
runs none of them.

Regression-prefixed registrations are selector aliases for canonical unit or
command registrations. An unfiltered run executes each canonical scenario
once; `--category regression` executes the aliases so regression IDs remain
directly selectable and visible without doubling the normal suite.

The `rg` differential test accepts the first version line of the pinned
`ripgrep 15.2.0` executable. It rejects this project's `rg`, whose version output
also mentions the compatibility reference. Set `POSIX_TOOLS_RG_REFERENCE` to
an explicit reference executable path to avoid depending on `PATH`; an invalid
explicit reference fails the test. Without an explicit path, a missing or
incompatible reference prints a `SKIP` message. Set
`POSIX_TOOLS_REQUIRE_RG_REFERENCE=1` to make that condition fail validation,
including when running `release-check`.

## What each subcommand runs

Each subcommand runs a fixed list of steps, in order. The lists are in
`tests/src/tooling_steps.ads`; the driver runs exactly those lists, and the
metadata checks hold the lists to their rules (release is release-check on a
clean tree plus the release checksums, the build comes before the smoke tests,
and whatever writes generated files is followed by the metadata checks).

- `test`: the AUnit suite, or the part of it a selector names.
- `check`: builds every maintained crate (and runs Explore's POSIX test
  programs), then runs the metadata, format, and conformance metadata checks
  and the AUnit suite.
- `build`: builds the common crate, the root crate, every command crate and
  the tests crate through Alire, and on POSIX hosts builds and runs explore's
  two test crates; then the metadata checks.
- `format-check`: the metadata checks, then the format checks.
- `conformance`: the metadata checks, then the conformance metadata checks.
- `prove`: the metadata checks, then the GNATprove targets.
- `docs`: writes `docs/commands/index.md`, `generated/command_inventory.csv`,
  `generated/manual-index.md`, and `generated/man/*.1` from the compiled
  inventory and `docs/commands/*.md`; then the metadata checks.
- `generate-encoding-data`: writes the private `Encodings.Data` package under
  `tools/rg/generated` from the pinned WHATWG JSON inputs under
  `tools/rg/data/encoding`, refreshes the package manifest, then runs the metadata
  checks. The metadata checks verify input SHA-256 digests and compare a fresh
  in-memory regeneration with both committed Ada outputs.
- `package`: writes `generated/package-files.txt` and
  `generated/package-manifest.txt`, runs metadata validation, then writes and integrity-tests
  `dist/posix-tools-<version>-source.7z`, which needs `7z` or `7zz` on the
  path.
- `release-check`: encoding data, `docs` and the package manifest, the build, the selector
  smoke, staged identity verification, and the executable smoke; then the
  metadata, format, conformance metadata, and proof checks and the AUnit
  suite. The archive is created only after every check passes.
- `release`: requires a clean source tree, regenerates encoding data, documentation,
  and the package manifest, and requires the tree to remain clean. After validation
  succeeds it checks the tree once more immediately before creating the
  archive and `generated/release-checksums.txt`, so released source always
  corresponds to the committed tree.

Current registered suites include path tests, numeric tests, tail ring arithmetic tests, and wc field arithmetic tests.
They also include stream LF segment tests, stream byte and UTF-8 counting tests, command-package tests, root-command
tests, locale-dependent help and diagnostic tests, and regression coverage for binary fixtures, command option
ordering, `env` utility status propagation, verbose output failures in `cp`, `ln`, `mv`, and `rm`, `xargs` status
classification, `head`, `tail`, and `wc`.

Deterministic property coverage uses fixed seeds that are reported in assertion
labels, which are built from the seed constant each test starts from. The initial property suite exercises generated slash-only pathname
invariants for `basename` and `dirname` with seed `0x50540001`, and generated
byte-stream LF segment split/reassembly with seed `0x50540002`. Shared parser
coverage generates grouped short options and unknown options with seed
`0x4F505453`. Command-level property coverage also exercises `cat` byte
preservation for implicit standard input and explicit `-` standard input with
seed `0x50540003`, generated `basename`/`dirname` command output with seed
`0xBA5ED123`, generated `echo` operand-vector output with seed `0xEC400001`,
generated `true`/`false` operand-ignore behavior with seed `0x7F00F15E`,
generated `pwd` option-precedence behavior with seed `0x50574431`, generated
`head -n` file-prefix behavior with seed `0x48454144`, generated `head -n`
standard-input prefix behavior with seed `0x4845AD15`,
generated `tail -c` file-suffix behavior with seed `0x5441494C`, generated
`tail -c` standard-input suffix behavior with seed `0x54414953`, `wc -c`
file-input equivalence to input byte length with seed `0x5EEDC0DE`, `wc -c`
standard-input equivalence with seed `0x57C00001`, `wc -l` file-input
equivalence to LF byte count with seed `0x1F1E5EED`, and `wc -l`
standard-input equivalence with seed `0x57C0000A`. Inventory-derived coverage
also checks `posix-tools list`, `paths`, and `verify` inventory ordering, plus
`posix-tools help <command>` output for every compiled command against direct
command metadata. Locale tests also verify that `posix-tools list` command data,
all executable version output, both root version entry points, and all internal
identity output do not change across default, English, Danish, and unknown
locales; `posix-tools verify` status labels are checked against English fallback
and Danish catalogs. Presentation tests check forced styled, forced unstyled,
and automatic redirected command help, root help, and diagnostic rendering,
including independent stdout and stderr terminal-state checks. Generated
`tail -n` LF line suffix behavior uses seed `0x5441494E`.

`Test_Contexts.Capturing_Context` provides deterministic arguments, stdout,
stderr, environment values, physical current-directory values, and raw standard
input bytes. Command tests use it to verify standard-input behavior without
mutating process global streams. It can also force stdout failure after a
selected byte count so command tests can verify partial-write handling and
aggregate failure status.

`posix_tools_tests build` invokes Alire through `project_tools` for the common
crate, root crate, every command subcrate, and the tests crate. On POSIX hosts
it also runs `explore`'s own two test crates. `tools/explore/tests` tests explore's packages directly.
`tools/explore/e2e` runs the built `explore` end to end: in a pseudo-terminal
from bracke-terminal's `terminal_pty`, with bracke-terminal's emulator core,
`terminal_core`, on the other side in place of its window. The core answers
explore's identity, device-attribute, and size queries, receives its graphics
and clipboard requests, and keeps the screen it draws, which the tests read cell
by cell: starting and quitting with every terminal mode restored, browsing and
previews, a copy, a resize, the clipboard, an image placed with placeholders,
and a shell command run on the main screen. The same crate times explore on a
directory of 100,000 entries against its budgets: the first frame, handshake
included, within 100 milliseconds, and every key -- moving, jumping to the
end, typing a filter -- answered within 100 milliseconds whether or not the
directory is still being read. It needs the `terminal` repository checked out
beside this one.
The release gates run selector smoke tests for `--suite cat`, `--suite cp`,
`--suite tr`, `--suite id`, `--suite chgrp`, `--suite xargs`, `--suite root`,
`--suite command`,
`--suite property`, `--category unit`, `--category integration`,
`--category regression`, `--category locale`, and `--category presentation`
after the tests executable is built, each with `--list` and under a deadline.
Each list must name the tests the selector chooses and none it does not:
`--suite cat` lists no `command:cp` test, `--suite tr` no `command:true` test,
and the categories other than `integration` no command tests.
They also verify that incomplete, unknown, and external-only selectors fail with usage status 2
instead of silently broadening or ignoring the requested filter.
Registered AUnit procedures must have a unique fully qualified Ada name.
Overloaded test procedures use a uniquely named, non-overloaded wrapper for
registration so source-budget and duplicate-registration checks have a stable
identity without attempting to reproduce compiler overload resolution.
Differential reference invocations, including version detection, use the
shared byte-preserving capture runner with a ten-second deadline. It waits
through stop and continuation notifications, kills the owned process group on
timeout, and reaps the child. Exit observation retains the unreaped leader
until group cleanup finishes, so a recycled group id is never signalled. Cleanup
also stops the leader directly if it has left the original group. An Ada
companion under `tests/fixtures` exercises that move while leaving a descendant
behind. Regression tests cover raw NUL/LF preservation, stopped helpers, and
descendant cleanup. The same runner is used by tooling
checks and works in the ThreadSanitizer test build.
Multiline regressions include empty EOF matches on unterminated records,
context classification without submatches, and LF/CRLF anchor boundaries.
Focused progression and limit tests also cover adjacent empty matches, pattern
priority, UTF-8 preservation, CR-consuming patterns, inverted ranges, and
logical searched-byte totals.
CI applies the [versionlib backport](../.github/patches/README.md) and runs
the `hostkit` and `regexp` test suites before building this project's tooling
crate on every platform.

`posix_tools_tests format-check` scans maintained Ada, Alire/GPR, Markdown, CSV,
and text files for tab characters, trailing whitespace, and multiple
consecutive blank lines, skipping generated build outputs and binary fixtures.
`posix_tools_tests prove` invokes selected GNATprove targets directly through
`project_tools` against `common/posix_tools_proof.gpr`. The maintained target
inventory and documented non-SPARK boundaries are in `docs/proof-coverage.md`;
metadata checks keep that document synchronized with SPARK-enabled package
specs and the curated proof target list. These selected units enable
`SPARK_Mode` and are checked in proof mode with Z3, CVC5, and Alt-Ergo. Warnings
and unproved checks count as errors. Coverage is limited to the selected
units and the properties GNATprove checks.
Restricted sandboxes may block Why3's local proof-server socket; in that case,
run the same `prove` command in a normal host execution context.
