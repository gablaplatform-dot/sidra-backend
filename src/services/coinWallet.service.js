import { createHash, randomUUID } from "node:crypto";
import { TransactionType } from "../constants/enums.js";
import { prisma } from "../config/db.js";
import { AppError } from "../utils/AppError.js";
import { flagRefundDue } from "../utils/refunds.js";

export const COIN_TOPUP = TransactionType.COIN_TOPUP;

export async function coinSettings(db) {
  const row = await db.adminSettings.findFirst({
    orderBy: { createdAt: "desc" },
    select: { coinRateUgx: true, starterCoins: true, rentalPreviewCoins: true }
  });
  return row ?? { coinRateUgx: 0, starterCoins: 20, rentalPreviewCoins: 1 };
}

function ensureWallet(db, userId, starterCoins) {
  return db.coinWallet.upsert({
    where: { userId },
    create: { userId, balance: starterCoins },
    update: {}
  });
}

export async function rentalCategoryIds(db) {
  const categories = await db.serviceCategory.findMany({ select: { id: true, name: true, parentId: true } });
  const root = categories.find((category) => category.name === "Renting");
  if (!root) return [];
  const ids = new Set([root.id]);
  for (const id of ids) {
    for (const category of categories) {
      if (category.parentId === id) ids.add(category.id);
    }
  }
  return [...ids];
}

async function rental(db, listingId) {
  const listing = await db.serviceProduct.findFirst({
    where: {
      id: listingId,
      type: "service",
      status: "approved",
      serviceCategoryId: { in: await rentalCategoryIds(db) },
      provider: { isApproved: true, moderationStatus: "approved" }
    },
    select: { provider: { select: { userId: true } } }
  });
  if (!listing) throw new AppError({ statusCode: 404, code: "RENTAL_NOT_FOUND", message: "Rental not found." });
  return listing;
}

export class CoinWalletService {
  async getWallet(userId) {
    const config = await coinSettings(prisma);
    const wallet = await ensureWallet(prisma, userId, config.starterCoins);
    const recent = await prisma.transaction.findMany({
      where: { userId, type: COIN_TOPUP },
      orderBy: { createdAt: "desc" },
      take: 10
    });
    return {
      balance: wallet.balance,
      rateUgx: config.coinRateUgx,
      previewCost: config.rentalPreviewCoins,
      topups: recent.map((row) => ({
        id: row.id, coins: row.metadata?.coins, amount: Number(row.amount), createdAt: row.createdAt,
        status: row.metadata?.refundDue ? "review" : row.status
      }))
    };
  }

  async quotePreview(userId, listingId) {
    const [config, listing, previous] = await Promise.all([
      coinSettings(prisma),
      rental(prisma, listingId),
      prisma.rentalPreview.findUnique({ where: { userId_listingId: { userId, listingId } } })
    ]);
    const wallet = await ensureWallet(prisma, userId, config.starterCoins);
    const cost = previous || listing.provider.userId === userId ? 0 : config.rentalPreviewCoins;
    return { balance: wallet.balance, cost, unlocked: cost === 0 };
  }

  async openPreview(userId, listingId, expectedCost) {
    const config = await coinSettings(prisma);
    await ensureWallet(prisma, userId, config.starterCoins);
    return prisma.$transaction(async (tx) => {
      const listing = await rental(tx, listingId);
      const current = await coinSettings(tx);
      const previous = await tx.rentalPreview.findUnique({ where: { userId_listingId: { userId, listingId } } });
      const spent = previous || listing.provider.userId === userId ? 0 : current.rentalPreviewCoins;
      if (spent > 0 && spent !== expectedCost) {
        throw new AppError({ statusCode: 409, code: "COIN_PRICE_CHANGED", message: "The preview price changed. Check the new price before continuing." });
      }
      if (spent > 0) {
        const debit = await tx.coinWallet.updateMany({
          where: { userId, balance: { gte: spent } },
          data: { balance: { decrement: spent } }
        });
        if (!debit.count) throw new AppError({ statusCode: 409, code: "INSUFFICIENT_COINS", message: "You need more coins to open this listing." });
        await tx.rentalPreview.create({ data: { userId, listingId, coins: spent } });
      }
      const { balance } = await tx.coinWallet.findUniqueOrThrow({ where: { userId } });
      return { balance, spent };
    });
  }

  async beginTopup({ userId, coins, expectedRateUgx, requestId, phone, gateway, callbacks }) {
    const id = "coins-" + createHash("sha256").update(`${userId}:${requestId}`).digest("hex").slice(0, 40);
    const existing = await prisma.transaction.findUnique({ where: { id } });
    if (existing) return { transactionId: id, status: existing.status };

    const config = await coinSettings(prisma);
    if (!config.coinRateUgx || expectedRateUgx !== config.coinRateUgx) {
      throw new AppError({ statusCode: 409, code: "COIN_PRICE_CHANGED", message: "Coin top-ups are unavailable at this price. Refresh your wallet." });
    }
    await ensureWallet(prisma, userId, config.starterCoins);
    const amount = coins * config.coinRateUgx;
    const reference = `coin-topup-${randomUUID()}`;
    try {
      await prisma.transaction.create({
        data: {
          id, reference, type: COIN_TOPUP, status: "pending", userId, amount, netAmount: amount,
          metadata: { coins, rateUgx: config.coinRateUgx, phone }
        }
      });
    } catch (error) {
      if (error.code !== "P2002") throw error;
      return { transactionId: id, status: "pending" };
    }
    try {
      await gateway.initiateDeposit({ amount, phone, reference, ...callbacks });
    } catch (error) {
      // A signed callback can still settle an attempt if the request timed out after acceptance.
      await prisma.transaction.updateMany({ where: { id, status: "pending" }, data: { status: "failed" } });
      throw error;
    }
    return { transactionId: id, status: "pending" };
  }

  async settleTopup(tx, transaction, paid) {
    const coins = transaction.metadata?.coins;
    if (paid !== Number(transaction.amount) || !transaction.userId || !Number.isSafeInteger(coins) || coins < 1) {
      await flagRefundDue({ db: tx, transactionId: transaction.id, reason: "coin_topup_reconciliation_required" });
      return false;
    }
    const credit = await tx.coinWallet.updateMany({
      where: { userId: transaction.userId },
      data: { balance: { increment: coins } }
    });
    if (!credit.count) {
      await flagRefundDue({ db: tx, transactionId: transaction.id, reason: "coin_wallet_missing" });
    }
    return credit.count === 1;
  }
}
