# Architecture

The repository is a single coordinated release containing one root executable crate,
one shared library crate, one binary crate per command, and one tests/tooling crate.
Every crate project file uses a crate-local object directory, and binary crates
use a crate-local executable directory. The common library uses a crate-local
library output directory. Metadata validation checks these GPR directory
assignments so subcrates do not share build products.
The same metadata validation binds root, common, tests, and command subcrate
manifests to synchronized version, MIT license, maintainer, project-file, and
build-profile metadata. It also binds executable manifests to exactly the
expected executable name, and binds each GPR to the corresponding single main
source from the compiled command inventory.
The same inventory-driven metadata check rejects any dependency from the root
crate to a command binary crate, and rejects command-to-command crate
dependencies. Tests use `posix_tools_common`, `aunit`, `project_tools`, and the
library dependencies of command packages compiled directly into the test runner;
they must not depend on root or command binary crates. Commands share runtime
services through `posix_tools_common`.

Command executable mains are thin instantiations of `Posix_Tools.Host_Adapters.Run_Command`.
Command behavior lives under `Posix_Tools.Commands`.

`Posix_Tools.Commands.Contexts.Context` is the process-facing command context.
It owns argument access, output/error writes, environment lookup for command
code that needs it, physical current-directory lookup, and raw standard-input
reads for byte-oriented commands. Tests override these primitives in
`Test_Contexts.Capturing_Context`. The context records standard-output failure
at the process boundary so command code can return an operational failure
without confusing a failed write with a failed input read.

Reusable host-specific operations are isolated under `Posix_Tools.Host_Adapters`.
The production context delegates environment lookup, physical current-directory
lookup, terminal checks, and standard stream access to host adapter child
packages rather than importing host-facing packages directly.
Shared file helpers delegate file operand open/read/close operations to
`Posix_Tools.Host_Adapters.File_System`, whose production implementation uses
hostkit descriptors for byte reads; command packages and helpers retain byte
scanning, header, and output policy.
`Posix_Tools.Host_Adapters.Executables` wraps hostkit executable lookup,
executable checks, temporary capture files, bounded identity invocation, and
hostkit-descriptor-based identity-output validation for the root verifier.
POSIX command packages must not import hostkit directly.
Source dependency checks use the packaged source inventory, covering both
`common/src` and command libraries and platform units under `tools/`. Command
packages access file I/O through host adapters and terminal styling through
`Posix_Tools.Presentation`.

`awk`, `grep`, and `sed` are integrated as binary crates under `tools/awk`,
`tools/grep`, and `tools/sed`, backed by `awklib`, `greplib`, and `sedlib`.
They are included in the release inventory and package checks. `awk` and
`sed` use their own process-facing CLI layers and do not use the in-memory
`Posix_Tools.Commands.Contexts.Context` command package model used by the
smaller utilities. `grep` does: its command package,
`Posix_Tools.Commands.Grep`, lives in `tools/grep/src/library` beside the
greplib dependency only it has, runs through a thin
`Host_Adapters.Run_Command` wrapper, and writes greplib's search events to the
context as they arrive. The tests crate compiles that library directly, as
explore's tests compile explore's, so grep is tested through
`Test_Contexts.Capturing_Context`.

`rg` follows the same context model in `tools/rg/src/library`. Its parser can
accept an explicit argument vector, so configuration arguments are merged
without replacing the caller's stream and locale services. Collected file sets
retain whether each file was discovered recursively, preserving binary policy
when sorting or transformation changes the execution path. Runtime diagnostics
carry explicit input, ignore, matching, resource, or output categories; message
suppression is independent of the diagnostic's wording and translation.
`Posix_Tools.Host_Adapters.Compressed` lives beside `rg` to keep its native
compression dependency local to that command. Decompression, preprocessors,
and hostname capture use owned external-writer paths from
`Host_Adapters.Temporary_Storage`; explicit cleanup reports failures and defers
retries, while finalization also cleans resources during exception unwinding.
Listing and searching construct the same discovery-policy record; traversal
composes that record with worker and search settings. A normalized result plan
keeps file selection, quiet output, and passthrough behavior consistent across
streaming, multiline, and optimized search paths. Configuration bootstrap and
normal argument consumption share option-arity metadata.

`Posix_Tools.Process_Results.Outcome` preserves normal child exits, signal
termination, failed lookup, failed invocation, and host failure as separate
variants. The process context exposes that result to `xargs`, whose status
classification is shared with the pure status helper. Existing convenience
overloads project the result to a shell-style integer for commands that only
propagate that status.

`rg`'s private `Encodings.Data` package is generated under `tools/rg/generated`.
The Ada tooling generator reads pinned WHATWG indexes and labels from
`tools/rg/data/encoding`; metadata validation verifies their digests and checks
both generated units against a fresh regeneration. The maintained encoding
package contains normalization and lookup algorithms.

Byte-oriented helpers live under `Posix_Tools.Streams`. `Posix_Tools.Streams.Lines`
defines the LF segment contract used by file-oriented command behavior: newline
segments keep the LF byte and final partial segments are not modified.

Standard input, standard output, and standard error are accessed through
`Posix_Tools.Host_Adapters.Streams`, whose production implementation uses
hostkit descriptors for byte reads and writes. Command algorithms use context
primitives instead of reading or writing process global streams directly.

`Posix_Tools.Streams.Counting` owns byte, LF-line, character, and word counting
state so `wc` can count across bounded input chunks without resetting word or
decoder state at buffer boundaries. UTF-8 decoding is isolated in
`Posix_Tools.Text.UTF_8`, and deterministic Unicode whitespace classification
is isolated in `Posix_Tools.Text.Classification` with a recorded Unicode
version.

`Posix_Tools.Localization` is the narrow adapter over the `messages` runtime.
Help rendering asks the command context for an effective locale and resolves
message identifiers from `common/messages/posix_tools.catalog`, falling back to
stable English defaults if the catalog or locale key is unavailable.

`Posix_Tools.Presentation` is the only project-owned adapter over
`terminal_styles`. Help, root headings, and diagnostics pass through it with
explicit styling modes and destination terminal status. Command data output
such as `cat`, `wc`, `pwd`, `echo`, pathname results, and copied file data
bypasses presentation styling. Production stdout and stderr terminal status are
obtained independently through `Posix_Tools.Host_Adapters.Terminals`, which
delegates the platform question to hostkit descriptors.

`tail` suffix processing uses bounded retained memory while the requested
suffix fits the memory threshold. Larger byte and line suffix cases spill
through `Posix_Tools.Host_Adapters.Temporary_Storage`, whose production
implementation uses hostkit descriptors, and fail without partial output when
the configured spill limit is exceeded.
