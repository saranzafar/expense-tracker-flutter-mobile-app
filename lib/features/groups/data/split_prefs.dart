import 'package:shared_preferences/shared_preferences.dart';

const _kLastSplitGroup = 'split_last_group';

/// The group the user last split an expense with, to pre-select next time.
/// Per-device convenience only; never synced.
Future<String?> readLastSplitGroup() async {
  try {
    final p = await SharedPreferences.getInstance();
    return p.getString(_kLastSplitGroup);
  } catch (_) {
    return null;
  }
}

Future<void> writeLastSplitGroup(String groupId) async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLastSplitGroup, groupId);
  } catch (_) {}
}
