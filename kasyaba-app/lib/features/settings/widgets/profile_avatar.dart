import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';

/// The bytes inside a `data:image/...;base64,` URL, or null if it is not one.
Uint8List? avatarBytes(String? url) {
  if (url == null || !url.startsWith('data:image/')) return null;
  final comma = url.indexOf(',');
  if (comma < 0) return null;
  try {
    return base64Decode(url.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

/// The profile picture, or the first letter of the name when there is none.
class ProfileAvatar extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final double size;

  const ProfileAvatar({
    super.key,
    required this.name,
    this.avatarUrl,
    this.size = 56,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final bytes = avatarBytes(avatarUrl);
    final trimmed = name.trim();
    final initial = trimmed.isEmpty ? 'U' : trimmed[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.primaryButton,
        shape: BoxShape.circle,
      ),
      child: bytes == null
          ? Center(
              child: Text(
                initial,
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: size * 0.4,
                  fontWeight: FontWeight.w700,
                  color: colors.onPrimaryButton,
                ),
              ),
            )
          : Image.memory(
              bytes,
              key: const ValueKey('profile-avatar-image'),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Center(
                child: Text(initial),
              ),
            ),
    );
  }
}
