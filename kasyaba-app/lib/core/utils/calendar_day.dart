/// The calendar day an entry from the server belongs to.
///
/// Entry dates are days, stored at midnight UTC, so the written date is the
/// right one. Some records (bill payments and goal deposits made before the
/// server was fixed) hold the exact moment instead. For those, the day is the
/// one on the phone's calendar: 12:01 AM in the Philippines is still the
/// previous day in UTC.
DateTime? calendarDay(Object? value) {
  final raw = value?.toString().trim() ?? '';
  final written = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
  final parsed = DateTime.tryParse(raw);
  if (parsed != null && parsed.isUtc) {
    final isMidnight =
        parsed.hour == 0 &&
        parsed.minute == 0 &&
        parsed.second == 0 &&
        parsed.millisecond == 0;
    if (!isMidnight) {
      final local = parsed.toLocal();
      return DateTime(local.year, local.month, local.day);
    }
  }
  if (written != null) {
    return DateTime(
      int.parse(written.group(1)!),
      int.parse(written.group(2)!),
      int.parse(written.group(3)!),
    );
  }
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

/// True when the entry was written down before the day it is dated, which is
/// how an expense planned ahead looks once it has been confirmed.
bool wasPlannedAhead(Object? createdAt, DateTime entryDay) {
  final created = DateTime.tryParse(createdAt?.toString() ?? '')?.toLocal();
  if (created == null) return false;
  return DateTime(
    created.year,
    created.month,
    created.day,
  ).isBefore(DateTime(entryDay.year, entryDay.month, entryDay.day));
}

/// "1 day", "2 days".
String daysPhrase(int days) => days == 1 ? '1 day' : '$days days';
