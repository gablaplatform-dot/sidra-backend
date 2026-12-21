import { after, before, test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, sign } from "node:crypto";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { spawnSync } from "node:child_process";
import express from "express";

const folder = mkdtempSync(join(tmpdir(), "gabla-ad-coins-"));
process.env.DATABASE_URL = `file:${join(folder, "test.db")}`;
process.env.JWT_SECRET = "local-synthetic-coin-reward-test";
const { connectDb, disconnectDb, prisma } = await import("../src/config/db.js");
const { RewardedCoinsService, readRewardConfig } = await import("../src/services/rewardedCoins.service.js");
const { buildPaymentRoutes } = await import("../src/routes/payment.routes.js");
const { env } = await import("../src/config/env.js");
const { signAccessToken } = await import("../src/utils/jwt.js");
const { errorMiddleware } = await import("../src/middlewares/error.middleware.js");

const adUnitId = "ca-app-pub-1234567890123456/1234567890"; // Unit fixture; no AdMob traffic.
const { publicKey, privateKey } = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
const now = Date.parse("2026-12-21T12:00:00Z");
const settings = { ADMOB_REWARDS_ENABLED: "true", ADMOB_REWARDED_ANDROID_UNIT_ID: adUnitId };
let service, openService, alice, bob, outsider, server, base;
const openSettings = { ...settings, ADMOB_REWARDS_OPEN_PILOT: "true" };
const allows = (...users) => readRewardConfig({ ...settings, ADMOB_REWARD_TESTER_IDS: users.join(",") });
const tokenFor = (sub) => signAccessToken({
  payload: { sub, role: "user" }, secret: env.jwtSecret, issuer: env.jwtIssuer, ttlSeconds: 300
});
const url = (intent, overrides = {}) => {
  const query = new URLSearchParams({
    ad_network: "1953547073528090325", ad_unit: adUnitId.split("/")[1],
    custom_data: intent, reward_amount: "1", reward_item: "coins",
    timestamp: String(now), transaction_id: "aabbccddeeff1122",
    ...overrides
  }).toString();
  return "/payments/webhooks/admob/reward?" + query +
    "&signature=" + sign("sha256", Buffer.from(query), privateKey).toString("base64url") +
    "&key_id=123";
};

