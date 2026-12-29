# sed

A POSIX-oriented command-line stream editor written in Ada 2022.

The executable owns invocation parsing, script provenance, the logical input
stream, standard and named output, localized diagnostics and process status.
It contains no sed language of its own: [`sedlib`](../../../sedlib) is the sole
sed parser and execution engine, and `regexp` is the sole regular-expression
engine. If a required behaviour is missing there, it is fixed there.

## Status

The executable shares the coordinated `posix_tools` version, currently
`0.1.0`. Its engine version is reported separately as `sedlib 0.1.0-dev`.
The POSIX command set, address forms, substitution, and basic regular
expressions are implemented, with no recorded open conformance gaps. See
[docs/posix-conformance.md](docs/posix-conformance.md) for the feature
classification and historical test references, and
[docs/testing.md](docs/testing.md) for current automated coverage.

## Invocation

```
sed [-n] script [file...]
sed [-n] -e script [-e script]... [-f script_file]... [file...]
sed [-n] -f script_file [-e script]... [-f script_file]... [file...]
```

Options: `-n`, `-e`, `-f`, and the administrative `--help`, `--version`,
`--color=auto|always|never` and `--`. GNU extensions such as `-i`, `-E`, `-r`,
`-s`, `-u` and `-z` are not implemented and are rejected as unknown options
rather than silently accepted. See [docs/command-line.md](docs/command-line.md).

## Examples

```sh
sed 's/alpha/one/' input.txt        # substitute on every line
sed -n '/beta/p' input.txt          # print only matching lines
sed -e 's/a/A/' -e 's/b/B/' f       # several expressions, in order
sed -f rules.sed input.txt          # a script from a file
sed -n '$p' first.txt second.txt    # $ is the last line of both files
sed -- '-script'                    # a script that starts with a hyphen
```

All input operands form one logical stream: line numbers continue across
files, `$` matches only the final line of the whole stream, and execution
state never resets at a file boundary.

## Build requirements

* Alire 2.1 or later
* GNAT 15.2.1 (`gnat_native`)
* The `sedlib`, `regexp`, `terminal_styles`, `messages` and `i18n` crates,
  resolved through the local pins in `alire.toml`

Every build runs through Alire; there is no direct `gprbuild` workflow.

## Building, testing and verifying

Run from the repository root after preparing dependencies as described in the
[development guide](../../docs/development.md):

```sh
(
  cd tests
  alr toolchain --select --local gnat_native=15.2.1 gprbuild=26.0.1
  alr build --development
)
tests/bin/posix_tools_tests check
tests/bin/posix_tools_tests release-check
```

`check` builds every maintained crate and runs the root checks and AUnit suite.
`release-check` adds executable help, version, identity, and catalog-fallback
coverage for sed, along with the project release gates. There is no standalone
sed test crate in this repository. All release tooling is Ada and lives under
the root `tests` directory; see the [testing guide](../../docs/testing.md) for
the individual documentation, package, and proof commands and prerequisites.

## Localization and styling

Every user-facing string comes from the message catalogue at
`share/sed/messages/catalog.txt`, which ships as
`<prefix>/share/sed/messages/catalog.txt` and is resolved relative to the
executable. English and Danish are both maintained; the integrated metadata
checks compare the embedded default text with the catalog and require complete
locale key sets.

`--color` styles diagnostics only. Program data is never localized and never
styled, on any stream, under any colour mode.

## Known limitations

No conformance gaps are open. Bounds that exist -- pattern-space size, and the
recursion depth of a backreferenced match -- are set far beyond realistic use
and report a structured diagnostic rather than failing abruptly; see
[docs/posix-conformance.md](docs/posix-conformance.md).

## Documentation

| Document | Contents |
| --- | --- |
| [docs/command-line.md](docs/command-line.md) | Options, operands, streams, exit status |
| [docs/posix-conformance.md](docs/posix-conformance.md) | Feature-by-feature classification and gaps |
| [docs/input-output-model.md](docs/input-output-model.md) | Bytes, newlines, the logical stream |
| [docs/diagnostics-and-localization.md](docs/diagnostics-and-localization.md) | Diagnostic model, catalogue, escaping |
| [docs/testing.md](docs/testing.md) | Current checks and historical test identifiers |

## License

MIT. See [LICENSE](LICENSE).
