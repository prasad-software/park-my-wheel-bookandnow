/// True when API `sts` represents a subscription (legacy or granular weekly/monthly).
bool isSubscriptionSts(String? sts, [String? bookType]) {
  final s = (sts ?? '').trim().toLowerCase();
  final b = (bookType ?? '').trim().toLowerCase();
  return s.contains('subscription') ||
      s.contains('weekly') ||
      s.contains('15day') ||
      s.contains('monthly') ||
      s.contains('7day') ||
      s.contains('7 days') ||
      b.contains('subscription') ||
      b.contains('weekly') ||
      b.contains('15day') ||
      b.contains('monthly') ||
      b.contains('7day') ||
      b.contains('7 days');
}

/// Vendor drive-in / scheduled / hourly-pass bookings (excludes subscription `sts` values).
bool isVendorShortParkingSts(String? sts) {
  if (sts == null) return false;
  final s = sts.toString().trim();
  if (s == 'Instant' || s == 'Schedule') return true;
  // Match 12hr, 12h, 24hr, 24h etc.
  return RegExp(r'^\d+(?:hr|h)$', caseSensitive: false).hasMatch(s);
}

/// True when `sts` is a weekly (7-day) or 15-day pass — these do not support renewal.
bool isWeeklyOr15DayPassSts(String? sts) {
  if (sts == null) return false;
  final s = sts.toLowerCase();
  return s.contains('weekly') || s.contains('7day') || s.contains('7 days') || s.contains('15day');
}

/// `sts` like 12hr / 24hr — fixed pass: fee stays [booking.amount] for exit, not duration-based upgrades.
bool isFixedHourPassSts(String? sts) {
  if (sts == null) return false;
  return RegExp(r'^\d+(?:hr|h)$', caseSensitive: false).hasMatch(sts.toString().trim());
}

/// Fixed hour-pass (12, 24, 48, 72 hours / Full Day)
bool isPassSts(String? sts, [String? bookType]) {
  final s = (sts ?? '').trim().toLowerCase();
  final b = (bookType ?? '').trim().toLowerCase();

  // Full day / 24 hours
  if (s == 'fullday' ||
      s == 'full day' ||
      s == '24 hours' ||
      s == '24hours' ||
      s == '24hr' ||
      s == '24h' ||
      s == '24' ||
      b == 'fullday' ||
      b == 'full day' ||
      b == '24 hours' ||
      b == '24hours' ||
      b == '24hr' ||
      b == '24h' ||
      b == '24') {
    return true;
  }

  // 12 hours
  if (s == '12hr' ||
      s == '12h' ||
      s == '12 hours' ||
      s == '12hours' ||
      s == '12 hr' ||
      s == '12' ||
      b == '12hr' ||
      b == '12h' ||
      b == '12 hours' ||
      b == '12hours' ||
      b == '12 hr' ||
      b == '12') {
    return true;
  }

  // 48 hours
  if (s == '48hr' ||
      s == '48h' ||
      s == '48 hours' ||
      s == '48hours' ||
      s == '48 hr' ||
      s == '48' ||
      b == '48hr' ||
      b == '48h' ||
      b == '48 hours' ||
      b == '48hours' ||
      b == '48 hr' ||
      b == '48') {
    return true;
  }

  // 72 hours
  if (s == '72hr' ||
      s == '72h' ||
      s == '72 hours' ||
      s == '72hours' ||
      s == '72 hr' ||
      s == '72' ||
      b == '72hr' ||
      b == '72h' ||
      b == '72 hours' ||
      b == '72hours' ||
      b == '72 hr' ||
      b == '72') {
    return true;
  }

  for (final text in [s, b]) {
    final m = RegExp(r'^(\d+)(?:hr|h|\s*hours?)?$', caseSensitive: false).firstMatch(text);
    if (m != null) {
      final hours = int.tryParse(m.group(1) ?? '') ?? 0;
      if (hours == 12 || hours == 24 || hours == 48 || hours == 72) {
        return true;
      }
    }
  }

  return false;
}

/// True when booking represents a fixed pass or subscription (weekly, 15day, monthly, 12, 24/Full Day, 48, 72)
bool isPassOrSubscriptionSts(String? sts, [String? bookType]) {
  return isSubscriptionSts(sts, bookType) || isPassSts(sts, bookType);
}
