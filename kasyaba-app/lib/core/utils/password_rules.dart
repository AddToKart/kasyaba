/// Password rules, the same ones the server checks (revision plan, task 6).
///
/// Weak: any rule fails. Good: every rule passes. Strong: every rule passes
/// and the password is 12 or more characters. Sign-up stays disabled until the
/// password is Good or Strong.
class PasswordRule {
  final String label;
  final bool Function(String password) test;

  const PasswordRule(this.label, this.test);
}

final List<PasswordRule> passwordCharacterRules = [
  PasswordRule('At least 8 characters', (pw) => pw.length >= 8),
  PasswordRule(
    'One uppercase letter (A–Z)',
    (pw) => RegExp(r'[A-Z]').hasMatch(pw),
  ),
  PasswordRule(
    'One lowercase letter (a–z)',
    (pw) => RegExp(r'[a-z]').hasMatch(pw),
  ),
  PasswordRule('One number (0–9)', (pw) => RegExp(r'[0-9]').hasMatch(pw)),
  PasswordRule(
    'One special character (! @ # \$ % etc.)',
    (pw) => RegExp(r'[^A-Za-z0-9]').hasMatch(pw),
  ),
];

const String passwordNameRuleLabel = 'Must not contain your name';

/// Name parts, the part of the email before @ (when 3+ characters) and the
/// service name, compared in lowercase, so "Juan123!" fails for user juan.
List<String> blockedPasswordWords({String? name, String? email}) {
  final words = <String>{'kasyaba'};
  for (final part in (name ?? '').toLowerCase().split(RegExp(r'\s+'))) {
    if (part.length >= 3) words.add(part);
  }
  final local = (email ?? '').toLowerCase().split('@').first;
  if (local.length >= 3) words.add(local);
  return words.toList();
}

bool passwordAvoidsName(String password, {String? name, String? email}) {
  final lower = password.toLowerCase();
  return !blockedPasswordWords(
    name: name,
    email: email,
  ).any((word) => lower.contains(word));
}

/// Every rule, the name rule last, with whether it passes.
List<(String, bool)> passwordChecklist(
  String password, {
  String? name,
  String? email,
}) => [
  for (final rule in passwordCharacterRules) (rule.label, rule.test(password)),
  (
    passwordNameRuleLabel,
    password.isNotEmpty &&
        passwordAvoidsName(password, name: name, email: email),
  ),
];

bool passwordPassesAll(String password, {String? name, String? email}) =>
    passwordChecklist(
      password,
      name: name,
      email: email,
    ).every((item) => item.$2);

enum PasswordStrength { empty, weak, good, strong }

PasswordStrength passwordStrength(
  String password, {
  String? name,
  String? email,
}) {
  if (password.isEmpty) return PasswordStrength.empty;
  if (!passwordPassesAll(password, name: name, email: email)) {
    return PasswordStrength.weak;
  }
  return password.length >= 12
      ? PasswordStrength.strong
      : PasswordStrength.good;
}
