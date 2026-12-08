import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_routes.dart';
import '../services/auth_service.dart';
import '../services/knowledge_base_service.dart';
import '../services/profile_service.dart';
import '../theme/app_colors.dart';
import '../widgets/profile_avatar.dart';
import 'memory_screen.dart';

/// The Student's own profile. With [isSetup] it is the optional step after
/// activation, which can be skipped.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.isSetup = false});

  final bool isSetup;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _service = ProfileService.instance;
  final _nickname = TextEditingController();
  final _aboutMe = TextEditingController();
  final _examSection = TextEditingController();
  Uint8List? _photo;
  bool _photoChanged = false;
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nickname.dispose();
    _aboutMe.dispose();
    _examSection.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final details = await _service.getDetails();
      final photo = details?.hasPhoto == true
          ? await _service.getPhoto()
          : null;
      if (!mounted) return;
      setState(() {
        _nickname.text = details?.nickname ?? '';
        _aboutMe.text = details?.aboutMe ?? '';
        _examSection.text = details?.examSection ?? '';
        _photo = photo;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  void _showMessage(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _pickPhoto() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (picked.isEmpty) return;
      final bytes = await picked.first.xFile.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 20 * 1024 * 1024) {
        _showMessage('The photo is over 20 MB.');
        return;
      }
      setState(() {
        _photo = bytes;
        _photoChanged = true;
      });
    } catch (_) {
      if (mounted) _showMessage('Could not open the photo.');
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      if (_photoChanged) {
        final photo = _photo;
        if (photo == null) {
          await _service.removePhoto();
        } else {
          await _service.setPhoto(photo);
        }
        _photoChanged = false;
      }
      await _service.save(
        nickname: _nickname.text,
        aboutMe: _aboutMe.text,
        examSection: _examSection.text,
      );
      if (!mounted) return;
      if (widget.isSetup) {
        _openChat();
        return;
      }
      setState(() => _saving = false);
      _showMessage('Profile saved.');
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(
        error is ImageUploadException
            ? error.message
            : 'Could not save your profile. Try again.',
      );
    }
  }

  void _openChat() => Navigator.of(
    context,
  ).pushNamedAndRemoveUntil(AppRoutes.studentChat, (_) => false);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.isSetup ? 'Set up your profile' : 'Profile'),
      automaticallyImplyLeading: !widget.isSetup,
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_loadFailed)
                  TextButton(
                    onPressed: _load,
                    child: const Text('Could not load your profile. Retry'),
                  )
                else
                  ..._form(),
                if (widget.isSetup)
                  TextButton(
                    onPressed: _saving ? null : _openChat,
                    child: const Text('Skip for now'),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _form() => [
    Center(child: ProfileAvatar(photo: _photo, size: 112)),
    const SizedBox(height: 8),
    Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        TextButton(
          onPressed: _saving ? null : _pickPhoto,
          child: Text(_photo == null ? 'Add photo' : 'Change photo'),
        ),
        if (_photo != null)
          TextButton(
            onPressed: _saving
                ? null
                : () => setState(() {
                    _photo = null;
                    _photoChanged = true;
                  }),
            child: const Text('Remove photo'),
          ),
      ],
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _nickname,
      enabled: !_saving,
      maxLength: ProfileService.maxNickname,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      decoration: const InputDecoration(
        labelText: 'Nickname',
        hintText: 'What should OASSIS call you?',
      ),
    ),
    const SizedBox(height: 8),
    TextField(
      controller: _aboutMe,
      enabled: !_saving,
      maxLength: ProfileService.maxAboutMe,
      minLines: 3,
      maxLines: 5,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        labelText: 'About me',
        hintText: 'Hobbies, interests, or what you are busy with',
        alignLabelWithHint: true,
      ),
    ),
    const SizedBox(height: 8),
    TextField(
      controller: _examSection,
      enabled: !_saving,
      maxLength: ProfileService.maxExamSection,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(
        labelText: 'Section (optional)',
        hintText: 'Example: BSIT 2A',
        helperText: 'Used only to find your official exam schedule',
      ),
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _saving ? null : _examSection.clear,
        icon: const Icon(Icons.clear_outlined),
        label: const Text('Clear section'),
      ),
    ),
    const SizedBox(height: 8),
    if (!widget.isSetup) ...[
      Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ListTile(
          leading: const Icon(Icons.auto_awesome_outlined),
          title: const Text('What OASSIS remembers'),
          subtitle: const Text('See it, delete it, or turn it off'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const MemoryScreen())),
        ),
      ),
      const SizedBox(height: 16),
    ],
    const Text(
      'Everything here is optional. OASSIS uses your nickname and About me to '
      'talk with you, so they are sent to Google Gemini, the AI behind it. '
      'Do not include your full name, address, or other private details. '
      'Your section is used only to find your official exam schedule. The '
      'schedule it finds is sent to Google Gemini, and it can name your section. '
      'So can the answer, which admins can see. You can clear it anytime. '
      'OASSIS also remembers small things you tell it in the chat, like your '
      'program. You can see and delete them in your profile. '
      'Your photo is not sent to the AI, and admins cannot see this page.\n\n'
      'In the chat, admins can see the questions you ask and the campus answers. '
      'Personal messages, like how you feel, are kept out of their logs.',
      style: TextStyle(color: AppColors.inkMuted, fontSize: 13, height: 1.4),
    ),
    const SizedBox(height: 20),
    ElevatedButton(
      onPressed: _saving ? null : _save,
      child: Text(
        _saving
            ? 'Saving...'
            : widget.isSetup
            ? 'Save and continue'
            : 'Save profile',
      ),
    ),
    const SizedBox(height: 8),
  ];
}

/// Returns true once the password is changed.
class ChangePasswordDialog extends StatefulWidget {
  const ChangePasswordDialog({super.key});

  @override
  State<ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<ChangePasswordDialog> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  bool _hide = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = _new.text.length < 8
        ? 'Choose a password with at least 8 characters.'
        : _new.text == _current.text
        ? 'Choose a password different from the current one.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final failure = await AuthService.instance.changePassword(
      currentPassword: _current.text,
      newPassword: _new.text,
    );
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = switch (failure) {
        AuthFailure.invalidCredentials => 'Your current password is wrong.',
        AuthFailure.network => 'Check your connection and try again.',
        _ => 'Could not change the password. Try another one.',
      };
    });
  }

  Widget _field(TextEditingController controller, String label) => TextField(
    controller: controller,
    enabled: !_saving,
    obscureText: _hide,
    autocorrect: false,
    enableSuggestions: false,
    decoration: InputDecoration(labelText: label),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change password'),
    scrollable: true,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        _field(_current, 'Current password'),
        const SizedBox(height: 12),
        _field(_new, 'New password'),
        TextButton(
          onPressed: () => setState(() => _hide = !_hide),
          child: Text(_hide ? 'Show passwords' : 'Hide passwords'),
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            _error ?? 'Use at least 8 characters.',
            style: TextStyle(
              color: _error == null ? AppColors.inkMuted : AppColors.error,
            ),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving...' : 'Change'),
      ),
    ],
  );
}
