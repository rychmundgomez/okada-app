/// Ghana cedi amount with a non-breaking space, e.g. "GH₵ 1,204.60".
String cedi(Object? value) {
  final n = num.tryParse('$value') ?? 0;
  return 'GH₵\u00A0${amount(n)}';
}

/// The number only, e.g. "1,204.60".
String amount(Object? value) {
  final n = num.tryParse('$value') ?? 0;
  final parts = n.abs().toStringAsFixed(2).split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return '${n < 0 ? '-' : ''}$whole.${parts[1]}';
}

/// 0.15 -> "15%", 0.125 -> "12.5%".
String percent(Object? rate) {
  final p = (num.tryParse('$rate') ?? 0) * 100;
  final s = p.toStringAsFixed(1);
  return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}%';
}

/// "3.2 km".
String km(num? value) => value == null ? '' : '${value.toStringAsFixed(1)}\u00A0km';

double? toDouble(Object? v) => v == null ? null : double.tryParse('$v');

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

DateTime? localTime(Object? iso) => DateTime.tryParse('${iso ?? ''}')?.toLocal();
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime startOfWeek(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

String _two(int v) => v.toString().padLeft(2, '0');

/// "09:05"
String clock(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

String weekday(DateTime d) => _days[d.weekday - 1];
String weekdayShort(int weekday) => _days[weekday - 1].substring(0, 3);

/// "Oct 2026"
String monthYear(DateTime d) => '${_months[d.month - 1].substring(0, 3)} ${d.year}';

/// "18 December", with the year only when it is not this year.
String longDate(DateTime d) => '${d.day} ${_months[d.month - 1]}${d.year == DateTime.now().year ? '' : ' ${d.year}'}';

/// Whole days between two dates (daylight saving safe).
int daysAgo(DateTime d) {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
}

/// "Today", "Yesterday", or "18 December".
String dayLabel(DateTime d) => switch (daysAgo(d)) { 0 => 'Today', 1 => 'Yesterday', _ => longDate(d) };

/// "Today, 10:24", "Tuesday, 16:02" in the last week, then "18 December, 09:10".
String whenLabel(Object? iso) {
  final d = localTime(iso);
  if (d == null) return '';
  final ago = daysAgo(d);
  final day = ago <= 0
      ? 'Today'
      : ago < 7
          ? weekday(d)
          : longDate(d);
  return '$day, ${clock(d)}';
}

/// "2 min", "3 h", "1 day" since [iso].
String ageLabel(Object? iso) {
  final d = localTime(iso);
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 60) return '${diff.inMinutes < 1 ? 1 : diff.inMinutes} min';
  if (diff.inHours < 24) return '${diff.inHours} h';
  return diff.inDays == 1 ? '1 day' : '${diff.inDays} days';
}

/// True when [iso] is within [within] of now.
bool isRecent(String? iso, Duration within) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return false;
  return DateTime.now().difference(d) <= within;
}

String _digits(String? phone) => (phone ?? '').replaceAll(RegExp(r'\D'), '');

String _nationalDigits(String? phone) {
  final d = _digits(phone);
  if (d.startsWith('233')) return d.substring(3);
  return d.startsWith('0') ? d.substring(1) : d;
}

String _spaced(String national) => national.length != 9
    ? national
    : '${national.substring(0, 2)}\u00A0${national.substring(2, 5)}\u00A0${national.substring(5)}';

/// "+233 24 555 0142"
String phoneIntl(String? phone) => _digits(phone).isEmpty ? '' : '+233\u00A0${_spaced(_nationalDigits(phone))}';

/// "024 555 0142"
String phoneLocal(String? phone) => _digits(phone).isEmpty ? '' : '0${_spaced(_nationalDigits(phone))}';

/// Number the phone app can dial from anywhere: "+233245550142".
String phoneDial(String? phone) => '+233${_nationalDigits(phone)}';

/// "RICHMOND MAKAFUI" -> "Richmond Makafui"; mixed-case names are left alone.
String personName(Object? name, {String fallback = ''}) {
  final s = '${name ?? ''}'.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return fallback;
  if (s != s.toUpperCase() && s != s.toLowerCase()) return s;
  return s.toLowerCase().replaceAllMapped(RegExp(r"(^|[\s\-'])(\S)"), (m) => '${m[1]}${m[2]!.toUpperCase()}');
}

String firstName(Object? name, {String fallback = ''}) => personName(name, fallback: fallback).split(' ').first;

/// Short trip reference made from the ride's id, e.g. "OK-3F9A1".
String rideRef(Object? id) {
  final s = '${id ?? ''}'.replaceAll('-', '');
  return s.length < 5 ? '' : 'OK-${s.substring(0, 5).toUpperCase()}';
}

/// Colour and make of the motorbike, e.g. "Green Honda".
String bikeName(Map<String, dynamic>? r) {
  final color = '${r?['vehicle_color'] ?? ''}'.trim();
  final make = '${r?['vehicle_make'] ?? ''}'.trim();
  final c = color.isEmpty ? '' : color[0].toUpperCase() + color.substring(1).toLowerCase();
  return '$c $make'.trim();
}

const activeRideStatuses = ['requested', 'assigned', 'arriving', 'in_progress'];