before(async () => {
  const setup = spawnSync(process.execPath, ["scripts/sqlite-push.js"], { encoding: "utf8" });
  assert.equal(setup.status, 0, setup.stderr);
  await connectDb();
  for (const name of ["Alice", "Bob", "Outsider"]) {
    const user = await prisma.user.create({ data: { name, role: "user" } });
    if (name === "Alice") alice = user.id;
    else if (name === "Bob") bob = user.id;
    else outsider = user.id;
  }
  service = new RewardedCoinsService({
    config: allows(alice, bob), now: () => now,
    resolveKey: async (id) => id === "123" ? publicKey : undefined
  });
  openService = new RewardedCoinsService({
    config: readRewardConfig(openSettings), now: () => now,
    resolveKey: async (id) => id === "123" ? publicKey : undefined
  });
  const app = express();
  const unusedController = new Proxy({}, { get: () => (_req, res) => res.sendStatus(404) });
  app.use("/payments", buildPaymentRoutes({ paymentController: unusedController, rewardedCoins: service }));
  app.use("/preview-payments", buildPaymentRoutes({ paymentController: unusedController, rewardedCoins: openService }));
  app.use(errorMiddleware);
  server = app.listen(0, "127.0.0.1");
  await new Promise((resolve, reject) => server.on("listening", resolve).on("error", reject));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(async () => {
  if (server) await new Promise((resolve) => server.close(resolve));
  await disconnectDb();
  rmSync(folder, { recursive: true, force: true });
});

test("ad offers are opt-in and disabled when production is off or Google test inventory is configured", async () => {
  assert.equal(readRewardConfig({}), null);
  assert.equal(readRewardConfig({ ...settings, ADMOB_REWARDED_ANDROID_UNIT_ID: "ca-app-pub-3940256099942544/5224354917" }), null);
  assert.equal(readRewardConfig(settings), null);
  assert.equal(readRewardConfig({ ...settings, ADMOB_REWARD_TESTER_IDS: "*" }), null);
  assert.equal(readRewardConfig({ ...settings, ADMOB_REWARD_TESTER_IDS: alice + ",*" }), null);
  assert.deepEqual(service.offer(alice), { adUnitId, coins: 1, dailyLimit: 5 });
  assert.equal(service.offer(outsider), null);
  const offerUrl = base + "/payments/coins/ad-rewards";
  const testerHeaders = { Authorization: "Bearer " + tokenFor(alice) };
  const outsiderHeaders = { Authorization: "Bearer " + tokenFor(outsider) };
  assert.deepEqual((await (await fetch(offerUrl, { headers: testerHeaders })).json()).data,
    { adUnitId, coins: 1, dailyLimit: 5 });
  assert.equal((await (await fetch(offerUrl, { headers: outsiderHeaders })).json()).data, null);
  assert.equal((await fetch(offerUrl, { method: "POST", headers: outsiderHeaders })).status, 403);
  assert.equal(await prisma.coinWallet.count({ where: { userId: outsider } }), 0);
  const withoutSession = await fetch(base + "/payments/coins/ad-rewards", { method: "POST" });
  assert.equal(withoutSession.status, 401);
  await assert.rejects(new RewardedCoinsService({ config: null }).begin(alice), /unavailable/);
});

test("pending, invalid signatures, wrong units and amounts never change the balance", async () => {
  const { intent } = await service.begin(alice);
  const balance = (await prisma.coinWallet.findUnique({ where: { userId: alice } })).balance;
  assert.deepEqual(await service.status(alice, intent), { status: "pending", coins: 1 });
  await assert.rejects(service.status(bob, intent), /not found/);
  await assert.rejects(service.receive(url(intent).replace("reward_item=coins", "reward_item=credit")), /Invalid/);
  await assert.rejects(service.receive(url(intent, { ad_unit: "1111111111" })), /Invalid/);
  await assert.rejects(service.receive(url(intent, { reward_amount: "2" })), /Invalid/);
  await assert.rejects(service.receive(url(intent, { timestamp: String(now - 3_600_000) })), /Invalid/);
  await assert.rejects(service.receive(url(intent).replace("&key_id=123", "&key_id=999")), /Invalid/);
  await assert.rejects(service.receive(url(intent).replace("&signature=", "&key_id=123&signature=")), /Invalid/);
  assert.equal((await prisma.coinWallet.findUnique({ where: { userId: alice } })).balance, balance);
  for (let pass = 0; pass < 2; pass++) {
    const response = await fetch(base + url(intent));
    assert.equal(response.status, 200);
    assert.equal(response.headers.get("cache-control"), "no-store");
  }
  assert.deepEqual(await service.status(alice, intent), { status: "credited", coins: 1 });
  assert.equal((await prisma.coinWallet.findUnique({ where: { userId: alice } })).balance, balance + 1);
  const another = await service.begin(alice);
  await assert.rejects(service.receive(url(another.intent)), /Invalid/);
  await assert.rejects(service.receive(url(intent, { transaction_id: "bbccddeeff1122aa" })), /Invalid/);
  // Ad rewards do not masquerade as customer-paid mobile-money transactions.
  assert.equal(await prisma.transaction.count({ where: { userId: alice } }), 0);
});

test("issuance is capped independently per user and resets on the Kampala day boundary", async () => {
  for (let i = 0; i < 3; i++) await service.begin(alice);
  await assert.rejects(service.begin(alice), /No more/);
  const bobReward = await service.begin(bob);
  assert.equal(bobReward.coins, 1);
  await service.receive(url(bobReward.intent, {
    transaction_id: "aabbccddeeff6677", timestamp: String(now * 1000)
  }));
  assert.equal((await service.status(bob, bobReward.intent)).status, "credited");
  const nextDay = new RewardedCoinsService({ config: allows(alice, bob),
    now: () => Date.parse("2026-12-21T21:00:00Z") });
  assert.equal((await nextDay.begin(alice)).coins, 1);
});

test("revocation, account deactivation and global disable stop fresh credits but not no-credit verification probes", async () => {
  const { intent } = await service.begin(bob);
  const signed = url(intent, { transaction_id: "aabbccddeeff3344" });
  const disabled = new RewardedCoinsService({ config: null, now: () => now + 120_000, resolveKey: async () => publicKey });
  const revoked = new RewardedCoinsService({ config: allows(alice), now: () => now, resolveKey: async () => publicKey });
  const before = (await prisma.coinWallet.findUnique({ where: { userId: bob } })).balance;
  await assert.rejects(disabled.begin(bob), /unavailable/);
  await assert.rejects(revoked.begin(bob), /not available for this account/);
  await assert.rejects(disabled.receive(signed), /not available for this account/);
  await assert.rejects(revoked.receive(signed), /not available for this account/);
  const setupOnly = new RewardedCoinsService({ config: null, verificationUnit: adUnitId, now: () => now, resolveKey: async () => publicKey });
  await setupOnly.receive(url("", { transaction_id: "aabbccddeeff9988" }));
  await prisma.user.update({ where: { id: bob }, data: { isActive: false } });
  await assert.rejects(service.receive(signed), /not available for this account/);
  await prisma.user.update({ where: { id: bob }, data: { isActive: true } });
  assert.equal((await prisma.coinWallet.findUnique({ where: { userId: bob } })).balance, before);
  assert.deepEqual(await setupOnly.status(bob, intent), { status: "pending", coins: 1 });
  await service.receive(signed);
  // A transport retry for a prior successful credit stays a safe no-op after turn-off.
  await disabled.receive(signed);
  await revoked.receive(signed);
  assert.equal((await prisma.coinWallet.findUnique({ where: { userId: bob } })).balance, before + 1);
});

test("explicit open Preview allows a signed-in active account without a tester ID, still requires correct signed unit, and credits once", async () => {
  assert.equal(readRewardConfig({ ADMOB_REWARDS_OPEN_PILOT: "true" }), null);
  assert.equal(readRewardConfig({ ...openSettings, ADMOB_REWARDS_ENABLED: "false" }), null);
  assert.equal(readRewardConfig({ ...openSettings, ADMOB_REWARD_TESTER_IDS: outsider }), null);
  assert.equal(readRewardConfig({ ...openSettings, ADMOB_REWARDED_ANDROID_UNIT_ID: "invalid" }), null);
  assert.equal(readRewardConfig({ ...openSettings, ADMOB_REWARDED_ANDROID_UNIT_ID: "ca-app-pub-3940256099942544/5224354917" }), null);
  assert.equal(readRewardConfig({ ...settings, ADMOB_REWARDS_OPEN_PILOT: "TRUE" }), null);
  const offerUrl = base + "/preview-payments/coins/ad-rewards";
  const headers = { Authorization: "Bearer " + tokenFor(outsider) };
  assert.equal((await fetch(offerUrl, { method: "POST" })).status, 401);
  const offer = await fetch(offerUrl, { headers });
  assert.equal(offer.status, 200);
  assert.deepEqual((await offer.json()).data, { adUnitId, coins: 1, dailyLimit: 5 });
  const begin = await fetch(offerUrl, { method: "POST", headers });
  assert.equal(begin.status, 200);
  const { data: { intent } } = await begin.json();
  const wallet = () => prisma.coinWallet.findUniqueOrThrow({ where: { userId: outsider } });
  const before = (await wallet()).balance;
  const signed = (overrides = {}) => base + url(intent, {
    transaction_id: "aabbccddeeffbaba", ...overrides
  }).replace("/payments/", "/preview-payments/");
  assert.equal((await fetch(signed({ ad_unit: "1111111111" }))).status, 400);
  assert.equal((await fetch(signed().replace("reward_amount=1", "reward_amount=2"))).status, 400);
  await prisma.user.update({ where: { id: outsider }, data: { isActive: false } });
  assert.equal((await fetch(signed())).status, 403);
  assert.equal((await wallet()).balance, before);
  await prisma.user.update({ where: { id: outsider }, data: { isActive: true } });
  assert.equal((await fetch(signed())).status, 200);
  assert.equal((await fetch(signed())).status, 200);
  assert.equal((await wallet()).balance, before + 1);
  assert.equal((await openService.status(outsider, intent)).status, "credited");
  await assert.rejects(openService.status(alice, intent), /not found/);
});

test("callback diagnostics report fixed stages without accepting rejected requests", async () => {
  const stages = [];
  const diagnostic = (stage) => stages.push(stage);
  const checked = new RewardedCoinsService({ config: null, verificationUnit: adUnitId, resolveKey: async () => publicKey, diagnostic });
  const unknown = new RewardedCoinsService({ config: null, verificationUnit: adUnitId, resolveKey: async () => null, diagnostic });
  const rejects = async (service, request) => {
    await assert.rejects(service.receive(request), { code: "INVALID_REWARD" });
  };
  await rejects(checked, "/missing-signature");
  await rejects(unknown, url(""));
  await rejects(checked, url("").replace("reward_amount=1", "reward_amount=2"));
  await rejects(checked, url("", { ad_unit: "9876543210", user_id: "test-user" }));
  await rejects(checked, url("unrelated-metadata"));
  await checked.receive(url(""));
  assert.deepEqual(stages, [
    "ENVELOPE_FORMAT", "KEY_NOT_FOUND", "SIGNATURE_MISMATCH",
    "SIGNED_PROBE_UNIT_MISMATCH", "SIGNED_UNRECOGNIZED_METADATA", "SIGNED_PROBE_ACCEPTED"
  ]);
});

test("signed blank dashboard probe can use another unit without accessing any wallet data", async () => {
  const db = new Proxy({}, { get() { assert.fail("probe must not access the database"); } });
  const stages = [];
  const diagnostic = (stage) => stages.push(stage);
  const baseOptions = { db, resolveKey: async () => publicKey, diagnostic, now: () => now };
  const service = new RewardedCoinsService({
    ...baseOptions, config: readRewardConfig(openSettings), verificationUnit: adUnitId
  });
  const unconfigured = new RewardedCoinsService({ ...baseOptions, config: null, verificationUnit: null });
  const otherUnit = { ad_unit: "9876543210" };
  await service.receive(url("", otherUnit));
  await service.receive(url("", { ...otherUnit, user_id: "" }));
  const noCredit = (promise) => assert.rejects(promise, { code: "INVALID_REWARD" });
  await noCredit(unconfigured.receive(url("", otherUnit)));
  await noCredit(service.receive(url("", { ...otherUnit, user_id: "test-user" })));
  await noCredit(service.receive(url("", otherUnit).split("&signature=")[0]));
  assert.deepEqual(stages, [
    "SIGNED_PROBE_ACCEPTED", "SIGNED_PROBE_ACCEPTED",
    "SIGNED_PROBE_UNIT_UNCONFIGURED", "SIGNED_PROBE_UNIT_MISMATCH", "ENVELOPE_FORMAT"
  ]);
});
