/**
 * Password rules, the same ones the app shows as a live checklist:
 * at least 8 characters, one uppercase letter, one lowercase letter, one number
 * and one special character, and no part of the user's name, the part of their
 * email before @ (when 3+ characters) or the service name. Compared in
 * lowercase, so "Juan123!" is rejected for user juan.
 */
export const PASSWORD_RULES = [
  { test: (pw: string) => pw.length >= 8, message: 'at least 8 characters' },
  { test: (pw: string) => /[A-Z]/.test(pw), message: 'one uppercase letter' },
  { test: (pw: string) => /[a-z]/.test(pw), message: 'one lowercase letter' },
  { test: (pw: string) => /[0-9]/.test(pw), message: 'one number' },
  { test: (pw: string) => /[^A-Za-z0-9]/.test(pw), message: 'one special character' },
] as const;

const SERVICE_WORDS = ['kasyaba'];

/** Words the password must not contain: name parts, email name, service. */
export function blockedWords(identity: { name?: string | null; email?: string | null }): string[] {
  const words = new Set<string>(SERVICE_WORDS);
  for (const part of (identity.name ?? '').toLowerCase().split(/\s+/)) {
    if (part.length >= 3) words.add(part);
  }
  const local = (identity.email ?? '').toLowerCase().split('@')[0] ?? '';
  if (local.length >= 3) words.add(local);
  return [...words];
}

/** The rules the password breaks, as short phrases. Empty when it is fine. */
export function passwordProblems(
  password: string,
  identity: { name?: string | null; email?: string | null } = {},
): string[] {
  const problems: string[] = PASSWORD_RULES.filter((rule) => !rule.test(password))
    .map((rule) => `Password needs ${rule.message}.`);
  const lower = password.toLowerCase();
  if (blockedWords(identity).some((word) => lower.includes(word))) {
    problems.push('Password must not contain your name, your email name or "kasyaba".');
  }
  return problems;
}
