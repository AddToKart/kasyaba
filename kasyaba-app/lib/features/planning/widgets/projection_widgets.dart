// Text styles shared by the planning widgets.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';

TextStyle projectionMuted(BuildContext context) => GoogleFonts.dmSans(
  fontSize: 13,
  height: 1.45,
  color: context.kColors.textSecondary,
);
