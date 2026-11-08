/// Join codes are 9 characters (see `private.generate_join_code`).
const kJoinCodeLength = 9;

/// Turns anything a person might type, paste or scan into a bare code:
/// `" abc-def ghj "`, `XPENSE:ABCDEFGHJ`, `https://host/j/abcdefghj`
/// all become `ABCDEFGHJ`.
String normalizeJoinCode(String raw) {
  var s = raw.trim();
  final link = RegExp(r'/j/([^/?#\s]+)', caseSensitive: false).firstMatch(s);
  if (link != null) {
    s = link.group(1)!;
  } else if (s.toUpperCase().startsWith('XPENSE:')) {
    s = s.substring('XPENSE:'.length);
  }
  return s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
}

bool isCompleteJoinCode(String normalized) =>
    normalized.length == kJoinCodeLength;

/// "ABCDEFGHJ" → ["ABC", "DEF", "GHJ"].
List<String> joinCodeGroups(String code) => [
  for (var i = 0; i < code.length; i += 3)
    code.substring(i, i + 3 > code.length ? code.length : i + 3),
];
