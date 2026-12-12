import '../../core/icons.dart';
import '../../data/database.dart';
import '../../data/recycle_bin.dart';
import 'island/island.dart';

/// The island's undo for a binned delete. Restores [binId] and, when the
/// restore is blocked (a parent is still in the bin, or the entry is gone),
/// says why on the island instead of failing silently.
Future<void> restoreBinnedWithFeedback(
  AppDatabase db,
  IslandController island,
  String binId,
) async {
  final result = await db.restoreFromBin(binId);
  if (!result.ok) {
    island.showWarning(
      AppIcons.error,
      result.message ?? 'Could not restore this item.',
    );
  }
}
