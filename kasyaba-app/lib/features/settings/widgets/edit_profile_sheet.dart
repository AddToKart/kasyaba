import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../shared/widgets/app_sheet.dart';
import 'edit_sheet.dart';
import 'profile_avatar.dart';

/// The largest picture the server takes, as a data URL.
const int kMaxAvatarChars = 190000;

/// A data URL for [bytes], or null when it is not a picture the server takes
/// or is too big.
String? avatarDataUrl(List<int> bytes) {
  String? mime;
  if (bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    mime = 'image/jpeg';
  } else if (bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50) {
    mime = 'image/png';
  } else if (bytes.length > 12 && bytes[8] == 0x57 && bytes[9] == 0x45) {
    mime = 'image/webp';
  }
  if (mime == null) return null;
  final url = 'data:$mime;base64,${base64Encode(bytes)}';
  return url.length > kMaxAvatarChars ? null : url;
}

/// Name, email and picture. Returns true when something was saved.
Future<bool> showEditProfileSheet(
  BuildContext context, {
  Future<XFile?> Function()? pickImage,
}) async {
  final saved = await showKasyabaSheet<bool>(
    context: context,
    builder: (_) => EditProfileSheet(pickImage: pickImage),
  );
  return saved ?? false;
}

class EditProfileSheet extends ConsumerStatefulWidget {
  /// Opens the gallery. Replaced in tests.
  final Future<XFile?> Function()? pickImage;

  const EditProfileSheet({super.key, this.pickImage});

  @override
  ConsumerState<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends ConsumerState<EditProfileSheet> {
  late final TextEditingController _name;
  late final TextEditingController _email;
  final _password = TextEditingController();
  String? _avatar;
  bool _avatarChanged = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(authProvider);
    _name = TextEditingController(text: auth.displayName ?? '');
    _email = TextEditingController(text: auth.email ?? '');
    _avatar = ref.read(userProfileProvider).valueOrNull?.avatarUrl;
    // Opened before the profile had loaded: fill the picture in when it does.
    unawaited(
      ref.read(userProfileProvider.future).then((profile) {
        if (mounted && !_avatarChanged && _avatar != profile.avatarUrl) {
          setState(() => _avatar = profile.avatarUrl);
        }
      }).catchError((_) {}),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _hasPassword => ref.read(authProvider).hasPassword;
  String get _currentEmail => ref.read(authProvider).email ?? '';
  bool get _emailChanged =>
      _email.text.trim().toLowerCase() != _currentEmail.toLowerCase();

  Future<void> _pick() async {
    try {
      final file = await (widget.pickImage ?? _gallery)();
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final url = avatarDataUrl(bytes);
      if (!mounted) return;
      if (url == null) {
        setState(
          () => _error = 'Could not use that photo. Try a different one.',
        );
        return;
      }
      setState(() {
        _avatar = url;
        _avatarChanged = true;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open your photos.');
      }
    }
  }

  static Future<XFile?> _gallery() => ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 256,
    maxHeight: 256,
    imageQuality: 80,
  );

  Future<void> _save() async {
    final name = _name.text.trim();
    final email = _email.text.trim().toLowerCase();
    if (name.isEmpty) {
      setState(() => _error = 'Your name cannot be empty.');
      return;
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'That email does not look right.');
      return;
    }
    if (_emailChanged && _hasPassword && _password.text.isEmpty) {
      setState(() => _error = 'Enter your password to change your email.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final auth = ref.read(authProvider);
      await ref
          .read(transactionMutatorProvider)
          .updateProfile(
            displayName: name == auth.displayName ? null : name,
            email: _emailChanged ? email : null,
            currentPassword: _emailChanged && _hasPassword
                ? _password.text
                : null,
            avatarUrl: _avatarChanged ? _avatar : null,
            clearAvatar: _avatarChanged && _avatar == null,
          );
      final notifier = ref.read(authProvider.notifier);
      notifier.setDisplayName(name);
      if (_emailChanged) notifier.setEmail(email);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyErrorMessage(
          error,
          fallback: 'Could not save. Check your connection.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    // A Google account's email is the Google one.
    final googleOnly = !ref.watch(authProvider).hasPassword;
    return EditSheetFrame(
      title: 'Edit profile',
      isSaving: _saving,
      error: _error,
      onSave: _save,
      footer: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Column(
              children: [
                ProfileAvatar(
                  name: _name.text,
                  avatarUrl: _avatar,
                  size: 88,
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      key: const ValueKey('profile-change-picture'),
                      onPressed: _saving ? null : _pick,
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: Text(
                        avatarBytes(_avatar) == null
                            ? 'Add a picture'
                            : 'Change picture',
                      ),
                    ),
                    if (avatarBytes(_avatar) != null)
                      TextButton(
                        key: const ValueKey('profile-remove-picture'),
                        onPressed: _saving
                            ? null
                            : () => setState(() {
                                _avatar = null;
                                _avatarChanged = true;
                              }),
                        child: Text(
                          'Remove',
                          style: TextStyle(color: colors.danger),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('profile-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            style: sheetStrong(context, 16),
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('profile-email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            style: sheetStrong(context, 16),
            enabled: !googleOnly,
            decoration: InputDecoration(
              labelText: 'Email',
              helperText: googleOnly
                  ? 'Your email comes from Google, so it cannot be changed here.'
                  : null,
              helperMaxLines: 2,
            ),
          ),
          if (_emailChanged && _hasPassword) ...[
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('profile-password'),
              controller: _password,
              obscureText: true,
              style: sheetStrong(context, 16),
              decoration: const InputDecoration(
                labelText: 'Your password',
                helperText: 'We ask for it to make sure it is you.',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
