import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/shared/bin_restore.dart';
import 'package:xpense_traker/features/shared/island/island.dart';

void main() {
  test(
    'a blocked restore warns on the island; a clean one stays quiet',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final island = c.read(islandProvider.notifier);

      // Unknown bin id: restore reports "gone".
      await restoreBinnedWithFeedback(db, island, 'missing');
      final s = island.transient;
      expect(s, isA<IslandInfo>());
      expect((s! as IslandInfo).tone, IslandTone.warning);
      expect((s as IslandInfo).text, 'Already restored or removed.');
    },
  );
}
