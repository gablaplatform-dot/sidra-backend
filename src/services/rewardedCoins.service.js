import { createPublicKey, randomBytes, verify } from "node:crypto";
import { prisma } from "../config/db.js";
import { AppError } from "../utils/AppError.js";
import { coinSettings, ensureWallet } from "./coinWallet.service.js";

const keysUrl = "https://www.gstatic.com/admob/reward/verifier-keys.json";
const intentPattern = /^[A-Za-z0-9_-]{32}$/;
const lifetime = 20 * 60_000;
const clockSkew = 60_000;
const dayMs = 86_400_000;
const ugandaOffset = 3 * 3600_000;
const invalid = () => new AppError({ statusCode: 400, code: "INVALID_REWARD", message: "Invalid ad reward." });
const unavailable = () => new AppError({ statusCode: 503, code: "REWARD_UNAVAILABLE", message: "Ad rewards are temporarily unavailable." });
const notEligible = () => new AppError({ statusCode: 403, code: "REWARD_NOT_ELIGIBLE", message: "Ad rewards are not available for this account." });

const productionUnit = (adUnitId = "") =>
  /^ca-app-pub-\d{16}\/\d{10}$/.test(adUnitId) &&
  !adUnitId.startsWith("ca-app-pub-3940256099942544/") ? adUnitId : null;

export function readRewardConfig(env = process.env) {
  const adUnitId = productionUnit(env.ADMOB_REWARDED_ANDROID_UNIT_ID);
  const configuredIds = (env.ADMOB_REWARD_TESTER_IDS ?? "").split(",").map((id) => id.trim()).filter(Boolean);
  const openPilot = env.ADMOB_REWARDS_OPEN_PILOT === "true";
  // Keep the global kill switch and fail closed on conflicting rollout modes.
  if (env.ADMOB_REWARDS_ENABLED !== "true" || !adUnitId || configuredIds.length > 100 ||
      !configuredIds.every((id) => /^[A-Za-z0-9][A-Za-z0-9_-]{15,63}$/.test(id)) ||
      (openPilot ? configuredIds.length > 0 : configuredIds.length === 0)) return null;
  return { adUnitId, coins: 1, dailyLimit: 5, openPilot, testerIds: new Set(configuredIds) };
}

export function createGoogleKeyProvider({ fetchKeys = globalThis.fetch, now = Date.now } = {}) {
  let keys = new Map();
  let updatedAt = null;
  let pending;
  return async (id) => {
    const age = updatedAt === null ? Infinity : now() - updatedAt;
    if (!pending && (age >= 12 * 3600_000 || (!keys.has(id) && age >= 60_000))) {
      pending = (async () => {
        const reply = await fetchKeys(keysUrl, { redirect: "error", signal: AbortSignal.timeout(5000) });
        if (!reply.ok) throw unavailable();
        const payload = await reply.json();
        const next = new Map((payload.keys ?? []).map(({ keyId, pem }) => [String(keyId), createPublicKey(pem)]));
        if (!next.size) throw unavailable();
        keys = next;
        updatedAt = now();
      })().finally(() => { pending = null; });
    }
    try { await pending; } catch { if (!keys.has(id) || age >= 24 * 3600_000) throw unavailable(); }
    return keys.get(id);
  };
}

const googleKey = createGoogleKeyProvider();
const silent = () => {};
const lastDiagnostic = new Map();
function logVerificationStage(stage) {
  const now = Date.now();
  if (now - (lastDiagnostic.get(stage) ?? -Infinity) < 60_000) return;
  lastDiagnostic.set(stage, now);
  process.stdout.write(JSON.stringify({ event: "admob_ssv", stage }) + "\n");
}

