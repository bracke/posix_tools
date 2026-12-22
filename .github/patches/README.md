# Dependency backports

CI applies these source patches to the immutable dependency revisions in
`../workflows/ci.yml` before building. This makes the required APIs available
without relying on unpublished changes in sibling working trees. The rg
ignore tests exercise the versionlib backport. hostkit's non-reaping exit
observation and regexp's search policy, once backported here too, are now
published and pinned directly.

- `versionlib-ignore-sources.patch` exposes independent global and repository
  exclude-source loading on versionlib
  `fe847bb71561c8d43c8e5825d1b19ce4b571e3b7`, preserving the existing combined
  loading API.

The published `project_tools` and `zlib` pins also supply the token inspection
and compressed-input APIs already used by this project.

For a clean local checkout, apply each patch with `git -C ../<dependency> apply
<absolute-patch-path>`. Use `--check` first. A dependency checkout that already
contains these changes needs no patch. Keep unrelated sibling edits intact.

When the APIs are published upstream, update the immutable revisions and remove
the corresponding patch and application step together.
