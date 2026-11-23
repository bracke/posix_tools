# Changelog

## 0.1.0

- Initial coordinated V1 repository with the root `posix_tools` crate, shared `posix_tools_common` library
  crate, tests/tooling crate, and one binary subcrate per compiled command.
- Compiled command inventory includes 31 POSIX-style utilities plus the non-POSIX `posix-tools` management
  executable; `awk`, `grep`, and `sed` are integrated command wrappers backed by sibling language/search
  libraries.
- Added structured command metadata, generated manual pages, command reference documents, conformance registry,
  regression registry, package manifest, release checksums, and source archive generation.
- Added messages-backed locale support for help and diagnostics, with command data output kept locale-invariant.
- Added host adapter boundaries for environment, filesystem, process, stream, signal, and terminal integration.
- Added release gates for inventory consistency, executable smoke tests, staged identity verification,
  archive integrity, checksum coverage, documentation consistency, formatting, conformance metadata, and selected
  proof targets.
- Added the native Ada `rg` crate, ripgrep 15.2.0 syntax-policy adapter, bounded sequential standard-input and file
  search, recursive traversal, hidden and maximum-depth controls, and lazy hierarchical `.gitignore`, `.ignore`,
  and `.rgignore` evaluation through `versionlib`; line, byte-column, and filename rendering; inverted selection and
  per-file match limits; quiet, selected-line count, match-count, match-only, files-with-matches, and
  files-without-match result modes; `--files` discovery and ordered `-g` path overrides through the shared traversal
  policy and `Version.Ignore.Wildcard_Matches`; ordered bounded `-f` pattern-file and standard-input sources;
  the pinned ripgrep 15.2.0 file-type catalog with `-t`, `-T`, and `--type-list`; compiled inventory registration;
  scoped parent ignore loading, `--no-ignore-vcs`, `--no-ignore-parent`, `-u`, `-uu`, and binary-searching `-uuu`;
  NUL-based `--binary` and `--text` input policies with bounded named-file prescans and standard-input spooling;
  traversal-time `--max-filesize`; bounded merged `-A`, `-B`, and `-C` context windows with configurable group
  separators; automatic and explicit per-file heading output; and AUnit coverage.
- Added independent NUL pathname output and NUL-delimited search-record modes to `rg`, plus safe `-L`/`--follow`
  traversal with ancestor-loop detection, broken-link diagnostics, and per-root `--one-file-system` boundaries.
- Added bounded `-U`/`--multiline` matching with dotall control, spanning-match rendering, context, counts,
  inversion, match-only fragments, and explicit incompatibility diagnostics for NUL-data mode.
- Added bounded `-r`/`--replace` output with ripgrep-compatible numbered and named capture expansion,
  literal-dollar handling, ordered pattern-set capture numbering, match-only output, context integration, and
  transformed-line grouping for replacements that span, remove, or introduce multiline record boundaries.
- Added bounded sorting for `rg --sort` and `--sortr`: per-root pathname order plus global, stable modification,
  access, and filesystem-supported creation-time order across discovered files, explicit operands, and stdin.
- Added `rg --stats` accounting for matches, selected lines, files, searched and rendered bytes, and measured search
  and total durations, including full-search quiet behavior and multiline, inverted, and maximum-count modes.
- Added `rg --color auto|always|never|ansi` output policy with span-level match highlighting and styled path and
  position metadata, using `terminal_styles` terminal policy without mutating process-wide state during rendering.
- Added iterative `rg --colors` rules for the named path, line, column, match, and highlight roles, including
  named, indexed 256-color, and RGB foreground/background colors, style toggles, role resets, and range-checked
  numeric parsing compatible with the pinned ripgrep SGR output.
- Added line-oriented `rg --json` output with begin, match, context, end, and summary events; byte-accurate offsets
  and submatches; replacement fields; aggregate statistics; and UTF-8 text or base64 byte values.
- Added bounded streaming `rg -E`/`--encoding` support for all 40 decoders and
  all 228 labels from ripgrep 15.2.0's pinned `encoding_rs` 0.8.35 WHATWG data,
  including exact malformed-sequence replacement, byte reconsumption, decoded
  offsets, and statistics.
