# Encoding source inputs

These are the unmodified WHATWG Encoding Standard inputs at revision
`1d519bf8e5555cef64cf3a712485f41cd1a6a990`, the revision recommended by
`encoding_rs` 0.8.35's data generator. They reproduce the decoding tables and
228 labels used by this command's pinned ripgrep compatibility reference.

- [indexes.json](https://raw.githubusercontent.com/whatwg/encoding/1d519bf8e5555cef64cf3a712485f41cd1a6a990/indexes.json):
  SHA-256 `b7c8961095f0b4cae8f4a16a5011e7c84047a60c1277e28ee8df9e56074ee509`.
- [encodings.json](https://raw.githubusercontent.com/whatwg/encoding/1d519bf8e5555cef64cf3a712485f41cd1a6a990/encodings.json):
  SHA-256 `078212b3697f60b81225b6671bd9da2604497abff0aa8e96e4d46605c02ac9e7`.

The upstream data license is retained in `LICENSE-WHATWG`.

Run `tests/bin/posix_tools_tests generate-encoding-data` from the repository
root to regenerate the private `Encodings.Data` package in `tools/rg/generated`.
The Ada generator is `tests/src/encoding_data_generator.adb`; it uses
`project_tools` for JSON extraction and file access, verifies both input digests,
and checks that all 34 tables and 228 labels were covered. Generation needs no
network connection. Decoder algorithms and label normalization remain in
`tools/rg/src/library/posix_tools-commands-rg-encodings.adb`.

Every metadata check independently regenerates the expected text in memory and
rejects changed or missing outputs. To update the upstream version, replace
both source inputs deliberately, update their revision and pinned digests,
regenerate the Ada data, and run the encoding and differential tests. Keep the
source inputs, generator, and generated outputs in the same commit.
