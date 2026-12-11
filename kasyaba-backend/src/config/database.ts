import { PrismaClient } from '@prisma/client';

/**
 * Pool routing for Supabase (per Supabase's recommended layout):
 *
 * - Runtime traffic (the long-running API/worker clients) uses
 *   DATABASE_URL. On the server this is the session pooler (5432), without
 *   `pgbouncer=true`: in transaction mode each query took four round trips
 *   to the database instead of one (333 ms against 83 ms, 2026-12-12). The
 *   session pooler has 15 clients in all, so keep `connection_limit` small
 *   enough that the API and worker together stay well under it.
 *
 * - DIRECT_URL (the session pooler / direct endpoint, 5432) stays reserved
 *   for migrations and managed jobs. It previously took precedence here,
 *   which routed all app traffic through the 15-client session pooler and
 *   caused EMAXCONNSESSION saturation when the API and worker ran together.
 */
const runtimeUrl = process.env.DATABASE_URL || process.env.DIRECT_URL;

function withPoolLimit(url: string | undefined, limit: string): string | undefined {
  if (!url) return url;
  try {
    const parsed = new URL(url);
    // Supabase's shared pooler caps concurrent clients (15). Keep the
    // Prisma pool well under it and fail fast with a bounded wait instead
    // of hanging when the cap is momentarily reached.
    if (!parsed.searchParams.has('connection_limit')) {
      parsed.searchParams.set('connection_limit', limit);
    }
    if (!parsed.searchParams.has('pool_timeout')) {
      parsed.searchParams.set('pool_timeout', '15');
    }
    return parsed.toString();
  } catch {
    return url;
  }
}

export const prisma = new PrismaClient({
  datasources: { db: { url: withPoolLimit(runtimeUrl, '4') ?? undefined } },
});