- Added Unicode 16.0 simple case folding to `regexp` and rg regex/fixed-string
  searches, plus Unicode `Uppercase` property detection for smart case.
- Added complete Unicode 16.0 word classification and the `regex-syntax` 0.8.11
  property/alias inventory to `regexp`; `rg -w`, `\w`, and `\p{...}` now retain
  byte offsets across general Unicode text. Malformed UTF-8 is skipped as a
  nonmatching barrier, and JSON searches NUL-bearing inputs while reporting the
  reference-compatible binary offset.
- Added structured `rg --debug` and `--trace` diagnostics for configuration, regex compilation, ignore-rule
  provenance, path filtering, binary detection, search strategies, and per-file completion events.
- Extended `rg --json` to NUL-delimited `--null-data` searches, preserving escaped NUL record terminators,
  absolute offsets, context records, replacements, and statistics in the JSON Lines event stream.
- Extended `rg --json` to bounded multiline searches with complete touched-record events, block-relative
  submatch offsets, context and inverted records, zero-length progress, and replacement metadata.
- Added bounded native Ada task pools for `rg -j`/`--threads` searches across recursive discoveries, explicit files,
  and independent directory roots, with immutable shared compiled expressions, worker-local cursors, protected job
  and output coordination, deterministic whole-file emission, quiet/output-failure cancellation, a 64-worker
  ceiling, and explicit per-file output-buffer exhaustion.
- Completed nested scoped `(?u:...)` and `(?-u:...)` byte/Unicode matching in `regexp`, including preserved byte
  offsets, malformed UTF-8 barriers, and differential `rg` coverage against ripgrep 15.2.0.
- Completed messages-backed localization for `rg` parser, regex, traversal, input, worker, resource-limit, color,
  and output diagnostics in English, Danish, and Spanish.
- Added deterministic differential, property, and injected-fault coverage for `rg`; added a Linux
  ThreadSanitizer gate and removed a worker-context initialization race found by it.
- Added a proved SPARK queue-state model for bounded `rg` worker scheduling and documented requirement-to-test
  traceability for regex, ignore, input, rendering, localization, concurrency, and robustness behavior.
- Optimized `rg` search throughput with chunked raw-record ingestion, reusable required-literal prefilters,
  capture-free selection probes, colour-aware rendering, a 12-worker automatic ceiling, and filesystem traversal
  fast paths that avoid ignore, glob, and cycle-identity work when those policies are disabled. On the controlled
  145 MB, 17,460-file review corpus, single-threaded literal-miss time fell from 1.30 s to 0.28 s and ordinary fixed
  output from 1.51 s to 0.76 s while retaining bounded-resource behavior. The same review measured ripgrep 14.1.0
  at 0.17 s and 0.26 s respectively, identifying task-runtime synchronization as the next performance target.
- Added a pure-Ada Boyer-Moore-Horspool required-literal scanner, direct raw-buffer prefiltering without a 64 KiB
  copy, retained first-chunk handoff into decoding, direct fixed-literal match cursors, and nonblocking aggregation
  for empty parallel results. Long and short no-match searches now avoid line decoding and heavyweight search-state
  elaboration, while output-producing files preserve deterministic ordering.
- Added portable CPU-dispatched SIMD candidate scanning through the standard C runtime `memchr`, with rare-byte
  anchors, full Ada match verification, and the Boyer-Moore-Horspool path retained for small inputs. The Linux review
  host selected AVX-512 EVEX scanning; a controlled A/B reduced the short-literal miss median from 0.38 s to 0.28 s,
  while the final long-literal median remained 0.28 s and byte-for-byte sorted output matched ripgrep 14.1.0.
