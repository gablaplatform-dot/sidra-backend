import { AppError } from "../utils/AppError.js";
import { prisma } from "../config/db.js";

const normalizeStatusFilter = (status) => {
  if (!status) return null;
  const s = String(status).toLowerCase();
  if (s === "completed") return "succeeded";
  if (["pending", "succeeded", "failed", "canceled", "refunded"].includes(s)) return s;
  throw new AppError({ message: "Invalid status", statusCode: 400, code: "INVALID_STATUS" });
};

const normalizeTypeFilter = (type) => {
  if (!type) return null;
  const t = String(type).toLowerCase();
  if (["subscription", "contact_unlock", "purchase", "withdrawal", "platform_withdrawal", "cart_purchase", "ride_trip", "bus_ticket", "event_ticket", "service_booking", "coin_topup"].includes(t)) return t;
  throw new AppError({ message: "Invalid type", statusCode: 400, code: "INVALID_TYPE" });
};

const toDisplayStatus = (status) => {
  if (status === "succeeded") return "completed";
  return status;
};

const decToString = (v) => (v ? v.toString() : "0.00");

export class TransactionService {
  async adminList({
    page = 1,
    limit = 50,
    status,
    type,
    types,
    excludeTypes,
    excludeReferencePrefix,
    coinSettlement,
    userId,
    providerId,
    from,
    to,
    sort = "newest"
  }) {
    const normalizedPage = Math.max(1, Number(page) || 1);
    const normalizedLimit = Math.min(200, Math.max(1, Number(limit) || 50));
    const skip = (normalizedPage - 1) * normalizedLimit;

    const filter = {};

    const statusFilter = normalizeStatusFilter(status);
    if (statusFilter) filter.status = statusFilter;

    const typeFilter = normalizeTypeFilter(type);
    if (typeFilter) filter.type = typeFilter;
    else if (Array.isArray(types) && types.length) filter.type = { in: types };
    if (!filter.type && Array.isArray(excludeTypes) && excludeTypes.length) filter.type = { notIn: excludeTypes };
    const restrictions = [];
    if (excludeReferencePrefix) {
      restrictions.push({ OR: [{ reference: null }, { NOT: { reference: { startsWith: excludeReferencePrefix } } }] });
    }
    if (coinSettlement === "settled") {
      restrictions.push({ OR: [{ type: { not: "coin_topup" } }, { coinSettledAt: { not: null } }] });
    } else if (coinSettlement === "review") {
      restrictions.push({ type: "coin_topup", coinSettledAt: null });
    }
    if (restrictions.length) filter.AND = restrictions;

    if (userId !== undefined) {
      if (userId === null || userId === "") {
        filter.userId = null;
      } else {
        filter.userId = userId;
      }
    }

    if (providerId !== undefined) {
      if (providerId === null || providerId === "") {
        filter.providerId = null;
      } else {
        filter.providerId = providerId;
      }
    }

    if (from || to) {
      const createdAt = {};
      if (from) {
        const d = new Date(from);
        if (Number.isNaN(d.getTime())) {
          throw new AppError({ message: "Invalid from", statusCode: 400, code: "INVALID_FROM" });
        }
        createdAt.gte = d;
      }
      if (to) {
        const d = new Date(to);
        if (Number.isNaN(d.getTime())) {
          throw new AppError({ message: "Invalid to", statusCode: 400, code: "INVALID_TO" });
        }
        createdAt.lte = d;
      }
      filter.createdAt = createdAt;
    }

    const normalizedSort = String(sort ?? "newest").toLowerCase();
    const orderBy =
      normalizedSort === "oldest"
        ? [{ createdAt: "asc" }]
        : normalizedSort === "amount"
          ? [{ amount: "desc" }, { createdAt: "desc" }]
          : [{ createdAt: "desc" }];

    const [items, total] = await Promise.all([
      prisma.transaction.findMany({ where: filter, orderBy, skip, take: normalizedLimit }),
      prisma.transaction.count({ where: filter })
    ]);

    return {
      items: items.map((t) => ({
        id: t.id,
        type: t.type,
        status: toDisplayStatus(t.status),
        rawStatus: t.status,
        userId: t.userId ?? null,
        providerId: t.providerId ?? null,
        amount: decToString(t.amount),
        fee: decToString(t.fee),
        netAmount: decToString(t.netAmount),
        metadata: t.metadata ?? {},
        reference: t.reference,
        coinSettledAt: t.coinSettledAt,
        createdAt: t.createdAt,
        updatedAt: t.updatedAt
      })),
      page: normalizedPage,
      limit: normalizedLimit,
      total
    };
  }
}
