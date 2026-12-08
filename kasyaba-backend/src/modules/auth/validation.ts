import { z } from 'zod';
import { PASSWORD_RULES, passwordProblems } from '../../lib/password-rules';

/** 8+ characters with upper and lowercase letters, a number and a symbol. */
const strongPassword = (label: string) => {
  let schema = z.string().max(128, `${label} must be at most 128 characters`);
  for (const rule of PASSWORD_RULES) {
    schema = schema.refine(rule.test, `${label} needs ${rule.message}`) as unknown as typeof schema;
  }
  return schema;
};

export const registerSchema = z.object({
  email: z
    .string()
    .email('Invalid email address')
    .max(254, 'Email address is too long')
    .transform((e) => e.toLowerCase()),
  password: strongPassword('Password'),
  displayName: z.string().min(1, 'Display name is required').max(100).optional(),
}).superRefine((input, ctx) => {
  // The character rules are reported above; this adds the name rule.
  const nameProblem = passwordProblems(input.password, {
    name: input.displayName,
    email: input.email,
  }).find((problem) => problem.includes('must not contain'));
  if (nameProblem) ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['password'], message: nameProblem });
});

export const loginSchema = z.object({
  email: z.string().email().max(254).transform((e) => e.toLowerCase()),
  password: z.string().min(1, 'Password is required').max(128),
  // Keeps an account that is waiting to be deleted.
  cancelDeletion: z.boolean().optional(),
});

export const googleAuthSchema = z.object({
  idToken: z.string().min(1, 'Google ID token is required').max(4096),
});

export const refreshSchema = z.object({
  refreshToken: z.string().min(1, 'Refresh token is required').max(512),
});

export const deleteAccountSchema = z.object({
  // Required when the account has a password; omitted for Google-only
  // accounts, where the active session is the confirmation.
  password: z.string().min(1).max(128).optional(),
});

export const forgotPasswordSchema = z.object({
  email: z
    .string()
    .email('Invalid email address')
    .max(254)
    .transform((e) => e.toLowerCase()),
});

export const verifyOtpSchema = z.object({
  email: z
    .string()
    .email('Invalid email address')
    .max(254)
    .transform((e) => e.toLowerCase()),
  otp: z
    .string()
    .trim()
    .regex(/^\d{6}$/, 'Verification code must be exactly 6 digits'),
});

export const resetPasswordSchema = z.object({
  email: z
    .string()
    .email('Invalid email address')
    .max(254)
    .transform((e) => e.toLowerCase())
    .optional(),
  token: z.string().min(1, 'Reset token is required').optional(),
  newPassword: strongPassword('Password'),
});

export const changePasswordSchema = z
  .object({
    currentPassword: z.string().min(1, 'Current password is required').max(128),
    newPassword: strongPassword('New password'),
  })
  .refine((data) => data.currentPassword !== data.newPassword, {
    message: 'New password must be different from your current password',
    path: ['newPassword'],
  });

const moneySchema = z
  .string()
  .regex(/^(?:0|[1-9]\d{0,11})(?:\.\d{1,2})?$/, 'Invalid amount format');

export const updateProfileSchema = z.object({
  displayName: z.string().trim().min(1).max(100).nullable().optional(),
  // A new sign-in email. Accounts with a password must also send it.
  email: z
    .string()
    .trim()
    .email('Invalid email address')
    .max(254)
    .transform((e) => e.toLowerCase())
    .optional(),
  currentPassword: z.string().min(1).max(128).optional(),
  // A small square photo as a data URL, or null to go back to the initial.
  avatarUrl: z
    .string()
    .max(200_000)
    .regex(/^data:image\/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$/, 'Invalid picture')
    .nullable()
    .optional(),
  salaryAmount: moneySchema.nullable().optional(),
  // daily, weekly, semi-monthly, bi-weekly or monthly. Free text is still read
  // for older app versions.
  paydayFrequency: z.string().trim().min(1).max(50).nullable().optional(),
  paydaySchedule: z.string().trim().min(1).max(100).nullable().optional(),
  // Daily (arawan) pay; salaryAmount then holds rate × workdays per week.
  dailyRate: moneySchema.nullable().optional(),
  workdaysPerWeek: z.number().int().min(1).max(7).nullable().optional(),
  incomeType: z.enum(['salary', 'allowance', 'other']).nullable().optional(),
  minimumBalanceThreshold: moneySchema.optional(),
});

export const restoreSchema = z
  .object({
    exportedAt: z.string().optional(),
    user: z.record(z.any()).optional(),
    financialAccounts: z.array(z.record(z.any())).optional(),
    expenseEntries: z.array(z.record(z.any())).optional(),
    incomeEntries: z.array(z.record(z.any())).optional(),
    transfers: z.array(z.record(z.any())).optional(),
    budgets: z.array(z.record(z.any())).optional(),
    savingsGoals: z.array(z.record(z.any())).optional(),
    billTemplates: z.array(z.record(z.any())).optional(),
    expenseCategories: z.array(z.record(z.any())).optional(),
  })
  .passthrough();

export type RegisterInput = z.infer<typeof registerSchema>;
export type LoginInput = z.infer<typeof loginSchema>;
export type GoogleAuthInput = z.infer<typeof googleAuthSchema>;
export type RefreshInput = z.infer<typeof refreshSchema>;
export type UpdateProfileInput = z.infer<typeof updateProfileSchema>;
export type RestoreInput = z.infer<typeof restoreSchema>;
export type ForgotPasswordInput = z.infer<typeof forgotPasswordSchema>;
export type VerifyOtpInput = z.infer<typeof verifyOtpSchema>;
export type ResetPasswordInput = z.infer<typeof resetPasswordSchema>;
export type ChangePasswordInput = z.infer<typeof changePasswordSchema>;
