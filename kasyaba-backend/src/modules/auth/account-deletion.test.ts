import * as argon2 from 'argon2';
import { prisma } from '../../config/database';
import { formatDeletionDate, purgeDueAccounts } from './account-deletion';
import { loginUser, registerUser } from './service';

const { db, tx } = vi.hoisted(() => {
  const many = () => ({ deleteMany: vi.fn() });
  const tx = {
    financialAlert: many(),
    financialSnapshot: many(),
    savingsContribution: many(),
    savingsGoal: many(),
    billInstance: many(),
    billTemplate: many(),
    budget: many(),
    accountTransfer: many(),
    incomeEntry: many(),
    expenseEntry: many(),
    financialAccount: many(),
    expenseCategory: many(),
    authSession: many(),
    user: { delete: vi.fn() },
  };
  const db = {
    user: { findUnique: vi.fn(), findMany: vi.fn(), update: vi.fn(), create: vi.fn() },
    authSession: { create: vi.fn(async () => ({ id: 'session-1' })) },
    $transaction: vi.fn(async (work: (client: typeof tx) => unknown) => work(tx)),
  };
  return { db, tx };
});

vi.mock('../../config/database', () => ({ prisma: db }));
vi.mock('../bills/service', () => ({ generateBillInstances: vi.fn() }));

const DAY = 86_400_000;
const PASSWORD = 'Abcdefgh12';
let passwordHash = '';

const account = (deletionScheduledAt: Date | null) => ({
  id: 'user-1',
  email: 'a@example.test',
  displayName: 'A',
  passwordHash,
  deletionScheduledAt,
});

describe('account deletion waiting period', () => {
  beforeAll(async () => {
    passwordHash = await argon2.hash(PASSWORD);
  });

  beforeEach(() => vi.clearAllMocks());

  const signIn = (extra: { cancelDeletion?: boolean; password?: string } = {}) =>
    loginUser({ email: 'a@example.test', password: PASSWORD, ...extra });

  it('refuses a sign-in until the user chooses to keep the account', async () => {
    const scheduled = new Date(Date.now() + 10 * DAY);
    db.user.findUnique.mockResolvedValueOnce(account(scheduled));

    await expect(signIn()).rejects.toMatchObject({
      statusCode: 403,
      code: 'ACCOUNT_PENDING_DELETION',
      fields: { deletionScheduledAt: scheduled.toISOString() },
    });
    expect(db.user.update).not.toHaveBeenCalled();
    expect(db.authSession.create).not.toHaveBeenCalled();
  });

  it('keeps the account when asked to', async () => {
    db.user.findUnique.mockResolvedValueOnce(account(new Date(Date.now() + 10 * DAY)));

    await expect(signIn({ cancelDeletion: true })).resolves.toHaveProperty('accessToken');
    expect(db.user.update).toHaveBeenCalledWith({
      where: { id: 'user-1' },
      data: { lastLoginAt: expect.any(Date), deletionScheduledAt: null },
    });
  });

  it('says nothing about the deletion to someone with the wrong password', async () => {
    db.user.findUnique.mockResolvedValueOnce(account(new Date(Date.now() + 10 * DAY)));

    await expect(signIn({ password: 'not-the-password', cancelDeletion: true })).rejects.toMatchObject({
      statusCode: 401,
      message: 'Invalid email or password',
    });
    expect(db.user.update).not.toHaveBeenCalled();
  });

  it('cannot be kept once the waiting period is over', async () => {
    db.user.findUnique.mockResolvedValueOnce(account(new Date(Date.now() - DAY)));

    await expect(signIn({ cancelDeletion: true })).rejects.toMatchObject({ statusCode: 401 });
    expect(tx.user.delete).toHaveBeenCalledWith({ where: { id: 'user-1' } });
    expect(db.authSession.create).not.toHaveBeenCalled();
  });

  it('blocks a new account with the same email during the wait', async () => {
    db.user.findUnique.mockResolvedValueOnce(account(new Date(Date.now() + 10 * DAY)));

    await expect(
      registerUser({ email: 'a@example.test', password: PASSWORD, displayName: 'A' }),
    ).rejects.toMatchObject({ statusCode: 409, code: 'ACCOUNT_PENDING_DELETION' });
    expect(db.user.create).not.toHaveBeenCalled();
    expect(tx.user.delete).not.toHaveBeenCalled();
  });

  it('still says an active email is taken', async () => {
    db.user.findUnique.mockResolvedValueOnce(account(null));

    await expect(
      registerUser({ email: 'a@example.test', password: PASSWORD, displayName: 'A' }),
    ).rejects.toMatchObject({ statusCode: 409, code: 'CONFLICT' });
  });

  it('frees the email once the wait is over', async () => {
    db.user.findUnique.mockResolvedValueOnce(account(new Date(Date.now() - DAY)));
    db.user.create.mockResolvedValueOnce({ id: 'user-2', email: 'a@example.test', displayName: 'A' });

    await expect(
      registerUser({ email: 'a@example.test', password: PASSWORD, displayName: 'A' }),
    ).resolves.toHaveProperty('accessToken');
    expect(tx.user.delete).toHaveBeenCalledWith({ where: { id: 'user-1' } });
  });

  it('removes only accounts whose wait is over, and skips one just kept', async () => {
    const now = new Date('2026-12-30T00:00:00Z');
    db.user.findMany.mockResolvedValueOnce([{ id: 'due' }, { id: 'kept' }]);
    db.user.findUnique
      .mockResolvedValueOnce({ deletionScheduledAt: new Date('2026-12-29T00:00:00Z') })
      .mockResolvedValueOnce({ deletionScheduledAt: null });

    await expect(purgeDueAccounts(now)).resolves.toBe(1);

    expect(db.user.findMany).toHaveBeenCalledWith(
      expect.objectContaining({ where: { deletionScheduledAt: { lte: now } } }),
    );
    expect(tx.user.delete).toHaveBeenCalledTimes(1);
    expect(tx.user.delete).toHaveBeenCalledWith({ where: { id: 'due' } });
    expect(tx.expenseEntry.deleteMany).toHaveBeenCalledWith({ where: { userId: 'due' } });
    expect(prisma.user.update).not.toHaveBeenCalled();
  });

  it('writes the date as people in the Philippines would read it', () => {
    expect(formatDeletionDate(new Date('2026-12-29T17:00:00Z'))).toBe('December 30, 2026');
  });
});
