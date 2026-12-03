/// Calendar days (not elapsed 24-hour periods), including the first day.
int botEncounterDays(Object? createdAt, DateTime now) {
  final millis = createdAt is num
      ? createdAt.toInt()
      : int.tryParse(createdAt?.toString() ?? '');
  final met = millis != null
      ? DateTime.fromMillisecondsSinceEpoch(millis)
      : DateTime.tryParse(createdAt?.toString() ?? '')?.toLocal() ?? now;
  DateTime calendar(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);
  return (calendar(now).difference(calendar(met)).inDays + 1).clamp(1, 1 << 30);
}
