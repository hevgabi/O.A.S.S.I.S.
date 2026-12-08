import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'knowledge_base_service.dart';

typedef StudentDetails = ({
  String? nickname,
  String? aboutMe,
  String? examSection,
  bool hasPhoto,
});

typedef MemoryItem = ({String id, String content});

/// What OASSIS remembers about a Student, newest first.
typedef StudentMemory = ({bool isOn, List<MemoryItem> items});

/// What the signed-in Student tells OASSIS about themself. Only that Student can
/// read it. The in-memory store is for tests and runs without Supabase.
class ProfileService {
  ProfileService._();

  static final ProfileService instance = ProfileService._();

  static const maxNickname = 40;
  static const maxAboutMe = 300;
  static const maxExamSection = 80;
  static const _maxPhotoBytes = 300 * 1024;
  static const _photo = {'photo': 'me'};

  final Map<String, StudentDetails> _demoDetails = {};
  final Map<String, Uint8List> _demoPhotos = {};
  final Map<String, StudentMemory> _demoMemory = {};
  SupabaseClient? _client;

  void configure(SupabaseClient client) => _client = client;

  String get _userId => AuthService.instance.currentUser!.id;

  /// Null when the Student has not saved a profile yet.
  Future<StudentDetails?> getDetails() async {
    final client = _client;
    if (client == null) return _demoDetails[_userId];
    final row = await client.from('student_details').select().maybeSingle();
    if (row == null) return null;
    return (
      nickname: row['nickname'] as String?,
      aboutMe: row['about_me'] as String?,
      examSection: row['exam_section'] as String?,
      hasPhoto: row['photo_id'] != null,
    );
  }

  /// Blank text clears a field.
  Future<void> save({
    required String nickname,
    required String aboutMe,
    required String examSection,
  }) async {
    final client = _client;
    if (client == null) {
      String? clean(String text) => text.trim().isEmpty ? null : text.trim();
      _demoDetails[_userId] = (
        nickname: clean(nickname),
        aboutMe: clean(aboutMe),
        examSection: clean(examSection),
        hasPhoto: _demoPhotos.containsKey(_userId),
      );
      return;
    }
    await client.rpc(
      'save_my_details',
      params: {
        'p_nickname': nickname,
        'p_about_me': aboutMe,
        'p_exam_section': examSection,
      },
    );
  }

  Future<StudentMemory> getMemory() async {
    final client = _client;
    if (client == null) {
      final isSample =
          AuthService.instance.currentUser!.email == 'student@mail.com';
      return _demoMemory[_userId] ??= (
        isOn: true,
        items: [
          if (isSample) ...[
            (id: 'mem-2', content: 'Likes short answers'),
            (id: 'mem-1', content: '2nd year BSIT student'),
          ],
        ],
      );
    }
    final details = await client
        .from('student_details')
        .select('memory_on')
        .maybeSingle();
    final rows = await client
        .from('student_memories')
        .select('memory_id, content')
        .order('saved_at', ascending: false);
    return (
      isOn: details?['memory_on'] as bool? ?? true,
      items: [
        for (final row in rows)
          (id: row['memory_id'] as String, content: row['content'] as String),
      ],
    );
  }

  Future<void> deleteMemories(List<String> ids) async {
    final client = _client;
    if (client == null) {
      final memory = await getMemory();
      _demoMemory[_userId] = (
        isOn: memory.isOn,
        items: [
          for (final item in memory.items)
            if (!ids.contains(item.id)) item,
        ],
      );
      return;
    }
    await client.rpc('delete_my_memories', params: {'p_memory_ids': ids});
  }

  /// Off keeps the list, but OASSIS stops using it and adding to it.
  Future<void> setMemoryOn(bool on) async {
    final client = _client;
    if (client == null) {
      _demoMemory[_userId] = (isOn: on, items: (await getMemory()).items);
      return;
    }
    await client.rpc('set_my_memory', params: {'p_on': on});
  }

  Future<Uint8List?> getPhoto() async {
    final client = _client;
    if (client == null) return _demoPhotos[_userId];
    try {
      final response = await client.functions.invoke(
        'entry-image',
        method: HttpMethod.get,
        queryParameters: _photo,
      );
      return response.data as Uint8List;
    } on FunctionException catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }

  /// Shrinks and uploads the photo. Throws [ImageUploadException].
  Future<void> setPhoto(Uint8List photo) async {
    final client = _client;
    if (client == null) {
      _demoPhotos[_userId] = photo;
      return;
    }
    final Uint8List image;
    try {
      image = await KnowledgeBaseService.shrinkImage(photo, side: 400);
    } catch (_) {
      throw const ImageUploadException('This photo could not be opened.');
    }
    if (image.length > _maxPhotoBytes) {
      throw const ImageUploadException('This photo is too large. Crop it.');
    }
    try {
      await client.functions.invoke(
        'entry-image',
        body: image,
        queryParameters: _photo,
      );
    } catch (_) {
      throw const ImageUploadException(
        'Could not upload the photo. Try again.',
      );
    }
  }

  Future<void> removePhoto() async {
    final client = _client;
    if (client == null) {
      _demoPhotos.remove(_userId);
      return;
    }
    await client.functions.invoke(
      'entry-image',
      method: HttpMethod.delete,
      queryParameters: _photo,
    );
  }
}
