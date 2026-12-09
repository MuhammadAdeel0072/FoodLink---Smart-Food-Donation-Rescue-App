/// Human-friendly formatting for the Donor screens.
///
/// Kept dependency-free (no `intl`) so the prototype stays lean.
class DonorFormat {
  DonorFormat._();

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// "6:10 PM"
  static String time(DateTime value) {
    final hour12 = value.hour % 12 == 0 ? 12 : value.hour % 12;
    final minute = value.minute.toString().padLeft(2, '0');
    final period = value.hour < 12 ? 'AM' : 'PM';
    return '$hour12:$minute $period';
  }

  /// "Today", "Tomorrow", "Yesterday" or "Mon, 12 Dec" (year added when
  /// it differs from the current year).
  static String day(DateTime value, {DateTime? now}) {
    final today = _day(now ?? DateTime.now());
    final target = _day(value);
    final diff = target.difference(today).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    if (diff == -1) return 'Yesterday';
    final base =
        '${_weekdays[value.weekday - 1]}, ${value.day} ${_months[value.month - 1]}';
    return value.year == today.year ? base : '$base ${value.year}';
  }

  /// "Today, 6:10 PM"
  static String dateTime(DateTime value) => '${day(value)}, ${time(value)}';

  /// "Today, 5:00 PM – 7:00 PM" (date repeated only when it changes).
  static String window(DateTime start, DateTime end) {
    if (_day(start) == _day(end)) {
      return '${day(start)}, ${time(start)} – ${time(end)}';
    }
    return '${dateTime(start)} – ${dateTime(end)}';
  }

  /// Compact remaining time: "2d", "19h", "45m", or "Now" when under a
  /// minute. Negative durations return "0m".
  static String shortDuration(Duration value) {
    if (value.isNegative) return '0m';
    if (value.inDays >= 1) return '${value.inDays}d';
    if (value.inHours >= 1) return '${value.inHours}h';
    if (value.inMinutes >= 1) return '${value.inMinutes}m';
    return 'Now';
  }

  /// "3 hours ago", "Just now", or a date for older entries.
  static String relative(DateTime value, {DateTime? now}) {
    final diff = (now ?? DateTime.now()).difference(value);
    if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes} min ago';
    }
    if (diff.inHours < 24) {
      return diff.inHours == 1 ? '1 hour ago' : '${diff.inHours} hours ago';
    }
    if (diff.inDays < 7) {
      return diff.inDays == 1 ? 'Yesterday' : '${diff.inDays} days ago';
    }
    return day(value);
  }

  /// "10 portions" / "2.5 kg"
  static String quantity(double quantity, String unit) {
    final text = quantity == quantity.truncateToDouble()
        ? quantity.toInt().toString()
        : quantity.toString();
    return '$text $unit';
  }

  /// Up to two initials for avatars: "Adeel Khan" -> "AK".
  static String initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts[1][0]).toUpperCase();
  }

  /// First name for friendly greetings.
  static String firstName(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty || parts.first.isEmpty ? 'there' : parts.first;
  }

  /// "Good morning" / "Good afternoon" / "Good evening".
  static String greeting([DateTime? now]) {
    final hour = (now ?? DateTime.now()).hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  /// "Tuesday, 9 December"
  static String longDate([DateTime? now]) {
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final d = now ?? DateTime.now();
    return '${days[d.weekday - 1]}, ${d.day} ${months[d.month - 1]}';
  }
}