- Batched parallel work acquisition eight files at a time, made cancellation atomic, aggregated empty completions,
  and replaced worker-blocking ordered emission with a nonblocking, 64 MiB-bounded completion window. On the same
  corpus, protected-entry CPU time fell from 38.9% to 2.5%, automatic-thread literal-miss time fell from 0.46 s to
  0.09 s, and output search fell from 1.10 s to 0.22 s; ripgrep 14.1.0 measured 0.03 s and 0.05 s. Both searches
  produced the same 57,420 lines and 6,770,040 bytes, with byte-identical sorted output.
- Added CPU-dispatched `memchr` record-boundary and NUL scans and `memcpy` raw-record transfer, retained reusable
  line buffers, removed duplicate parallel path storage, skipped disabled trace construction, and enabled
  platform-specific dead-code collection (`--gc-sections` on GNU-family linkers and `-dead_strip` on macOS). The
  latter reduced live executable code from 29.9 MiB to 17.5 MiB while retaining symbolic debug information.
- Fixed a required-literal adapter bug that incorrectly began regex evaluation at an interior literal (for example,
  `[Pp]rocedure`), and added coverage for literals crossing the 64 KiB raw-input boundary.
- Reused the recursive walk's already-known parent ignore decision and deferred structured rule provenance to
  `--debug`/`--trace`, avoiding repeated parent-component glob evaluation for every directory entry. On the source
  tree no-match benchmark this cut executed instructions from 804 million to 415 million and elapsed time from
  0.083 s to 0.056 s while keeping the complete provenance path for diagnostics.
- Removed static-library build directories from the `rg` executable run path and suppressed Alire's build-only
  `LD_RUN_PATH` on Linux. Startup no longer performs 144 unsuccessful loader path operations; traced loader syscall
  time fell from 2.9 ms to 1.2 ms without changing the executable's two system-library dependencies.
- Bounded ordered parallel completion metadata to a 1,024-file circular window with queue backpressure. Searches
  exposing hundreds of thousands of generated files through `--no-ignore` no longer overflow the main task stack,
  and the 220,000-file stress tree now produces the same result set as ripgrep with stable memory use across runs.
- Avoided rebuilding the immutable ignore snapshot in directories that add no rules, rejected missing ignore-source
  candidates before `Version.Ignore` canonicalization, and consolidated first-buffer NUL detection onto the
  CPU-dispatched `memchr` path. On the repository literal-miss benchmark this reduced executed instructions from
  418 million to 320 million and task CPU time from 52.9 ms to 37.4 ms; failed `readlink` probes fell from 5,050 to
  46. Ripgrep 15.2.0 measured 94 million instructions and 24.4 ms of task CPU on the same seven-run comparison.
- Corrected the required-literal anchor ranking so decimal digits are not assumed rarer than letters in source and
  generated data, and changed plausible-candidate verification from a range-checked byte loop to the C runtime's
  SIMD-dispatched `memcmp` after an inline first-byte rejection. On a 5.6 GB logical no-match profile corpus this
  reduced executed instructions from 19.6 billion to 9.24 billion and branches from 5.48 billion to 2.27 billion;
  ripgrep 15.2.0 measured 6.87 billion instructions and 1.36 billion branches on the same corpus.
- Added `Version.Ignore.Is_Empty` and bypassed path normalization and matching when an immutable ignore snapshot has
  no patterns. On a replicated rule-free source corpus this reduced task CPU from 758 ms to 612 ms and instructions
  from 4.63 billion to 2.72 billion; ripgrep 15.2.0 measured 663 ms and 3.44 billion instructions on the same corpus.
- Captured `Version.Ignore` path-normalization and host case-folding policy in each immutable snapshot, removing
  repeated environment probes from every rule evaluation. On a replicated source corpus with a nonmatching ignore
  rule this reduced instructions from 7.12 billion to 5.39 billion and branches from 1.86 billion to 1.33 billion;
  under the same loaded run Ada rg used 1.25 times ripgrep 15.2.0's task CPU, down from about 1.44 times.
- Made basename directory-rule matching linear in path depth, cached whether parsed ignore patterns are literals,
  removed redundant `.git` path checks, and normalized already-canonical traversal paths without allocating a
  component vector. On the 59,393-file ignore-heavy corpus, single-thread no-match search fell from 0.85 s and
  3.29 billion instructions to 0.71 s and 1.94 billion instructions; ripgrep 15.2.0 measured 0.68 s and 1.75 billion.
