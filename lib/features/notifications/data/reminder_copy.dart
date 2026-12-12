/// The daily reminder's wording: 30 calm lines, no guilt, no amounts.
///
/// One reminder with rotating copy, not fifty notification types: repeating
/// one line breeds blindness, and many types breed muting. The pick is a pure
/// function of the date, so rescheduling a day never changes its line.
library;

const kReminderTitle = 'A calm moment for your money';

const kReminderLines = <String>[
  'Anything to jot down from today?',
  'A minute now keeps the month clear.',
  'Quick check-in: did any money move today?',
  "No rush. Add today's spending whenever you're ready.",
  'A small note today is a clear picture later.',
  "Take a breath, then log what you remember.",
  "Nothing to add? That's a fine day too.",
  "Tidy up today's numbers in under a minute.",
  'Your future self likes tidy records.',
  'Coffee, fuel, groceries. Anything worth noting?',
  'A calm moment to record today.',
  'Keeping up, one small entry at a time.',
  'Got a receipt in your pocket? Now is easy.',
  "Today's money, quietly accounted for.",
  'Add it while it is fresh, or skip it. Both are okay.',
  'Even one entry keeps the picture honest.',
  "A gentle nudge: today's spending is waiting.",
  'Ten seconds is enough for an entry.',
  'Did anyone pay you back, or did you lend something today?',
  'Quiet moment, quiet books.',
  'Log what you spent, then put the phone down.',
  'Check in with your money for a moment.',
  'A tidy ledger is a lighter mind.',
  "Want to note today's income or spending?",
  'Small habit, steady calm.',
  'Anything you paid for today is worth a line.',
  'Take a moment. Your numbers are here when you are.',
  'Close the day with a quick note.',
  'Unsure what you spent? A rough entry is fine.',
  'Add today whenever it suits you.',
];

/// Step through the pool by 7. It is coprime with 30, so the walk visits all
/// 30 lines before any repeats, and two consecutive days can never share a
/// line (7 mod 30 is never 0).
const _step = 7;

DateTime _utcDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Whole calendar days since 1970-01-01 for the local date [d] (DST-safe,
/// because it is counted in UTC midnights).
int epochDay(DateTime d) => _utcDay(d).difference(DateTime.utc(1970)).inDays;

/// Index into [kReminderLines] for the calendar day of [date].
int reminderLineIndex(DateTime date) =>
    (epochDay(date) * _step) % kReminderLines.length;

String reminderLineFor(DateTime date) =>
    kReminderLines[reminderLineIndex(date)];
