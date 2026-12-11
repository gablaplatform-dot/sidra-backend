import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { randomUUID } from "node:crypto";
import { once } from "node:events";

test("rental preview credits and mobile-money top-ups settle exactly once", async () => {
  const directory = await mkdtemp(join(tmpdir(), "gabla-coins-"));
  const previousDatabase = process.env.DATABASE_URL;
  const previousSecret = process.env.JWT_SECRET;
  process.env.JWT_SECRET = "rental-coins-isolated-test";
  let server;
  process.env.DATABASE_URL = `file:${join(directory, "test.db")}`;
  const { prisma } = await import("../src/config/db.js");
  try {
    for (const script of ["sqlite-push.js", "create-renting-category.mjs"]) {
      execFileSync(process.execPath, [fileURLToPath(new URL("../scripts/" + script, import.meta.url))]);
    }
    const { PaymentService } = await import("../src/services/payment.service.js");
    const { ListingService } = await import("../src/services/listing.service.js");
    const { AdminSettingsService } = await import("../src/services/adminSettings.service.js");
    const config = new AdminSettingsService();
    await config.updateGlobal({ starterCoins: 2, coinRateUgx: 100, rentalPreviewCoins: 1 });
    const prompts = [];
    const payouts = [];
    let payoutError;
    const payments = new PaymentService({
      mobileMoneyService: {
        initiateDeposit: async (input) => prompts.push(input),
        initiateWithdrawal: async (input) => {
          payouts.push(input);
          if (payoutError) throw payoutError;
        }
      }
    });
    const coins = payments.coinWallet;
    const listings = new ListingService();
    const category = await prisma.serviceCategory.findFirstOrThrow({ where: { name: "Renting" } });
    const buyer = await prisma.user.create({ data: { name: "Buyer", role: "user" } });
    const owner = await prisma.user.create({ data: { name: "Owner", role: "provider" } });
    const provider = await prisma.provider.create({
      data: { userId: owner.id, businessName: "Fixture", isApproved: true, moderationStatus: "approved" }
    });
    const homes = await Promise.all(
      ["One", "Two", "Three"].map((name) => prisma.serviceProduct.create({
        data: {
          name, type: "service", status: "approved",
          providerId: provider.id, serviceCategoryId: category.id,
          description: "Full rental details", price: 600000,
          customFields: { neighbourhood: "Ntinda", deposit: 600000 },
          lat: 0.3427, lng: 32.5876,
          media: { imageUrl: "https://example.test/cover.jpg", gallery: ["https://example.test/extra.jpg"] }
        }
      }))
    );
    const [one, two, three] = homes;
    assert.equal((await coins.getWallet(buyer.id)).balance, 2);
    assert.equal((await coins.getWallet(buyer.id)).balance, 2);
    assert.equal((await listings.getPublicListing({ listingId: one.id })).description, null);
    assert.equal((await listings.getPublicListing({ listingId: one.id, viewerId: owner.id })).description, one.description);
    const summary = await listings.publicCoinPreviews(await listings.searchRentals({}));
    assert.equal(summary.items.length, 3);
    assert.equal(summary.items[0].media.gallery.length, 0);
    assert.ok(summary.items.every((item) => item.customFields.deposit === undefined));

    await assert.rejects(coins.openPreview(buyer.id, one.id, 2), { code: "COIN_PRICE_CHANGED" });
    const claims = await Promise.all([
      coins.openPreview(buyer.id, one.id, 1),
      coins.openPreview(buyer.id, one.id, 1)
    ]);
    assert.deepEqual(claims.map((claim) => claim.spent).sort(), [0, 1]);
    assert.equal((await listings.getPublicListing({ listingId: one.id, viewerId: buyer.id })).description, one.description);
    assert.equal((await coins.openPreview(buyer.id, two.id, 1)).balance, 0);
    await assert.rejects(coins.openPreview(buyer.id, three.id, 1), { code: "INSUFFICIENT_COINS" });
    assert.equal((await coins.quotePreview(buyer.id, three.id)).unlocked, false);
    assert.equal((await coins.openPreview(owner.id, one.id, 1)).spent, 0);

    const { buildApp } = await import("../src/app.js");
    const { env } = await import("../src/config/env.js");
    const { signAccessToken } = await import("../src/utils/jwt.js");
    const token = signAccessToken({
      payload: { sub: buyer.id, role: "user" }, secret: env.jwtSecret, issuer: env.jwtIssuer, ttlSeconds: 300
    });
    server = buildApp().listen(0, "127.0.0.1");
    await once(server, "listening");
    const base = `http://127.0.0.1:${server.address().port}/api/v1`;
    const headers = { Authorization: `Bearer ${token}` };
    assert.equal((await fetch(base + "/payments/coins")).status, 401);
    const walletResponse = await fetch(base + "/payments/coins", { headers });
    assert.equal(walletResponse.status, 200);
    assert.equal((await walletResponse.json()).data.balance, 0);
    const openedResponse = await fetch(base + "/listings/" + one.id, { headers });
    assert.equal((await openedResponse.json()).data.description, one.description);
    assert.equal(openedResponse.headers.get("cache-control"), "private, no-store");
    const lockedResponse = await fetch(base + "/listings/" + three.id, { headers });
    assert.equal((await lockedResponse.json()).data.description, null);

    const request = { userId: buyer.id, coins: 10, phone: "0700000000", expectedRateUgx: 100, requestId: randomUUID() };
    await assert.rejects(payments.beginCoinTopup({ ...request, expectedRateUgx: 90 }), { code: "COIN_PRICE_CHANGED" });
    const charge = await payments.beginCoinTopup(request);
    assert.equal((await payments.beginCoinTopup(request)).transactionId, charge.transactionId);
    assert.equal(prompts.length, 1);
    assert.equal(prompts[0].amount, 1000);
    assert.equal((await coins.getWallet(buyer.id)).balance, 0);
    await config.updateGlobal({ coinRateUgx: 200 });
    const callback = { external_ref: prompts[0].reference, amount: 1000 };
    await assert.rejects(payments.handleMobileMoneySuccess(callback), { code: "WEBHOOK_FORBIDDEN" });
    await payments.handleMobileMoneySuccess(callback, { verified: true });
    await payments.handleMobileMoneySuccess(callback, { verified: true });
    assert.equal((await coins.getWallet(buyer.id)).balance, 10);

    const held = await payments.beginCoinTopup({ ...request, expectedRateUgx: 200, requestId: randomUUID() });
    await payments.handleMobileMoneySuccess({ external_ref: prompts[1].reference, amount: 1900 }, { verified: true });
    assert.equal((await coins.getWallet(buyer.id)).balance, 10);
    const status = await payments.getTransactionStatus({ actorUserId: buyer.id, transactionId: held.transactionId });
    assert.equal(status.status, "review");

    const { AdminService } = await import("../src/services/admin.service.js");
    const admin = new AdminService({ paymentService: payments });
    const role = await prisma.adminRole.create({ data: { key: "finance", name: "Finance", permissions: ["wallets"] } });
    const adminUser = await prisma.user.create({ data: { name: "Finance Admin", role: "admin", adminRoleId: role.id } });
    const adminToken = signAccessToken({
      payload: { sub: adminUser.id, role: "admin" }, secret: env.jwtSecret, issuer: env.jwtIssuer, ttlSeconds: 300
    });
    const adminHeaders = { Authorization: `Bearer ${adminToken}` };
    const coinsRow = async () => (await payments.getPlatformRevenueByType()).byType.find((row) => row.type === "coin_topup");
    assert.deepEqual(await coinsRow(), { type: "coin_topup", earned: "1000", withdrawn: "0", reserved: "0", available: "1000" });
    assert.equal((await payments.getPlatformWallet()).balance, "1000");
    const topupRows = await admin.listPlatformWalletTransactions({ type: "coin_topup" });
    assert.equal(topupRows.items.length, 2);
    assert.ok(topupRows.items.every((row) => row.account.name === buyer.name));
    assert.equal(topupRows.items.find((row) => row.id === held.transactionId).status, "review");
    assert.ok(topupRows.items.find((row) => row.id === charge.transactionId).coinSettledAt);
    assert.deepEqual((await admin.listPlatformWalletTransactions({ type: "coin_topup", status: "completed" })).items.map((row) => row.id), [charge.transactionId]);
    assert.deepEqual((await admin.listPlatformWalletTransactions({ status: "review" })).items.map((row) => row.id), [held.transactionId]);

    const payout = { adminUserId: adminUser.id, phone: "0700000000", type: "coin_topup" };
    await assert.rejects(payments.platformWithdraw({ ...payout, amount: 1001 }), { code: "INSUFFICIENT_FUNDS" });
    await assert.rejects(payments.platformWithdraw({ ...payout, amount: 1.25 }), { code: "INVALID_AMOUNT" });
    await payments.platformWithdraw({ ...payout, amount: 400 });
    await payments.walletService.creditBalance({ providerId: null, amountDec: 200 });
    await payments.platformWithdraw({ ...payout, type: undefined, amount: 300 });
    assert.equal((await coinsRow()).available, "500");

    payoutError = Object.assign(new Error("Gateway timeout"), { details: { ambiguous: true } });
    await assert.rejects(payments.platformWithdraw({ ...payout, amount: 400 }), { code: "PAYOUT_OUTCOME_UNKNOWN" });
    assert.equal((await coinsRow()).reserved, "400");
    await assert.rejects(payments.platformWithdraw({ ...payout, amount: 101 }), { code: "INSUFFICIENT_FUNDS" });
    assert.equal(payouts.length, 3);

    const reportUrl = base + "/admin/platform-wallet/coin-recharges?days=7";
    assert.equal((await fetch(reportUrl, { headers })).status, 403);
    const reportResponse = await fetch(reportUrl, { headers: adminHeaders });
    assert.equal(reportResponse.status, 200);
    const { data: report } = await reportResponse.json();
    assert.equal(report.series.length, 7);
    assert.equal(report.rechargedUgx, 1000);
    assert.equal(report.withdrawnUgx, 500);
    assert.equal(report.reservedUgx, 400);
    assert.equal(report.coinsIssued, 10);
    assert.equal(report.payers, 1);
    assert.equal(report.underReview, 1);
    const withdrawals = await admin.listPlatformWalletTransactions({ type: "platform_withdrawal" });
    assert.equal(withdrawals.items.length, 3);
    assert.ok(withdrawals.items.every((row) => row.account.name === adminUser.name));
    assert.ok(withdrawals.items.some((row) => row.payoutUnknown && row.status === "pending"));

  } finally {
    if (server) await new Promise((resolve) => server.close(resolve));
    await prisma.$disconnect();
    await rm(directory, { recursive: true });
    if (previousDatabase === undefined) delete process.env.DATABASE_URL;
    else process.env.DATABASE_URL = previousDatabase;
    if (previousSecret === undefined) delete process.env.JWT_SECRET;
    else process.env.JWT_SECRET = previousSecret;
  }
});
