// Store "What's new" notes from the changelog.
//
// Every changelog entry is written in English and carries one German and one
// French translation as sub-bullets, which keeps it inside the changelog
// fragment rules of repo-infra (D40: `- ` entries, continuation lines
// indented by two spaces):
//
//   - Charts load faster when zooming out to a year.
//     - de: Diagramme laden beim Herauszoomen auf ein Jahr schneller.
//     - fr: Les graphiques se chargent plus vite en vue annuelle.
//
// Usage:
//   dart run tool/release/whatsnew.dart --check CHANGES.d
//       Validates every fragment and the store length limit of the notes the
//       fragments would produce together. Run by CI on every pull request.
//   dart run tool/release/whatsnew.dart --build CHANGES.md <version> <outdir>
//       Writes <outdir>/whatsnew-<lang>.txt for en, de and fr from the
//       `## <version>` section. Run by the release build.

import 'dart:io';

/// Google Play allows 500 characters of release notes per language; the App
/// Store allows 4000, so Play's limit is the one that binds.
const playNotesLimit = 500;

const languages = ['en', 'de', 'fr'];

/// The fragment section directories, in the order a release rolls them.
const fragmentSections = ['new', 'changed', 'fixed'];

class NotesEntry {
  const NotesEntry({required this.en, required this.de, required this.fr});

  final String en;
  final String de;
  final String fr;

  String text(String language) => switch (language) {
        'en' => en,
        'de' => de,
        'fr' => fr,
        _ => throw ArgumentError.value(language, 'language'),
      };
}

final _entryStart = RegExp(r'^- (.*)$');
final _translation = RegExp(r'^  - (de|fr): ?(.*)$');
final _otherSubBullet = RegExp(r'^  - ');
final _continuation = RegExp(r'^\s+(\S.*)$');

/// Reads the entries of a fragment body or of a rolled CHANGES.md section.
/// `#` heading lines and blank lines are skipped. Throws [FormatException]
/// naming the entry when a translation is missing or given twice, and on any
/// line that is neither an entry, a translation nor a continuation.
List<NotesEntry> parseEntries(String markdown) {
  final entries = <NotesEntry>[];
  List<String>? en;
  Map<String, List<String>>? translations;
  List<String>? current;

  void finish() {
    if (en == null) return;
    final english = en!.join(' ');
    for (final language in ['de', 'fr']) {
      if (!translations!.containsKey(language)) {
        throw FormatException(
            'the entry "$english" has no "$language:" translation');
      }
    }
    entries.add(NotesEntry(
      en: english,
      de: translations!['de']!.join(' '),
      fr: translations['fr']!.join(' '),
    ));
    en = null;
  }

  for (final line in markdown.split('\n')) {
    if (line.trim().isEmpty || line.startsWith('#')) continue;
    final start = _entryStart.firstMatch(line);
    if (start != null) {
      finish();
      en = [start.group(1)!.trim()];
      translations = {};
      current = en;
      continue;
    }
    if (en == null) {
      throw FormatException('text outside an entry: "$line"');
    }
    final translation = _translation.firstMatch(line);
    if (translation != null) {
      final language = translation.group(1)!;
      if (translations!.containsKey(language)) {
        throw FormatException(
            'the entry "${en!.join(' ')}" has two "$language:" translations');
      }
      current = translations[language] = [translation.group(2)!.trim()];
      continue;
    }
    if (_otherSubBullet.hasMatch(line)) {
      throw FormatException('the entry "${en!.join(' ')}" has a sub-bullet '
          'that is not a "de:" or "fr:" translation: "$line"');
    }
    final continuation = _continuation.firstMatch(line);
    if (continuation != null) {
      current!.add(continuation.group(1)!.trim());
      continue;
    }
    throw FormatException('text outside an entry: "$line"');
  }
  finish();
  return entries;
}

/// The body of the `## <version>` section of CHANGES.md, without its
/// heading. Throws [FormatException] when there is no such section.
String sectionFor(String changesMd, String version) {
  final heading = RegExp('^## ${RegExp.escape(version)}( - .*)?\$');
  final lines = changesMd.split('\n');
  final start = lines.indexWhere(heading.hasMatch);
  if (start < 0) {
    throw FormatException('CHANGES.md has no "## $version" section');
  }
  final body = <String>[];
  for (final line in lines.skip(start + 1)) {
    if (line.startsWith('## ')) break;
    body.add(line);
  }
  return body.join('\n');
}

/// One `• `-prefixed line per entry, in order, for each language.
Map<String, String> notesByLanguage(List<NotesEntry> entries) => {
      for (final language in languages)
        language: entries.map((e) => '• ${e.text(language)}').join('\n'),
    };

/// One message per language whose notes exceed [limit] characters.
List<String> limitErrors(Map<String, String> notes,
        {int limit = playNotesLimit}) =>
    [
      for (final MapEntry(key: language, value: text) in notes.entries)
        if (text.length > limit)
          'the "$language" notes are ${text.length} characters long; '
              'Google Play allows $limit',
    ];

/// Every fragment under [dir], in roll order: section, then file name.
List<File> fragmentFiles(Directory dir) => [
      for (final section in fragmentSections)
        ...() {
          final sectionDir = Directory('${dir.path}/$section');
          if (!sectionDir.existsSync()) return <File>[];
          return sectionDir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.md'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
        }(),
    ];

int _check(String dirPath) {
  final dir = Directory(dirPath);
  if (!dir.existsSync()) {
    stderr.writeln('$dirPath does not exist');
    return 1;
  }
  final entries = <NotesEntry>[];
  var failed = false;
  for (final file in fragmentFiles(dir)) {
    try {
      entries.addAll(parseEntries(file.readAsStringSync()));
    } on FormatException catch (e) {
      stderr.writeln('${file.path}: ${e.message}');
      failed = true;
    }
  }
  for (final error in limitErrors(notesByLanguage(entries))) {
    stderr.writeln('$dirPath: the next release would be refused: $error');
    failed = true;
  }
  if (!failed) {
    stdout.writeln('${entries.length} changelog entries, '
        'each with de and fr, within the store limits');
  }
  return failed ? 1 : 0;
}

int _build(String changesPath, String version, String outPath) {
  final List<NotesEntry> entries;
  try {
    entries =
        parseEntries(sectionFor(File(changesPath).readAsStringSync(), version));
  } on FormatException catch (e) {
    stderr.writeln('$changesPath: ${e.message}');
    return 1;
  }
  if (entries.isEmpty) {
    stderr.writeln('$changesPath: the $version section has no entries');
    return 1;
  }
  final notes = notesByLanguage(entries);
  final errors = limitErrors(notes);
  if (errors.isNotEmpty) {
    errors.forEach(stderr.writeln);
    return 1;
  }
  final out = Directory(outPath)..createSync(recursive: true);
  for (final MapEntry(key: language, value: text) in notes.entries) {
    File('${out.path}/whatsnew-$language.txt').writeAsStringSync('$text\n');
  }
  stdout.writeln('wrote ${notes.length} notes files for $version to $outPath');
  return 0;
}

void main(List<String> args) {
  exitCode = switch (args) {
    ['--check', final dir] => _check(dir),
    ['--build', final changes, final version, final out] =>
      _build(changes, version, out),
    _ => () {
        stderr.writeln('usage: whatsnew.dart --check <fragment dir>\n'
            '       whatsnew.dart --build <CHANGES.md> <version> <outdir>');
        return 2;
      }(),
  };
}