// Preserve the provider-signed query exactly; never reserialize it before verification.
export async function verifyRewardEnvelope(url, resolveKey = googleKey, diagnostic = silent) {
  const start = url.indexOf("?");
  const query = start < 0 ? "" : url.slice(start + 1);
  const parsed = query.length <= 4096 &&
    /^([^#]+)&signature=([A-Za-z0-9_-]{1,150}(?:=|%3[dD]){0,2})&key_id=(\d{1,10})$/.exec(query);
  if (!parsed) { diagnostic("ENVELOPE_FORMAT"); throw invalid(); }
  const [, signed, signature, keyId] = parsed;
  const params = new URLSearchParams(signed);
  const seen = new Set();
  for (const [name] of params) {
    if (name === "signature" || name === "key_id" || seen.has(name)) { diagnostic("ENVELOPE_PARAMETERS"); throw invalid(); }
    seen.add(name);
  }
  let key;
  try { key = await resolveKey(keyId); } catch (error) {
    diagnostic("KEY_FETCH");
    throw error;
  }
  if (!key) diagnostic("KEY_NOT_FOUND");
  if (!key || !verify("sha256", Buffer.from(signed), key, Buffer.from(decodeURIComponent(signature), "base64url"))) {
    if (key) diagnostic("SIGNATURE_MISMATCH");
    throw invalid();
  }
  return params;
}

export class RewardedCoinsService {
  constructor({
    db = prisma, config = readRewardConfig(), now = Date.now, resolveKey, diagnostic = logVerificationStage,
    verificationUnit = config?.adUnitId ?? productionUnit(process.env.ADMOB_REWARDED_ANDROID_UNIT_ID)
  } = {}) {
    Object.assign(this, { db, config, now, resolveKey, verificationUnit, diagnostic });
  }

  isEligible(userId) {
    return typeof userId === "string" && userId.length > 0 &&
      (this.config?.openPilot === true || this.config?.testerIds?.has(userId) === true);
  }

  offer(userId) {
    return this.isEligible(userId) ?
      { adUnitId: this.config.adUnitId, coins: this.config.coins, dailyLimit: this.config.dailyLimit } : null;
  }

  async begin(userId) {
    if (!this.config) throw unavailable();
    if (!this.isEligible(userId)) throw notEligible();
    const now = this.now();
    const dayStart = Math.floor((now + ugandaOffset) / dayMs) * dayMs - ugandaOffset;
    const { adUnitId, coins, dailyLimit } = this.config;
    const dayEnd = dayStart + dayMs;
    if (now >= dayEnd - 120_000) {
      throw new AppError({ statusCode: 429, code: "AD_REWARD_LIMIT", message: "Ad rewards pause near midnight. Try again shortly." });
    }
    const settings = await coinSettings(this.db);
    await ensureWallet(this.db, userId, settings.starterCoins);
    return this.db.$transaction(async (tx) => {
      // A signed completion remains eligible until verification, even across midnight. Reserve a
      // daily slot on issuance only after the SDK has loaded a real ad. Expired abandoned intents
      // still occupy their slot that day: a callback for a completed ad may arrive late.
      const used = await tx.adCoinReward.count({ where: { userId, createdAt: { gte: new Date(dayStart) } } });
      if (used >= dailyLimit) {
        throw new AppError({ statusCode: 429, code: "AD_REWARD_LIMIT", message: "No more ad rewards today. Try again tomorrow." });
      }
      const reward = await tx.adCoinReward.create({ data: {
        id: randomBytes(24).toString("base64url"),
        userId, coins, adUnit: adUnitId.split("/")[1], createdAt: new Date(now), expiresAt: new Date(Math.min(now + lifetime, dayEnd - 1))
      } });
      return { intent: reward.id, coins: reward.coins };
    });
  }

  async status(userId, id) {
    if (!intentPattern.test(id)) throw invalid();
    const reward = await this.db.adCoinReward.findFirst({ where: { id, userId }, select: { creditedAt: true, coins: true } });
    if (!reward) throw new AppError({ statusCode: 404, code: "REWARD_NOT_FOUND", message: "Ad reward not found." });
    return { status: reward.creditedAt ? "credited" : "pending", coins: reward.coins };
  }

  async receive(url) {
    const params = await verifyRewardEnvelope(url, this.resolveKey, this.diagnostic);
    const intent = params.get("custom_data");
    const eventId = params.get("transaction_id") ?? "";
    const adUnit = params.get("ad_unit") ?? "";
    const timestampRaw = params.get("timestamp") ?? "";
    const amount = params.get("reward_amount") ?? "";
    // Google's SSV examples include both millisecond and microsecond epoch values.
    const timestamp = Math.floor(Number(timestampRaw) / (timestampRaw.length === 16 ? 1000 : 1));
    // The signed dashboard probe can use a different ad unit. It carries no account
    // metadata, and only this early return acknowledges it without touching the wallet.
    if (!intent) {
      if (this.verificationUnit && !params.get("user_id")) {
        this.diagnostic("SIGNED_PROBE_ACCEPTED");
        return;
      }
      this.diagnostic(this.verificationUnit ? "SIGNED_PROBE_UNIT_MISMATCH" : "SIGNED_PROBE_UNIT_UNCONFIGURED");
    } else if (!intentPattern.test(intent)) {
      this.diagnostic("SIGNED_UNRECOGNIZED_METADATA");
    }
    if (!intentPattern.test(intent ?? "") || !/^[a-fA-F0-9]{16,128}$/.test(eventId) ||
        !/^\d{10}$/.test(adUnit) || !/^(?:\d{13}|\d{16})$/.test(timestampRaw) ||
        !Number.isSafeInteger(timestamp) || timestamp > this.now() + clockSkew ||
        params.get("reward_item") !== "coins" || !/^[1-9]\d{0,2}$/.test(amount)) throw invalid();
    await this.db.$transaction(async (tx) => {
      const reward = await tx.adCoinReward.findUnique({
        where: { id: intent }, include: { user: { select: { isActive: true } } }
      });
      if (!reward || adUnit !== reward.adUnit || Number(amount) !== reward.coins ||
          timestamp < reward.createdAt.getTime() - clockSkew || timestamp > reward.expiresAt.getTime()) throw invalid();
      if (reward.transactionId === eventId) return; // Provider retries original grant.
      if (reward.creditedAt) throw invalid();
      // Check current rollout policy even when the intent was issued under older config.
      if (!this.isEligible(reward.userId) || !reward.user.isActive) throw notEligible();
      const duplicate = await tx.adCoinReward.findUnique({ where: { transactionId: eventId } });
      if (duplicate) throw invalid();
      const claimed = await tx.adCoinReward.updateMany({
        where: { id: intent, creditedAt: null },
        data: { transactionId: eventId, creditedAt: new Date(this.now()) }
      });
      if (!claimed.count) throw unavailable();
      await tx.coinWallet.update({ where: { userId: reward.userId }, data: { balance: { increment: reward.coins } } });
    });
  }
}
