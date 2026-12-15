/// Removes what must never leave the phone from a log line: emails, tokens and
/// any run of four or more digits (amounts, phone numbers, ids). Stack traces
/// are not scrubbed with the digit rule (line numbers are the point); use
/// [scrubStack] for those.
final _jwt = RegExp(r'eyJ[A-Za-z0-9_-]{5,}(?:\.[A-Za-z0-9_-]+){0,2}');
final _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
// 32+ chars of base64 / hex / uuid alphabet that mix letters and digits, so a
// long package path with no digits survives.
final _longToken = RegExp(
  r'(?=[A-Za-z0-9+/=_-]*\d)(?=[A-Za-z0-9+/=_-]*[A-Za-z])[A-Za-z0-9+/=_-]{32,}',
);
final _digits = RegExp(r'\d{4,}');

String scrubStack(String s) =>
    s.replaceAll(_jwt, '<token>').replaceAll(_email, '<email>');

String scrubMessage(String s) =>
    scrubStack(s).replaceAll(_longToken, '<token>').replaceAll(_digits, '<n>');
