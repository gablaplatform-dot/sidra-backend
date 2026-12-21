import { Router } from "express";
import Joi from "joi";

import { requireAuth, optionalAuth, requirePermission } from "../middlewares/auth.middleware.js";
import { validate } from "../middlewares/validate.middleware.js";
import { Roles } from "../constants/enums.js";
import { RewardedCoinsService } from "../services/rewardedCoins.service.js";

export const buildPaymentRoutes = ({ paymentController, rewardedCoins = new RewardedCoinsService() }) => {
  const router = Router();
  const id = Joi.string().trim().min(1).max(64);
  const money = Joi.alternatives().try(Joi.number().min(0), Joi.string().pattern(/^\d+(\.\d{1,2})?$/));
  const note = Joi.string().trim().max(2000).allow(null).optional();
  const phone = Joi.string().trim().min(6).max(20).required();

  const signedIn = requireAuth([Roles.USER, Roles.PROVIDER, Roles.DRIVER, Roles.BUS_OPERATOR, Roles.ADMIN]);
  const listingParam = validate(Joi.object({ listingId: id.required() }), "params");
  router.get("/coins", signedIn, paymentController.getCoinWallet);
  const rewardHandler = (run) => async (req, res, next) => {
    res.set("Cache-Control", "no-store");
    try {
      const data = await run(req);
      if (data === undefined) res.status(200).type("text").send("OK");
      else res.json({ data });
    } catch (error) { next(error); }
  };
  router.get("/coins/ad-rewards", signedIn, rewardHandler((req) => rewardedCoins.offer(req.user.id)));
  router.post("/coins/ad-rewards", signedIn, rewardHandler((req) => rewardedCoins.begin(req.user.id)));
  router.get("/coins/ad-rewards/:intent", signedIn, rewardHandler((req) => rewardedCoins.status(req.user.id, req.params.intent)));
  router.get("/webhooks/admob/reward", rewardHandler((req) => rewardedCoins.receive(req.originalUrl)));
  router.get("/coins/rentals/:listingId", signedIn, listingParam, paymentController.quoteRentalPreview);
  router.post(
    "/coins/rentals/:listingId", signedIn, listingParam,
    validate(Joi.object({ expectedCost: Joi.number().integer().min(0).max(1000).required() })),
    paymentController.openRentalPreview
  );
  router.post(
    "/coins/topups", signedIn,
    validate(Joi.object({
      phone,
      coins: Joi.number().integer().min(1).max(1000).required(),
      expectedRateUgx: Joi.number().integer().min(1).max(100000).required(),
      requestId: Joi.string().guid({ version: "uuidv4" }).required()
    })),
    paymentController.beginCoinTopup
  );

  router.post(
    "/subscriptions/activate",
    requireAuth([Roles.PROVIDER]),
    validate(Joi.object({ phone })),
    paymentController.activateSubscription
  );

  router.get("/subscription", requireAuth([Roles.PROVIDER]), paymentController.getMySubscription);

  // Unlocking a provider's contact doesn't require an account — anyone can pay by mobile money
  // anonymously. optionalAuth still attaches actorUserId when a session is present, so logged-in
  // customers get the "already unlocked" convenience on return visits; anonymous ones don't.
  router.post(
    "/contacts/unlock",
    optionalAuth(),
    // `phone` is only actually required when unlocking isn't free - PaymentService#unlockContact
    // enforces that once it knows whether a real charge applies.
    validate(Joi.object({ providerId: id.required(), phone: phone.optional() })),
    paymentController.unlockContact
  );

  // Paying happens after the seller / provider has approved: see PaymentService#payOrder and #payServiceBooking.
  router.post(
    "/orders/:orderId/pay",
    requireAuth([Roles.USER, Roles.PROVIDER]),
    validate(Joi.object({ phone })),
    paymentController.payOrder
  );

  router.post(
    "/bookings/:bookingId/pay",
    requireAuth([Roles.USER, Roles.PROVIDER]),
    validate(Joi.object({ phone })),
    paymentController.payBooking
  );

  // Also polled by anonymous contact-unlock payments — see optionalAuth note above. The
  // transaction id is an unguessable cuid, and the service matches it against the exact
  // (possibly null) userId that created it, so this stays scoped to the poller's own payment.
  router.get(
    "/transactions/:transactionId/status",
    optionalAuth(),
    validate(Joi.object({ transactionId: id.required() }), "params"),
    paymentController.getTransactionStatus
  );

  // Public mobile money gateway webhooks — no user session, verified against a matching
  // transaction record instead (see PaymentService#handleMobileMoneySuccess/Failed).
  router.post("/webhooks/mobilemoney/success", paymentController.mobileMoneySuccessWebhook);
  router.post("/webhooks/mobilemoney/failed", paymentController.mobileMoneyFailedWebhook);

  router.get("/wallet", requireAuth([Roles.PROVIDER]), paymentController.getMyWallet);

  router.get(
    "/transactions",
    requireAuth([Roles.PROVIDER]),
    validate(
      Joi.object({
        page: Joi.number().integer().min(1).optional(),
        limit: Joi.number().integer().min(1).max(200).optional(),
        status: Joi.string().trim().max(40).optional(),
        type: Joi.string().trim().max(40).optional()
      }),
      "query"
    ),
    paymentController.listMyTransactions
  );

  router.get(
    "/withdrawals",
    requireAuth([Roles.PROVIDER]),
    validate(
      Joi.object({
        page: Joi.number().integer().min(1).optional(),
        limit: Joi.number().integer().min(1).max(100).optional()
      }),
      "query"
    ),
    paymentController.listMyWithdrawals
  );

  router.post(
    "/withdrawals",
    requireAuth([Roles.PROVIDER]),
    validate(Joi.object({ amount: money.required(), note })),
    paymentController.requestWithdrawal
  );

  router.post(
    "/admin/withdrawals/:withdrawalRequestId/approve",
    requireAuth([Roles.ADMIN]), requirePermission("wallets"),
    validate(Joi.object({ withdrawalRequestId: id.required() }), "params"),
    validate(Joi.object({ note })),
    paymentController.adminApproveWithdrawal
  );

  router.post(
    "/admin/withdrawals/:withdrawalRequestId/reject",
    requireAuth([Roles.ADMIN]), requirePermission("wallets"),
    validate(Joi.object({ withdrawalRequestId: id.required() }), "params"),
    validate(Joi.object({ note })),
    paymentController.adminRejectWithdrawal
  );

  router.post(
    "/admin/withdrawals/:withdrawalRequestId/mark-paid",
    requireAuth([Roles.ADMIN]), requirePermission("wallets"),
    validate(Joi.object({ withdrawalRequestId: id.required() }), "params"),
    validate(Joi.object({ note })),
    paymentController.adminMarkWithdrawalPaid
  );

  return router;
};
