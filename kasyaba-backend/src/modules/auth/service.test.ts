import * as argon2 from "argon2";
import { deleteAccount, exportUserData, restoreUserData, updateProfile } from "./service";
import { generateBillInstances } from "../bills/service";
import { prisma } from "../../config/database";

const DUMMY_HASH =
  "$argon2id$v=19$m=65536,t=3,p=4$GKmewFZOWrSFYExcVutlVg$hk8T97esnJfp9LNr4FFLdbAsDKMYCEIdNwYwowSSAEs";

const { txMocks } = vi.hoisted(() => ({
  txMocks: {
    financialAlert: { deleteMany: vi.fn() },
    financialSnapshot: { deleteMany: vi.fn() },
    savingsContribution: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    savingsGoal: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    billInstance: { deleteMany: vi.fn() },
    billTemplate: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    budget: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    accountTransfer: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    incomeEntry: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    expenseEntry: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    financialAccount: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    expenseCategory: { deleteMany: vi.fn(), upsert: vi.fn(), findMany: vi.fn(async () => []) },
    allocationPlan: { count: vi.fn(async () => 0), findMany: vi.fn(async () => []), create: vi.fn() },
    bucketMove: { findMany: vi.fn(async () => []), create: vi.fn(), update: vi.fn(), deleteMany: vi.fn() },
    authSession: { deleteMany: vi.fn() },
    user: { delete: vi.fn(), update: vi.fn() },
  },
}));

vi.mock("../bills/service", () => ({
  generateBillInstances: vi.fn(),
}));

vi.mock("../../config/database", () => ({
  prisma: {
    user: {
      findUnique: vi.fn(),
      delete: vi.fn(),
      update: vi.fn(),
    },
    authSession: {
      updateMany: vi.fn(),
    },
    expenseCategory: {
      deleteMany: vi.fn(),
    },
    $transaction: vi.fn(async (work) =>
      Array.isArray(work) ? Promise.all(work) : work(txMocks),
    ),
  },
}));

