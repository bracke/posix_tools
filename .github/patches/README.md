# Dependency backports

CI applies these source patches to the immutable dependency revisions in
`../workflows/ci.yml` before building. This makes the required APIs available
without relying on unpublished changes in sibling working trees. The hostkit and regexp patches
include upstream test coverage, which runs on every CI platform. The rg ignore
tests exercise the versionlib backport.

- `hostkit-observe-exit.patch` adds non-reaping child exit observation to hostkit
  `2fb21889d8518e7a609f1b5b61c95a5e7fb68d48`, including POSIX, Windows, and
  unsupported-host implementations.
- `regexp-search-policy.patch` adds compiled-expression storage measurements,
  conservative record independence (including both CRLF bytes), an optional
  record-scope proof for empty-match printing, bounded match-start searches,
  byte-consumption queries for delimiter-aware counting, and an expression-local LF/CRLF anchor
  policy to regexp `ceddf372bfa8c95f3d24f5afa703f90758860113`. The default
  native anchor policy and the public `Match_Options` record remain unchanged.

- `versionlib-ignore-sources.patch` exposes independent global and repository
  exclude-source loading on versionlib
  `660615bba616778a49df8c8ee6256e47026bf140`, preserving the existing combined
  loading API.

The published `project_tools` and `zlib` pins also supply the token inspection
and compressed-input APIs already used by this project.

For a clean local checkout, apply each patch with `git -C ../<dependency> apply
<absolute-patch-path>`. Use `--check` first. A dependency checkout that already
contains these changes needs no patch. Keep unrelated sibling edits intact.

When the APIs are published upstream, update the immutable revisions and remove
the corresponding patch and application step together.