- Partitioned unsorted, non-symlink-following discovery across worker-local hierarchical ignore policies and merged
  selected paths through one 64 MiB-bounded protected sink, while sorted and link-following walks retain their
  ancestry-preserving sequential path. A cached file-time sentinel also avoids timezone conversion for every
  discovered entry. On the same 59,393-file corpus, automatic-thread elapsed time fell from 0.30 s to 0.21 s and
  instructions from 2.46 billion to 2.13 billion; ripgrep 15.2.0 measured 0.12 s and 1.76 billion instructions.
- Overlapped discovery and search for partitioned roots through a 64 MiB-bounded work-stealing queue: directory walkers
  enqueue selected files, idle workers search them, and a full queue falls back to inline search. Complete file output
  passes through one protected serializer, while single-subtree roots retain the ordered two-phase path. On a
  36,001-file, 2.0 GiB no-match corpus this reduced default elapsed time from 0.15-0.16 s to 0.10-0.11 s and
  instructions from 4.69 billion to 4.35 billion; ripgrep 15.2.0 measured 0.07-0.08 s and 2.07 billion instructions. An
  adversarial root
  with one large and eleven tiny subtrees now completes in 0.03 s, versus 0.08-0.09 s with subtree-affine workers and
  0.04 s through the retained two-phase fallback.
- Added a platform-isolated native substring adapter: Linux combines a CPU-dispatched SIMD `memchr` rarity gate with
  libc's bounded multi-byte search, while other hosts retain the portable `memchr`/`memcmp` candidate scanner. On a
  512 MiB candidate-heavy literal miss, executed instructions fell from 1.06 billion to 425 million, versus ripgrep
  15.2.0's 362 million. The 36,001-file, 2.0 GiB corpus fell from 4.35 billion to 3.32 billion instructions and retained
  its 0.10 s warm elapsed time; ripgrep measured 2.09 billion instructions and 0.07-0.08 s. Added dense false-candidate,
  anchor-position, portable-build, and 64 KiB boundary coverage for the optimized scanner.
- Batched unsorted `--files` pathname output into bounded 64 KiB writes while preserving streaming, styling, NUL
  terminators, and broken-output propagation. On the existing generated 100,000-file fixture tree, discarded-output
  elapsed time fell from 0.33 s to 0.21 s, system CPU from 0.14 s to 0.06 s, and instructions from 2.48 billion to
  2.14 billion; ripgrep 15.2.0 measured 0.056 s and 1.10 billion instructions with parallel directory discovery.
- Matched ripgrep's repository-metadata traversal controls: `.git` remains filtered with ordinary `--hidden`, but is
  included by `--no-ignore-vcs`, `-uu`, or an explicit `.git` root. The unrestricted 220,803-file fixture listing now
  selects the same number of paths as ripgrep instead of unconditionally omitting 388 metadata files.
- Added a persistent four-worker, bounded directory queue for unsorted no-ignore `--files` traversal, an empty
  file-type-policy fast path, and lazy physical-path construction. The unrestricted 220,803-file listing now takes
  0.068 s and 1.18 billion instructions, versus ripgrep 15.2.0 at 0.060 s and 1.12 billion instructions, with identical
  sorted output. Ignore-aware listing also avoids constructing unused physical file names, but still takes 0.030 s
  and 196 million instructions versus ripgrep's 0.0066 s and 45 million instructions.
- Added sound SIMD-backed prefilter sets for mandatory leading literal alternatives, while rejecting optional or
  top-level-alternative cases that cannot prove a match candidate. A representative
  `(procedure|function) [A-Z]` file-list search fell from 0.243 s and 7.59 billion instructions to 0.032 s and
  442 million instructions; ripgrep 15.2.0 measured 0.010 s and 116 million instructions with identical results.
- Removed `rg`'s accidental elaboration of the complete common, version-control, HTTP, and SSH stacks by adding
  source-level dependency views that bind only the shared units in its semantic closure. `Version.Ignore` now reads
  conditional branch state through a focused loose-ref/reftable adapter instead of the complete refs/fetch stack.
