// An announcement from the Admin. No Flutter imports, so it can be tested alone.

class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.message,
    required this.startsAt,
    required this.endsAt,
  });

  final String id;
  final String title;
  final String message;
  final DateTime startsAt;
  final DateTime endsAt;

  /// Active from [startsAt] until just before [endsAt].
  bool isActiveAt(DateTime now) =>
      !now.isBefore(startsAt) && now.isBefore(endsAt);
}

/// The announcements that are active at [now], newest first.
List<Announcement> activeAnnouncements(List<Announcement> all, DateTime now) {
  final active = [
    for (final announcement in all)
      if (announcement.isActiveAt(now)) announcement,
  ];
  active.sort((a, b) => b.startsAt.compareTo(a.startsAt));
  return active;
}
