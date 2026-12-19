@Tags(['golden'])
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utre/desk/detail.dart';

import 'golden_utils.dart';

const notes = '''# Trip plan

Book the **train** and read https://example.com/timetable. More at www.example.org/a/very/long/path/that/keeps/going/and/going/and/going/forever.

## Packing
- passport
  - copy of the *ticket*
1. first step
2. second step
- [x] pay deposit
- [ ] ask Sam about `keys`

> Remember the charger.

---
```
git push origin main
```
''';

void main() {
  useTolerantComparator();

  for (final phone in [false, true]) {
    final size = phone ? const Size(360, 760) : const Size(460, 760);
    final kind = phone ? 'phone' : 'desktop';
    goldenTheme('notes-read-$kind', (t, b, file) async {
      setSurface(t, size);
      await t.pumpWidget(
        themed(
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: SingleChildScrollView(
                child: NotesBox(value: notes, onSave: (_) async {}),
              ),
            ),
          ),
          b,
          platform: phone ? TargetPlatform.android : TargetPlatform.linux,
        ),
      );
      await t.pump();
      await expectLater(find.byType(Scaffold), matchesGoldenFile(file));
    });
    goldenTheme('notes-edit-$kind', (t, b, file) async {
      setSurface(t, size);
      await t.pumpWidget(
        themed(
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: SingleChildScrollView(
                child: NotesBox(value: notes, onSave: (_) async {}),
              ),
            ),
          ),
          b,
          platform: phone ? TargetPlatform.android : TargetPlatform.linux,
        ),
      );
      await t.tap(find.byKey(const Key('notes-read')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await expectLater(find.byType(Scaffold), matchesGoldenFile(file));
    });
  }
}