- Made immediate command termination an explicit `Run_Command` opt-in for `rg` after worker and output completion,
  avoiding GNAT's fixed 10 ms task-runtime finalization sleep without changing existing command wrappers. Startup
  fell from about 15 ms to 2.25 ms, versus ripgrep 15.2.0 at 1.46 ms on the final release-profile review.
- Added conservative mandatory-literal rejection to `Version.Ignore`, lowered the automatic worker ceiling from 12
  to 8 after loaded comparisons, and added ordinary long aliases and inverse toggles. On this repository, `--files`
  takes 14.4 ms versus ripgrep's 6.8 ms while using 13.1 ms versus 16.8 ms task CPU; fixed and representative regex
  file-result searches take 16.2/17.0 ms versus 10.2/11.2 ms. Sorted result sets are byte-identical.
- Preclassified the common gitignore component forms (`name`, `/name/`, `**/name`, `*.suffix`, and `prefix*`) in
  `Version.Ignore`, bypassing allocation and recursive glob matching while retaining scoped, negated, directory-only,
  and case-insensitive semantics. Boolean traversal queries skip provenance records and normalized POSIX paths skip
  redundant normalization; fast rules do not materialize their unused general-matcher literal. Cheap fixed-string
  file-result probes use four automatic workers, avoiding task overhead while explicit `-j` remains authoritative.
  On this repository, release-profile `rg --files` fell from 101.3 million to 64.1 million executed instructions,
  13.1 ms to 9.1 ms task CPU, and 14.4 ms to 10.4 ms elapsed time. `rg -F -l procedure .` fell from 177.3 million to
  144.2 million instructions and from 16.2 ms to 12.3 ms. Sorted outputs remain byte-identical to ripgrep 15.2.0.
- Reused each directory listing to discover `.gitignore`, `.ignore`, and `.rgignore`, removing three missing-file
  metadata queries per directory. Immutable ignore snapshots now traverse a contiguous, shared rule array without a
  controlled vector reference per attempted rule. On this repository, `rg --files` fell again to 54.5 million
  instructions and 8.34 ms, versus ripgrep 15.2.0 at 57.1 million and 7.77 ms; task CPU is 7.13 ms versus 16.59 ms.
  `rg -F -l procedure .` fell to 135.3 million instructions. Sorted outputs remain byte-identical.
- Used the recursive walker's already-known parent ignore decision instead of rematching every ancestor component for
  every rule. `rg --files` on this repository fell again from 54.5 million to 33.6 million instructions and from
  8.34 ms to 7.01 ms, versus ripgrep 15.2.0 at 57.1 million instructions and 7.63 ms in the paired release-profile
  run. Fixed-string file listing now executes about the same instruction count as ripgrep. Deterministic regexp
  prefixes use the native SIMD search to position `regexp` starts; expression-sized closure worklists avoid clearing
  the engine's 2,048-state ceiling per input byte. Active-state lists skip inactive NFA slots, UTF-8 input is decoded
  once per position, simple range-union classes bypass the postfix evaluator, and fixed prefix/literal caches remove
  hot-path string allocation. The representative regex search fell from 17.3 ms and 519 million instructions to
  12.5 ms and 200 million before the next matching specialization. Deterministic prefix-plus-terminal-repeat
  expressions now confirm file-result matches in the raw prefilter scan, including UTF-8 matches split across 64 KiB
  input chunks, without reopening and decoding the file line by line. Their safety classification is cached at
  compilation and excludes patterns that could cross the selected record terminator. The same search now executes
  135 million instructions automatically and 91 million with one worker, versus ripgrep at 107-108 million; paired
  elapsed time was 12.2 ms versus 11.0 ms before scheduler tuning. Automatic traversal now uses one directory producer
  feeding six search workers, avoiding duplicated parallel ignore evaluation while retaining discovery/search overlap;
  file-result output is emitted in bounded per-worker batches instead of entering the protected sink for every file.
  The paired regex result-list benchmark now takes 11.0 ms and 106.8 million instructions versus ripgrep's 10.6 ms
  and 107.3 million. Fixed search takes 10.9 ms and 90.7 million instructions versus 10.4 ms and 105.9 million;
  `--files` takes 7.36 ms and 33.7 million versus 7.24 ms and 48.8 million. Explicit `-j` remains authoritative, and
  all three sorted benchmark outputs remain byte-identical. Building the standalone latency-sensitive closure at
  `-O3` with cross-unit inlining reduces the final paired times to 10.53 ms versus 10.33 ms for regex results,
  10.07 ms versus 10.34 ms for fixed results, and 7.14 ms versus 6.89 ms for `--files`; Ada executes fewer instructions
  in the fixed and file-list cases and essentially the same number in the representative regex case.
