import 'package:flutter_test/flutter_test.dart';

import '../../tool/release/whatsnew.dart';

void main() {
  group('parseEntries', () {
    test('reads an entry with its de and fr translations', () {
      const fragment = '''
- Charts load faster when zooming out to a year.
  - de: Diagramme laden beim Herauszoomen auf ein Jahr schneller.
  - fr: Les graphiques se chargent plus vite en vue annuelle.
''';
      final entries = parseEntries(fragment);
      expect(entries, hasLength(1));
      expect(entries.single.en, 'Charts load faster when zooming out to a year.');
      expect(entries.single.de,
          'Diagramme laden beim Herauszoomen auf ein Jahr schneller.');
      expect(entries.single.fr,
          'Les graphiques se chargent plus vite en vue annuelle.');
    });

    test('joins a continuation line of the English text with one space', () {
      const fragment = '''
- Charts load faster
  when zooming out to a year.
  - de: Schneller.
  - fr: Plus vite.
''';
      expect(parseEntries(fragment).single.en,
          'Charts load faster when zooming out to a year.');
    });

    test('joins a continuation line of a translation', () {
      const fragment = '''
- Faster.
  - de: Diagramme laden
    schneller.
  - fr: Plus vite.
''';
      expect(parseEntries(fragment).single.de, 'Diagramme laden schneller.');
    });

    test('refuses an entry without fr, naming the entry', () {
      const fragment = '''
- Charts load faster.
  - de: Schneller.
''';
      expect(
        () => parseEntries(fragment),
        throwsA(isA<FormatException>().having(
            (e) => e.message, 'message', contains('Charts load faster.'))),
      );
    });

    test('refuses an entry with two de translations', () {
      const fragment = '''
- Charts load faster.
  - de: Schneller.
  - de: Rascher.
  - fr: Plus vite.
''';
      expect(() => parseEntries(fragment), throwsFormatException);
    });

    test('reads a rolled CHANGES.md section, skipping the ### headings', () {
      const section = '''
### New

- A
  - de: A-de
  - fr: A-fr

### Fixed

- B
  - de: B-de
  - fr: B-fr
''';
      expect(parseEntries(section).map((e) => e.en), ['A', 'B']);
    });
  });

  group('sectionFor', () {
    const changes = '''
# Changes

Changelog fragments: `CHANGES.d/`

## 1.9.0 - 2026-12-20

### New

- A
  - de: A-de
  - fr: A-fr

## 1.8.0 - 2026-06-01

### Fixed

- Old
  - de: Alt
  - fr: Vieux
''';

    test('returns only the body of the requested version', () {
      final body = sectionFor(changes, '1.9.0');
      expect(body, contains('- A'));
      expect(body, isNot(contains('Old')));
      expect(body, isNot(contains('## 1.9.0')));
    });

    test('throws when the version has no section', () {
      expect(() => sectionFor(changes, '2.0.0'), throwsFormatException);
    });
  });

  group('notesByLanguage', () {
    test('gives one bullet line per entry, in file order', () {
      final notes = notesByLanguage(const [
        NotesEntry(en: 'A', de: 'A-de', fr: 'A-fr'),
        NotesEntry(en: 'B', de: 'B-de', fr: 'B-fr'),
      ]);
      expect(notes.keys, ['en', 'de', 'fr']);
      expect(notes['de'], '• A-de\n• B-de');
      expect(notes['en'], '• A\n• B');
    });
  });

  group('limitErrors', () {
    test('names the language and the length over the Play limit', () {
      final entries = List.generate(
          30, (i) => NotesEntry(en: 'x' * 20, de: 'short', fr: 'court'));
      final errors = limitErrors(notesByLanguage(entries));
      expect(errors, hasLength(1));
      expect(errors.single, contains('en'));
      // 30 lines of "• " + 20 chars, joined by 29 newlines.
      expect(errors.single, contains('${30 * 22 + 29}'));
      expect(errors.single, contains('500'));
    });

    test('accepts notes within the limit', () {
      final notes = notesByLanguage(
          const [NotesEntry(en: 'A', de: 'A-de', fr: 'A-fr')]);
      expect(limitErrors(notes), isEmpty);
    });
  });
}
