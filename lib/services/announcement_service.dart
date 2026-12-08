import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/announcement.dart';

/// Announcements for the Admin screen and the chat banner. The list in memory is
/// used only in tests and runs without Supabase.
class AnnouncementService {
  AnnouncementService._();

  static final AnnouncementService instance = AnnouncementService._();

  static const maxTitle = 120;
  static const maxMessage = 1000;

  final List<Announcement> _demo = [];
  int _demoId = 0;

  SupabaseClient? _client;

  void configure(SupabaseClient client) => _client = client;

  /// What Visitors and Students see now, newest first.
  Future<List<Announcement>> getActive() async {
    final client = _client;
    if (client == null) return activeAnnouncements(_demo, DateTime.now());
    return _read(await client.rpc('get_active_announcements') as List);
  }

  /// Every announcement, the latest start first. Admin only.
  Future<List<Announcement>> getAll() async {
    final client = _client;
    if (client == null) {
      return [..._demo]..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    }
    return _read(
      await client
          .from('announcements')
          .select('announcement_id, title, message, starts_at, ends_at')
          .order('starts_at', ascending: false),
    );
  }

  /// Posts a new announcement, or edits the one with [id].
  Future<void> save({
    String? id,
    required String title,
    required String message,
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    final client = _client;
    if (client == null) {
      _demo
        ..removeWhere((a) => a.id == id)
        ..add(
          Announcement(
            id: id ?? 'demo-${_demoId++}',
            title: title,
            message: message,
            startsAt: startsAt,
            endsAt: endsAt,
          ),
        );
      return;
    }
    final values = {
      'title': title,
      'message': message,
      'starts_at': startsAt.toUtc().toIso8601String(),
      'ends_at': endsAt.toUtc().toIso8601String(),
    };
    if (id == null) {
      await client.from('announcements').insert(values);
    } else {
      // single() fails when it was deleted in the meantime.
      await client
          .from('announcements')
          .update(values)
          .eq('announcement_id', id)
          .select('announcement_id')
          .single();
    }
  }

  /// Ends an active announcement at the server's time.
  Future<void> endNow(Announcement announcement) async {
    final client = _client;
    if (client == null) {
      return save(
        id: announcement.id,
        title: announcement.title,
        message: announcement.message,
        startsAt: announcement.startsAt,
        endsAt: DateTime.now(),
      );
    }
    await client.rpc(
      'admin_end_announcement',
      params: {'p_announcement_id': announcement.id},
    );
  }

  Future<void> delete(String id) async {
    final client = _client;
    if (client == null) {
      _demo.removeWhere((a) => a.id == id);
      return;
    }
    await client.from('announcements').delete().eq('announcement_id', id);
  }

  List<Announcement> _read(List rows) => [
    for (final row in rows.cast<Map>())
      Announcement(
        id: row['announcement_id'] as String,
        title: row['title'] as String,
        message: row['message'] as String,
        startsAt: DateTime.parse(row['starts_at'] as String).toLocal(),
        endsAt: DateTime.parse(row['ends_at'] as String).toLocal(),
      ),
  ];
}
