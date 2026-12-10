import { Request, Response, NextFunction } from 'express';
import { authenticate } from '../../middleware/auth';
import { validate } from '../../middleware/validate';
import { sendSuccess } from '../../lib/response';
import { buyGoalSchema, confirmPaySchema, moveSchema, payBackSchema, savePlanSchema } from './validation';
import * as allocation from './service';

export function registerRoutes(app: import('express').Router) {
  const handle =
    (run: (req: Request) => Promise<unknown>) =>
    async (req: Request, res: Response, next: NextFunction) => {
      try {
        sendSuccess(res, await run(req));
      } catch (err) {
        next(err);
      }
    };

  app.get('/api/v1/allocation', authenticate, handle((req) => allocation.getSummary(req.userId!)));
  app.put(
    '/api/v1/allocation',
    authenticate,
    validate(savePlanSchema),
    handle((req) => allocation.savePlan(req.userId!, req.body)),
  );
  app.post(
    '/api/v1/allocation/pay',
    authenticate,
    validate(confirmPaySchema),
    handle((req) => allocation.confirmPay(req.userId!, req.body)),
  );
  app.post(
    '/api/v1/allocation/moves',
    authenticate,
    validate(moveSchema),
    handle((req) => allocation.move(req.userId!, req.body)),
  );
  app.post(
    '/api/v1/allocation/goals/:id/bought',
    authenticate,
    validate(buyGoalSchema),
    handle((req) => allocation.buyGoal(req.userId!, req.params.id as string, req.body)),
  );
  app.put(
    '/api/v1/allocation/payback',
    authenticate,
    validate(payBackSchema),
    handle((req) => allocation.setPayBack(req.userId!, req.body.enabled)),
  );
}
