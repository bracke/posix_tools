# Localization

CLI-authored user-facing text is rendered through `messages` using keys under `awk.`. English and Danish shard catalogs are included. The combined catalog also includes translations for the supported European state-language locale set.

The root metadata gate checks the combined catalog against
`Awk_CLI.Localization.Defaults`: default-locale text must match the embedded
fallbacks, locale key sets must be complete, and duplicate or unexpected keys
are rejected. This check is implemented by
`tests/src/metadata_checks-catalog_defaults.adb` in the repository root.

Release validation also copies the executable into a layout without its
catalog and invokes an invalid option with a Danish locale requested. The
check requires the English fallback diagnostic and hint, status 2, and no raw
message keys. It lives in `tests/src/integration_smoke-catalogs.adb`.

The former standalone AWK localization suite and workflow are not included
here. The root gates do not render every AWK message in every locale, validate
the shard catalogs separately, or run the former translation-consistency
checks. Review translations for matching placeholders, correct AWK tokens,
and ICU quoting when editing them. Current automated coverage and invocation
are documented in the [project testing guide](../../../docs/testing.md).

Locales outside the supported European state-language locale set fall back
through the `messages` runtime to the catalog default locale. Messages are
looked up through `Posix_Tools.Localization`; when the catalog cannot be read,
or lacks a message, the message is rendered from its English text in
`Awk_CLI.Localization.Defaults`, which the metadata checks hold equal to the
catalog's `en.` lines, so a message key is never shown. A key that is not a
message of the catalog at all renders the
`awk.internal.localization_failed` message naming it.

Locale never changes AWK source, input, output, numeric conversion, filenames, variable names, variable values, or regular-expression semantics.
