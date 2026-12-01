/// Ghana cedi amount, e.g. "GH₵ 12.50".
String cedi(Object? value) {
  final n = num.tryParse('$value') ?? 0;
  return 'GH₵ ${n.toStringAsFixed(2)}';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "22 Oct 2026, 14:05" in the phone's local time.
String shortDate(String? iso) {
  final d = DateTime.tryParse(iso ?? '')?.toLocal();
  if (d == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.day} ${_months[d.month - 1]} ${d.year}, ${two(d.hour)}:${two(d.minute)}';
}

/// True when [iso] is within [within] of now.
bool isRecent(String? iso, Duration within) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return false;
  return DateTime.now().difference(d) <= within;
}

const activeRideStatuses = ['requested', 'assigned', 'arriving', 'in_progress'];
