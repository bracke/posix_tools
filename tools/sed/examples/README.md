# Examples

Small POSIX sed scripts, each usable directly:

```sh
sed -f examples/double-space.sed FILE
```

| Script | Does |
| --- | --- |
| `double-space.sed` | Puts a blank line after every line |
| `reverse-lines.sed` | Reverses line order, as `tac` does |
| `squeeze-blank.sed` | Collapses runs of blank lines into one |
| `strip-trailing-blanks.sed` | Removes trailing spaces |

Every one is POSIX: no GNU extension, and no construct this program rejects.

The former standalone suite exercised these scripts under `EXAMPLE-001`.
That test and its input/expected-output fixtures are not included here, and
the root release gate does not run the example scripts. Run them manually
with the built `tools/sed/bin/sed` when changing them; see the
[testing guide](../docs/testing.md) for current automated coverage.
