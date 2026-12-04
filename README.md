# posix_tools

`posix_tools` is an Ada 2022 repository containing basic POSIX-style command-line utilities.

V1 inventory:

- `arch`
- `awk`
- `basename`
- `cat`
- `chgrp`
- `chmod`
- `chown`
- `cksum`
- `cmp`
- `comm`
- `cp`
- `cut`
- `date`
- `dd`
- `df`
- `dirname`
- `du`
- `echo`
- `env`
- `expand`
- `explore`
- `expr`
- `false`
- `file`
- `find`
- `fold`
- `getconf`
- `groups`
- `grep`
- `head`
- `hostname`
- `id`
- `kill`
- `link`
- `ln`
- `locale`
- `logname`
- `ls`
- `mkdir`
- `mkfifo`
- `mv`
- `nice`
- `nl`
- `nohup`
- `od`
- `paste`
- `pathchk`
- `printenv`
- `printf`
- `pwd`
- `readlink`
- `realpath`
- `rg` (non-POSIX extension; bounded parallel search with hierarchical ignore and binary-input policies)
- `rm`
- `rmdir`
- `seq`
- `sed`
- `sha256sum`
- `sleep`
- `split`
- `stat`
- `sort`
- `tail`
- `tee`
- `test`
- `timeout`
- `touch`
- `tr`
- `true`
- `tty`
- `unexpand`
- `uname`
- `unlink`
- `uniq`
- `wc`
- `which`
- `whoami`
- `xargs`
- `yes`
- `posix-tools`

The normative baseline is The Open Group Base Specifications, Issue 8, IEEE Std 1003.1-2024.
The root `posix-tools` executable is a project management command and is not part of POSIX conformance claims.
`explore` is a visual file manager for bracke-terminal; it is a project extension and is likewise not part of
POSIX conformance claims.

Command references live in `docs/commands/`. Development and release checks are
driven by the Ada executable `posix_tools_tests`, including metadata validation
through `project_tools`.

Fresh sibling checkouts must use the revisions and
[dependency backports](.github/patches/README.md) recorded by CI.