describe("Auth Service - Account Management", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.mocked(generateBillInstances).mockResolvedValue(0);
  });

  describe("deleteAccount", () => {
    it("throws NotFoundError if user does not exist", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce(null);
      await expect(deleteAccount("non-existent-id")).rejects.toThrow(
        "User not found",
      );
    });

    it("only schedules deletion, 30 days ahead, and signs out everywhere", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);
      const before = Date.now();

      const { deletionScheduledAt } = await deleteAccount("user-123");

      const days = (Date.parse(deletionScheduledAt) - before) / 86_400_000;
      expect(days).toBeGreaterThanOrEqual(30);
      expect(days).toBeLessThan(30.001);
      expect(prisma.user.update).toHaveBeenCalledWith({
        where: { id: "user-123" },
        data: { deletionScheduledAt: new Date(deletionScheduledAt) },
      });
      expect(prisma.authSession.updateMany).toHaveBeenCalledOnce();
      // Nothing is removed yet.
      expect(prisma.user.delete).not.toHaveBeenCalled();
      expect(txMocks.user.delete).not.toHaveBeenCalled();
      expect(txMocks.expenseEntry.deleteMany).not.toHaveBeenCalled();
    });

    it("asking again keeps the first date", async () => {
      const first = new Date("2026-12-01T00:00:00Z");
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
        deletionScheduledAt: first,
      } as never);

      await expect(deleteAccount("user-123")).resolves.toEqual({
        deletionScheduledAt: first.toISOString(),
      });
    });

    it("requires password confirmation when the account has a password", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
        passwordHash: DUMMY_HASH,
      } as never);
      await expect(deleteAccount("user-123")).rejects.toThrow(
        "Password confirmation is required",
      );
    });

    it("rejects an incorrect confirmation password", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
        passwordHash: DUMMY_HASH,
      } as never);
      await expect(deleteAccount("user-123", "wrong-password")).rejects.toThrow(
        "Incorrect password",
      );
    });

    it("schedules deletion when the correct password is supplied", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
        passwordHash: DUMMY_HASH,
      } as never);
      await expect(
        deleteAccount("user-123", "kasyaba-timing-equalization-dummy"),
      ).resolves.toHaveProperty("deletionScheduledAt");
    });
  });

  describe("exportUserData", () => {
    it("throws NotFoundError if user does not exist", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce(null);
      await expect(exportUserData("non-existent-id")).rejects.toThrow(
        "User not found",
      );
    });

    it("exports all financial records without passwordHash", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
        email: "test@kasyaba.app",
        displayName: "Test User",
        financialAccounts: [],
        incomeEntries: [],
        expenseEntries: [],
        budgets: [],
        savingsGoals: [],
        billTemplates: [],
        billInstances: [],
        financialSnapshots: [],
        financialAlerts: [],
      } as never);

      const result = await exportUserData("user-123");
      expect(result.exportedAt).toBeDefined();
      expect(result.user.email).toBe("test@kasyaba.app");
      expect(result.user).not.toHaveProperty("passwordHash");
    });
  });

  describe("restoreUserData", () => {
    it("restores user records and returns counts", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);

      const result = await restoreUserData("user-123", {
        user: {
          salaryAmount: "50000",
          financialAccounts: [{ id: "acc-1", name: "BDO" }],
          expenseEntries: [
            { id: "exp-1", amount: 500, accountId: "acc-1", categoryId: "cat-1" },
          ],
        },
      });

      expect(result.restoredAt).toBeDefined();
      expect(result.counts.accounts).toBe(1);
      expect(result.counts.expenses).toBe(1);
    });

    it("restores a global budget whose categoryId is null", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);

      const result = await restoreUserData("user-123", {
        user: {
          budgets: [
            {
              id: "budget-1",
              categoryId: null,
              amount: 5000,
              startsOn: "2026-03-01T00:00:00.000Z",
            },
          ],
        },
      });

      expect(result.counts.budgets).toBe(1);
      expect(txMocks.budget.upsert).toHaveBeenCalledWith(
        expect.objectContaining({
          where: { id: "budget-1" },
          update: expect.objectContaining({
            categoryId: null,
            amount: 5000,
          }),
          create: expect.objectContaining({
            id: "budget-1",
            userId: "user-123",
            categoryId: null,
            amount: 5000,
          }),
        }),
      );
    });

    it("restores contributions nested under their restored goal", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);

      const result = await restoreUserData("user-123", {
        user: {
          savingsGoals: [
            {
              id: "goal-1",
              name: "Emergency Fund",
              targetAmount: 100000,
              contributions: [
                {
                  id: "contrib-1",
                  goalId: "goal-1",
                  amount: 2500,
                  contributedAt: "2026-03-05T00:00:00.000Z",
                  notes: "Payday deposit",
                },
              ],
            },
          ],
        },
      });

      expect(result.counts.goals).toBe(1);
      expect(result.counts.contributions).toBe(1);
      expect(txMocks.savingsContribution.upsert).toHaveBeenCalledWith(
        expect.objectContaining({
          where: { id: "contrib-1" },
          update: expect.objectContaining({
            userId: "user-123",
            goalId: "goal-1",
            amount: 2500,
            notes: "Payday deposit",
          }),
          create: expect.objectContaining({
            id: "contrib-1",
            userId: "user-123",
            goalId: "goal-1",
            amount: 2500,
            notes: "Payday deposit",
          }),
        }),
      );

      const upsert = txMocks.savingsContribution.upsert.mock.calls[0][0];
      expect(upsert.update.contributedAt.toISOString()).toBe(
        "2026-03-05T00:00:00.000Z",
      );
      expect(upsert.create.createdAt.toISOString()).toBe(
        "2026-03-05T00:00:00.000Z",
      );
    });

    it("skips contributions whose goal was not restored for this user", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);

      const result = await restoreUserData("user-123", {
        user: {
          savingsGoals: [],
          savingsContributions: [
            {
              id: "contrib-orphan",
              goalId: "goal-from-another-user",
              amount: 100,
            },
          ],
        },
      });

      expect(result.counts.contributions).toBe(0);
      expect(txMocks.savingsContribution.upsert).not.toHaveBeenCalled();
    });

    it("derives a monthly bill anchor from startsOn when dayOfMonth is null", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);

      const result = await restoreUserData("user-123", {
        user: {
          billTemplates: [
            {
              id: "bill-monthly",
              name: "Electricity",
              defaultAmount: 1500,
              recurrence: "monthly",
              dayOfMonth: null,
              startsOn: "2026-03-17T08:30:00.000Z",
              isActive: true,
            },
          ],
        },
      });

      expect(result.counts.bills).toBe(1);
      const upsert = txMocks.billTemplate.upsert.mock.calls[0][0];
      expect(upsert.update.dayOfMonth).toBe(17);
      expect(upsert.create.dayOfMonth).toBe(17);
    });

    it("restores a weekly bill's explicit dayOfWeek and round-trips its schedule fields", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);

      await restoreUserData("user-123", {
        user: {
          billTemplates: [
            {
              id: "bill-weekly",
              name: "Gym",
              defaultAmount: 500,
              recurrence: "weekly",
              dayOfWeek: 5,
              startsOn: "2026-11-18T00:00:00.000Z",
              endsOn: "2027-06-30T00:00:00.000Z",
              reminderLeadDays: 3,
              isActive: true,
            },
          ],
        },
      });

      const upsert = txMocks.billTemplate.upsert.mock.calls[0][0];
      expect(upsert.update.dayOfWeek).toBe(5);
      expect(upsert.create.dayOfWeek).toBe(5);
      expect(upsert.create.endsOn.toISOString()).toBe(
        "2027-06-30T00:00:00.000Z",
      );
      expect(upsert.create.reminderLeadDays).toBe(3);
    });

    it("derives a weekly bill dayOfWeek from startsOn when it is missing", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);

      await restoreUserData("user-123", {
        user: {
          billTemplates: [
            {
              id: "bill-weekly-derived",
              name: "Gym",
              defaultAmount: 500,
              recurrence: "weekly",
              dayOfWeek: null,
              startsOn: "2026-11-18T00:00:00.000Z",
            },
          ],
        },
      });

      const upsert = txMocks.billTemplate.upsert.mock.calls[0][0];
      expect(upsert.update.dayOfWeek).toBe(3);
      expect(upsert.create.dayOfWeek).toBe(3);
    });

    it("generates bill instances after a successful restore", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({
        id: "user-123",
      } as never);

      await restoreUserData("user-123", {
        user: {
          billTemplates: [
            {
              id: "bill-1",
              name: "Water",
              defaultAmount: 800,
              recurrence: "monthly",
              startsOn: "2026-03-10T00:00:00.000Z",
            },
          ],
        },
      });

      expect(generateBillInstances).toHaveBeenCalledOnce();
      expect(generateBillInstances).toHaveBeenCalledWith("user-123");
    });
  });

  describe("updateProfile", () => {
    const saved = {
      id: "user-123",
      email: "new@kasyaba.app",
      displayName: "Juan",
      avatarUrl: null,
      passwordHash: null,
    };

    it("changes the name and picture without asking for a password", async () => {
      vi.mocked(prisma.user.update).mockResolvedValueOnce(saved as never);
      await updateProfile("user-123", {
        displayName: "Juan",
        avatarUrl: "data:image/jpeg;base64,AAAA",
      });
      expect(prisma.user.findUnique).not.toHaveBeenCalled();
      const data = vi.mocked(prisma.user.update).mock.calls[0][0].data;
      expect(data.displayName).toBe("Juan");
      expect(data.avatarUrl).toBe("data:image/jpeg;base64,AAAA");
    });

    it("removes the picture with null", async () => {
      vi.mocked(prisma.user.update).mockResolvedValueOnce(saved as never);
      await updateProfile("user-123", { avatarUrl: null });
      expect(vi.mocked(prisma.user.update).mock.calls[0][0].data.avatarUrl).toBeNull();
    });

    it("changes the email when the password is right and the email is free", async () => {
      const hash = await argon2.hash("Password123!");
      vi.mocked(prisma.user.findUnique)
        .mockResolvedValueOnce({ id: "user-123", email: "old@kasyaba.app", passwordHash: hash, googleSubject: null } as never)
        .mockResolvedValueOnce(null);
      vi.mocked(prisma.user.update).mockResolvedValueOnce(saved as never);
      await updateProfile("user-123", { email: "new@kasyaba.app", currentPassword: "Password123!" });
      expect(vi.mocked(prisma.user.update).mock.calls[0][0].data.email).toBe("new@kasyaba.app");
    });

    it("asks for the password before changing the email", async () => {
      const hash = await argon2.hash("Password123!");
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({ id: "user-123", email: "old@kasyaba.app", passwordHash: hash, googleSubject: null } as never);
      await expect(updateProfile("user-123", { email: "new@kasyaba.app" })).rejects.toThrow("Enter your password");
      expect(prisma.user.update).not.toHaveBeenCalled();
    });

    it("rejects a wrong password", async () => {
      const hash = await argon2.hash("Password123!");
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({ id: "user-123", email: "old@kasyaba.app", passwordHash: hash, googleSubject: null } as never);
      await expect(updateProfile("user-123", { email: "new@kasyaba.app", currentPassword: "nope" })).rejects.toThrow("Incorrect password");
      expect(prisma.user.update).not.toHaveBeenCalled();
    });

    it("rejects an email that another account uses", async () => {
      const hash = await argon2.hash("Password123!");
      vi.mocked(prisma.user.findUnique)
        .mockResolvedValueOnce({ id: "user-123", email: "old@kasyaba.app", passwordHash: hash, googleSubject: null } as never)
        .mockResolvedValueOnce({ id: "other" } as never);
      await expect(updateProfile("user-123", { email: "new@kasyaba.app", currentPassword: "Password123!" })).rejects.toThrow("already used");
      expect(prisma.user.update).not.toHaveBeenCalled();
    });

    it("leaves a Google account's email alone", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({ id: "user-123", email: "old@kasyaba.app", passwordHash: null, googleSubject: "g-1" } as never);
      await expect(updateProfile("user-123", { email: "new@kasyaba.app" })).rejects.toThrow("Google");
      expect(prisma.user.update).not.toHaveBeenCalled();
    });

    it("does nothing about the email when it is the same one", async () => {
      vi.mocked(prisma.user.findUnique).mockResolvedValueOnce({ id: "user-123", email: "old@kasyaba.app", passwordHash: "x", googleSubject: null } as never);
      vi.mocked(prisma.user.update).mockResolvedValueOnce(saved as never);
      await updateProfile("user-123", { email: "old@kasyaba.app" });
      expect(vi.mocked(prisma.user.update).mock.calls[0][0].data.email).toBeUndefined();
    });
  });
});
