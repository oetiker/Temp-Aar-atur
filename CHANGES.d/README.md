# Changelog fragments

Each pull request adds its changelog entry as a file in `new/`, `changed/` or
`fixed/`. The release pull request moves the entries into `CHANGES.md`, under
`### New`, `### Changed` and `### Fixed`, and deletes the files.

A file holds one or more entries. An entry is a line that starts with `- `,
followed by lines indented by two spaces. A heading or any other text is
refused.

Every entry is written in English and carries exactly one German and one
French translation, as sub-bullets:

```markdown
- Charts load faster when zooming out to a year.
  - de: Diagramme laden beim Herauszoomen auf ein Jahr schneller.
  - fr: Les graphiques se chargent plus vite en vue annuelle.
```

The release turns the entries into the "What's new" text of Google Play and
the App Store, one per language. Write for app users, not developers. Google
Play allows 500 characters per language for all entries of a release
together. CI refuses a fragment without both translations, and notes over the
limit, with:

```sh
dart run tool/release/whatsnew.dart --check CHANGES.d
```

A file name is the UTC time to the minute, 4 random hex characters and a
topic, for example `new/20261126-0921-a3f9-time-band.md`. These commands print
the first two parts:

```sh
date -u +%Y%m%d-%H%M
openssl rand -hex 2
```

Within a section, the entries are released in the order of the file names,
so the oldest file comes first.

If a pull request edits a fragment that a release has deleted in the meantime,
the rebase stops on a modify/delete conflict. Drop the file with `git rm`, since
keeping it releases the entry twice.
