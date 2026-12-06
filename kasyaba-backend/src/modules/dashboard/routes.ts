import { Request, Response, NextFunction } from 'express';
import { authenticate } from '../../middleware/auth';
import * as dashboardService from './service';
import { getForecastInsights } from '../forecasting/insights';
import { getProjection } from '../forecasting/projection-service';
import { projectionQuerySchema } from '../forecasting/projection-validation';
import { sendSuccess } from '../../lib/response';
import { validate } from '../../middleware/validate';
import { z } from 'zod';

const dashboardQuerySchema = z.object({
  period: z.enum(['month']).default('month'),
});

export function registerRoutes(app: import('express').Router) {
  app.get('/api/v1/dashboard', authenticate, validate(dashboardQuerySchema, 'query'), async (req: Request, res: Response, next: NextFunction) => {
    try {
      const period = (req.query.period as string) || 'month';
      const dashboard = await dashboardService.getDashboard(req.userId!, period);
      sendSuccess(res, dashboard);
    } catch (err) { next(err); }
  });

  app.get('/api/v1/forecasting/insights', authenticate, async (req: Request, res: Response, next: NextFunction) => {
    try {
      sendSuccess(res, await getForecastInsights(req.userId!));
    } catch (err) { next(err); }
  });

  // The rest of this month and the next 12, with this month's money left after
  // expenses and obligations.
  app.get('/api/v1/forecasting/projection', authenticate, validate(projectionQuerySchema, 'query'), async (req: Request, res: Response, next: NextFunction) => {
    try {
      sendSuccess(res, await getProjection(req.userId!, req.query as any));
    } catch (err) { next(err); }
  });
}
