# Agent instructions

Use Ada 2022 for automation, including builds, tests, fixture generators,
benchmarks, release checks and CI helpers. Do not create, generate, restore
or run scripts. This includes temporary wrappers and inline interpreter
commands. Use the existing compiled tools and pass arguments directly.
If a tool is missing, implement it in Ada and document how to build and
test it. Keep test inputs as data and use compiled helpers for executable
fixtures. Keep script syntax samples confined to parser input.

## Test fixtures

Build the full test project to include `process_group_helper`. The POSIX
tests use it for raw output, signals, child cleanup, exit statuses and
executable lookup. Run the `basic`, `file` and `xargs` suites separately.
