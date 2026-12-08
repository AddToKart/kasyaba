/// Goal progress as a whole percent, worked out the same way on every page so
/// the number on one screen never differs from the same one on another.
library;

/// Part ÷ whole × 100, rounded **down**, from 0 to 100. A tiny amount is added
/// first so float noise such as 49.99999999 does not change the answer.
/// "100%" is shown only when the whole amount is reached.
int percentDone(num part, num whole) {
  if (whole <= 0 || part <= 0) return 0;
  final value = (part * 100 / whole + 1e-9).floor();
  return value > 100 ? 100 : value;
}
