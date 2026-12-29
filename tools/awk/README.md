# awk

`awk` is an Ada command-line AWK implementation built on `awklib`. Its command-line workflow follows traditional POSIX `awk`; supported language and runtime behavior is limited to the resolved `awklib` version.

The program does not claim complete POSIX conformance.

## Usage

```sh
awk '{ print }' file.txt
awk -F, '{ print $2 }' data.csv
awk -v limit=10 '$1 > limit { print $0 }' input.txt
awk -f program.awk input.txt
awk -f begin.awk -f rules.awk input1.txt input2.txt
```

If no input file is supplied, standard input is used:

```sh
printf 'one two\n' | awk '{ print $2 }'
```

Use `-` as an explicit standard-input operand, and use `--` before filenames
beginning with `-`:

```sh
awk '{ print FILENAME ":" $0 }' -- -data.txt
```

Operands after the program are named input files, `-`, or runtime assignments
whose name matches `[A-Za-z_][A-Za-z0-9_]*`. Runtime assignments apply at their
operand positions after `BEGIN`, before the next input, or before `END` for
trailing assignments; see the compatibility guide.

`--help` and `--version` do not initialize the interpreter. CLI-owned help and
diagnostics use localized message catalogs and may be styled according to
`--color=auto|always|never`. In auto mode, styling follows `terminal_styles`,
including `NO_COLOR` and stdout terminal detection. AWK program output is never
localized or styled.

On Windows command prompts, quoting differs by shell. For example:

```cmd
awk "{ print $1 }" input.txt
awk -F, "{ print $2 }" data.csv
```

Build and validate through the root project's Alire workflow. From the
repository root, after preparing the sibling dependencies described in the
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
coverage for AWK, along with the project release gates. This repository does
not include the former standalone `awk_tests_main` or `awk_workflows` programs.
See the [testing guide](../../docs/testing.md) for coverage and prerequisites,
and the [dependency backport guide](../../.github/patches/README.md) for the
required sibling revisions and patches.

Limitations are documented in [docs/compatibility.md](docs/compatibility.md).
The project is MIT licensed.