- Extended mandatory-literal prefilter sets to unwrapped top-level alternatives and made exact alternatives directly
  provable in file-result mode. `rg -l 'TODO|FIXME' .` fell from 173 ms and 13.4 billion instructions to 11.35 ms and
  120 million instructions, versus ripgrep 15.2.0 at 9.54 ms and 91 million. Anchored searches stop after their only
  valid start position and deterministic anchored-star expressions use a direct executor, reducing
  `^[[:space:]]*procedure` from 82 ms and 4.46 billion instructions to 15.35 ms and 508 million. Raw file-result
  probes now use the mandatory anchored suffix to prove matches without record decoding, reducing the same search
  again to 163 million instructions. Immutable compiled expressions cache deterministic graph classifications,
  bringing it to about 148 million without per-candidate graph walks. Identical terminal bounded repeats use a direct
  ASCII-range path and eight-byte miss blocks; their raw exact probe retains enough UTF-8 boundary overlap and rejects
  record terminators. `[0-9]{3,}` fell from 59.7 ms and 4.78 billion instructions to about 10 ms and 261 million, versus
  ripgrep at 9.61 ms and 98.5 million in the unloaded paired run. Sorted output for all three
  cases is byte-identical to ripgrep. The representative regex result-list search remains at parity: 10.85 ms and
  108.7 million instructions versus ripgrep's 11.32 ms and 111.8 million in the final paired run.
- Added an exact SSE2 executor for case-sensitive ASCII terminal ranges in `regexp`, selected only on x86-64 with a
  portable scalar body elsewhere. `rg` also uses the same immutable regexp classification for raw chunk proofs. On a
  127 MB generated-text workload, `[0-9]{3,}` fell from 0.76 s without the executor to 0.25 s, while sorted repository
  output remained byte-identical to ripgrep 15.2.0. Standard ripgrep still completes that output-heavy workload in
  about 0.033 s, leaving line ingestion and result rendering as the dominant remaining gap.
- Added a bounded raw-chunk record counter for regex shapes proven safe by `regexp`, with correct matches across input
  chunks, final unterminated records, and fallback to complete binary handling on NUL input. Reusable raw line storage
  also removes the per-record unbounded-string copy on the general path. On the same 127 MB workload, `-c
  '[0-9]{3,}'` fell from about 2.80 billion to 315 million instructions and 35.9 ms task CPU, versus ripgrep 15.2.0 at
  225 million instructions and 33.7 ms. A matching-line raw path batches output in fixed storage and preserves
  explicit-file and recursive binary policies in one pass by deferring at most 64 MiB until SIMD NUL classification
  is complete. A 256 KiB input window and zero-copy access to deferred batches reduce callback and string-copy costs.
  Normal output fell from 2.69 billion instructions and 206 ms task CPU to 368 million and 54 ms, versus ripgrep at
  233 million and 34 ms, while remaining byte-identical.
- Added runtime-gated AVX2 terminal-range matching in `regexp`, isolated from the baseline x86-64 executor so older
  processors retain SSE2 safely. On the 127 MB `[0-9]{3,}` workload, normal output fell again to 286 million
  instructions and 39.1 ms task CPU, versus ripgrep 15.2.0 at 233 million and 34.2 ms. Count mode fell to 228 million
  instructions and 21.7 ms, faster than the paired standard-ripgrep run, with identical counts and output bytes.
