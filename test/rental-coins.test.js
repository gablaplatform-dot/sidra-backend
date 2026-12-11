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
    const payments = new PaymentService({
      mobileMoneyService: { initiateDeposit: async (input) => prompts.push(input) }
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
