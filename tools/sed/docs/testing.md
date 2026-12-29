# Testing

## Current coverage

The maintained build and release driver is the root `posix_tools_tests`
executable. There is no standalone sed test crate in this repository.

- `check` builds sed with every other maintained crate, validates metadata and
  formatting, and runs the root AUnit suite. Sed has no AUnit selector in that
  suite.
- Metadata checks validate the sed command inventory, package entries, generated
  manual, and message catalog defaults and locale key sets.
- `release-check` and `release` additionally run the built sed executable for
  help, version, and internal identity checks. Catalog regression checks verify
  English fallback when the catalog is missing and Danish diagnostics when the
  executable and catalog are found through `PATH` in an installation layout.

The executable checks live in `tests/src/integration_smoke.adb` and
`tests/src/integration_smoke-catalogs.adb` at the repository root. They do not
provide the former standalone suite's sed-language, failure-injection, or
example-script coverage. Tests in sibling `sedlib` and `regexp` checkouts are
separate dependency tests; the root build does not invoke sedlib's suite.

## Running

Follow the [development guide](../../../docs/development.md) to prepare sibling
dependencies and bootstrap the root tests driver. Then run from the repository
root:

```sh
tests/bin/posix_tools_tests check
tests/bin/posix_tools_tests release-check
```

See the [project testing guide](../../../docs/testing.md) for tool requirements,
step order, and the available root AUnit selectors. `test --suite sed` is
rejected because sed is not registered in that suite.

## Historical test identifiers

The original standalone sed suite used `Sed_Test_Suite.Command_Line`,
`Scripts`, `Conformance`, `Robustness`, `Process`, and `Properties`. Its case
identifiers, such as `CLI-VALID-*`, `SUB-*`, and `GAP-*`, remain in the
[conformance document](posix-conformance.md) as historical implementation
provenance. Those cases and their in-memory failure-injection fixtures are not
packaged here, and the identifiers do not name tests run by current gates.

New coverage must reference maintained test sources and be connected to the
root tooling or a maintained test crate before it is described as automated
release coverage.