- Extended that AVX2 path to `[0-9]+` and `[0-9]{2,}`, cached the immutable CPU capability at regexp compilation,
  replaced candidate-byte rescans with mask arithmetic, added unaligned vector loads, and cached the exact terminal
  range in the compiled expression. Raw record extraction now uses native reverse-byte search instead of scalar
  backward line scans. Separate minimum-one, minimum-two, and minimum-three AVX2 loops remove mode branches from each
  vector block. On the same 127 MB workload, `[0-9]+` dropped from 1.60 billion instructions and 195 ms task CPU to
  659 million and 73 ms; the local standard ripgrep 14.1.0 used 720 million and 64 ms in the paired run.
  `[0-9]{3,}` measured 240 million instructions and 38 ms versus 230 million and 29 ms. Both result streams were
  byte-identical to standard ripgrep.
- Added a bounded, cancellable NUL preflight for the raw matching-line path. Text files now stream selected output
  directly instead of copying it through deferred 64 KiB batches, while binary files retain the existing suppression
  and `--binary` fallback behavior. On the 127 MB workload, default `[0-9]+` fell from 73 ms and 659 million
  instructions to 59 ms and 596 million, versus standard ripgrep at 68 ms and 720 million. `[0-9]{3,}` used
  37 ms and 207 million instructions versus standard ripgrep at 29 ms and 230 million. Output remained byte-identical.
- Added a 64-byte AVX2 rejection probe for minimum-three decimal runs. On the same 127 MB workload,
  `[0-9]{3,}` fell again to 35.3 ms elapsed and 188 million instructions, versus standard ripgrep at 30.7 ms and
  230 million instructions. `[0-9]+` remains faster at 61.0 ms and 596 million instructions versus 70.1 ms and
  720 million. Both output streams and binary-file behavior are byte-identical.
- Added a bounded mapped-file fast path for raw matching-line searches, with cancellable 256 KiB NUL classification
  and the existing streaming reader as the automatic fallback. Binary classification and matching now reuse the same
  mapped pages instead of copying the file through two reads. On the 127 MB workload, `[0-9]{3,}` fell to 23.9 ms and
  199 million instructions versus standard ripgrep at 32.1 ms and 230 million; `[0-9]+` fell to 48.7 ms and 606
  million instructions versus 70.1 ms and 720 million. Text and binary outputs remain byte-identical.
- Added bounded vectored output to command stream contexts. Linux writes up to 512 immutable mapped slices per
  `writev` call; portable and capturing contexts retain ordered fallback writes, and worker contexts retain owned
  output. This removes the final 64 KiB result-copy stage: `[0-9]{3,}` fell from 23.9 ms to 22.3 ms and `[0-9]+`
  from 48.7 ms to 46.7 ms on the 127 MB workload. Output remains byte-identical and broken pipes still report status 2.
- Parallelized mapped NUL classification for files of at least 32 MiB across up to four native Ada tasks, while
  retaining the sequential cancellable scan for smaller inputs. The 127 MB `[0-9]{3,}` workload fell from 22.3 ms to
  19.4 ms elapsed, and `[0-9]+` fell from 46.7 ms to 45.3 ms. A 32 MiB regression fixture verifies exact NUL offsets
  across worker ranges; all output remains byte-identical.
- Coalesced adjacent mapped result records before vectored output and reused their source terminators, reducing dense
  result-list overhead without copying. On the same workload, `[0-9]+` fell from 45.3 ms to 42.5 ms and 565 million
  instructions; `[0-9]{3,}` remained at 19.2 ms and 198 million instructions. Output remains byte-identical.
- Corrected raw matching-line output for a selected unterminated final record, preserved source compatibility for
  custom command stream contexts through a class-wide vectored-output fallback, avoided redundant first-directory
  ignore snapshots, made the AUnit build exercise the production x86-64 SIMD implementation, and rejected non-empty
  null output slices before either the native or portable vectored-output backend can dereference them.
