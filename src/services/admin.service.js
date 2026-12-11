import { AppError } from "../utils/AppError.js";
import { prisma } from "../config/db.js";
import { forgetUserActive } from "../middlewares/auth.middleware.js";
import { PaymentService } from "./payment.service.js";
import { TransactionService } from "./transaction.service.js";
import { AdminRoleService } from "./adminRole.service.js";
import { PERMISSIONS } from "../constants/permissions.js";

export const DEMO_REFERENCE_PREFIX = "bus-demo-";
const PLATFORM_LEDGER_TYPES = ["contact_unlock", "subscription", "purchase", "cart_purchase", "ride_trip", "bus_ticket", "service_booking", "coin_topup", "platform_withdrawal"];

const decimalToNumber = (value) => Number(value?.toString?.() ?? value ?? 0) || 0;
const moneyString = (value) => (value?.toString ? value.toString() : String(value ?? "0.00"));
const initials = (name) =>
  String(name ?? "")
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((part) => part[0]?.toUpperCase())
    .join("") || "NA";
const titleCase = (value) =>
  String(value ?? "")
    .split(/[_\s-]+/)
    .filter(Boolean)
    .map((part) => `${part[0]?.toUpperCase() ?? ""}${part.slice(1)}`)
    .join(" ");
const objectId = (id, code) => {
  if (!id) {
    throw new AppError({ message: "Invalid id", statusCode: 400, code });
  }
  return id;
};
export class AdminService {
  constructor({
    hashPassword,
    paymentService = new PaymentService(),
    transactionService = new TransactionService(),
    adminRoleService = new AdminRoleService()
  }) {
    this.hashPassword = hashPassword;
    this.paymentService = paymentService;
    this.transactionService = transactionService;
    this.adminRoleService = adminRoleService;
  }

  async dashboard() {
    const [users, providers, pendingProviders, pendingCategories, listings, txAgg, walletAgg, subscriptions, reviews, inquiries, orders, coinRechargeAgg] = await Promise.all([
      prisma.user.count({ where: { role: "user" } }),
      prisma.provider.count(),
      prisma.provider.count({ where: { moderationStatus: "pending" } }),
      prisma.category.count({ where: { moderationStatus: "pending" } }),
      prisma.serviceProduct.count(),
      prisma.transaction.aggregate({
        where: {
          status: "succeeded",
          type: { not: "platform_withdrawal" },
          OR: [{ type: { not: "coin_topup" } }, { coinSettledAt: { not: null } }]
        },
        _sum: { amount: true, fee: true },
        _count: { _all: true }
      }),
      prisma.wallet.aggregate({ _sum: { balance: true } }),
      prisma.subscription.count({ where: { status: "active" } }),
      prisma.review.count(),
      prisma.inquiry.count({ where: { status: "new" } }),
      prisma.order.count({ where: { status: "pending" } }),
      prisma.transaction.aggregate({
        where: { type: "coin_topup", status: "succeeded", coinSettledAt: { not: null } },
        _sum: { amount: true },
        _count: { _all: true }
      })
    ]);

    return {
      cards: {
        users,
        providers,
        pendingProviders,
        pendingCategories,
        listings,
        activeSubscriptions: subscriptions,
        transactions: txAgg._count?._all ?? 0,
        revenue: moneyString(txAgg._sum?.amount),
        fees: moneyString(txAgg._sum?.fee),
        walletBalance: moneyString(walletAgg._sum?.balance),
        coinRechargeRevenue: moneyString(coinRechargeAgg._sum.amount),
        coinRechargeCount: coinRechargeAgg._count._all,
        reviews,
        newInquiries: inquiries,
        pendingOrders: orders
      }
    };
  }

  permissions() {
    return { items: PERMISSIONS };
  }

  async reports({ from, to } = {}) {
    const createdAt = {};
    if (from) createdAt.gte = new Date(from);
    if (to) createdAt.lte = new Date(to);
    const dateFilter = Object.keys(createdAt).length ? { createdAt } : {};
    const [dashboard, transactions, categoryCounts, providerStatuses, listingStatuses, reviewStatuses, inquiryStatuses, orderStatuses] = await Promise.all([
      this.dashboard(),
      prisma.transaction.findMany({ where: dateFilter, orderBy: { createdAt: "asc" }, take: 5000 }),
      prisma.provider.groupBy({ by: ["categoryId"], _count: { _all: true } }),
      prisma.provider.groupBy({ by: ["moderationStatus"], _count: { _all: true } }),
      prisma.serviceProduct.groupBy({ by: ["status"], _count: { _all: true } }),
      prisma.review.groupBy({ by: ["status"], _count: { _all: true } }),
      prisma.inquiry.groupBy({ by: ["status"], _count: { _all: true } }),
      prisma.order.groupBy({ by: ["status"], _count: { _all: true } })
    ]);
    const categories = await prisma.category.findMany({ where: { id: { in: categoryCounts.map((c) => c.categoryId).filter(Boolean) } } });
    const catMap = new Map(categories.map((c) => [c.id, c.name]));
    const daily = new Map();
    for (const tx of transactions) {
      const day = tx.createdAt.toISOString().slice(0, 10);
      const row = daily.get(day) ?? { date: day, transactions: 0, revenue: 0, fees: 0 };
      row.transactions += 1;
      if (tx.status === "succeeded" && tx.type !== "platform_withdrawal" && (tx.type !== "coin_topup" || tx.coinSettledAt)) {
        row.revenue += decimalToNumber(tx.amount);
        row.fees += decimalToNumber(tx.fee);
      }
      daily.set(day, row);
    }
    const normalize = (rows, key) => rows.map((r) => ({ label: r[key] ?? "none", count: r._count._all }));
    return {
      cards: dashboard.cards,
      daily: Array.from(daily.values()).map((r) => ({ ...r, revenue: String(r.revenue), fees: String(r.fees) })),
      topCategories: categoryCounts
        .map((c) => ({ id: c.categoryId, name: catMap.get(c.categoryId) ?? "Uncategorized", providers: c._count._all }))
        .sort((a, b) => b.providers - a.providers)
        .slice(0, 10),
      providerStatuses: normalize(providerStatuses, "moderationStatus"),
      listingStatuses: normalize(listingStatuses, "status"),
      reviewStatuses: normalize(reviewStatuses, "status"),
      inquiryStatuses: normalize(inquiryStatuses, "status"),
      orderStatuses: normalize(orderStatuses, "status")
    };
  }

  async listUsers({ q, role, status, page = 1, limit = 50 }) {
    const filter = {};
    if (role) filter.role = role;
    if (status === "active") filter.isActive = true;
    if (status === "suspended") filter.isActive = false;
    if (q) {
      const term = String(q).trim();
      filter.OR = [
        { name: { contains: term } },
        { email: { contains: term } },
        { phone: { contains: term } }
      ];
    }
    const normalizedLimit = Math.min(200, Math.max(1, Number(limit) || 50));
    const normalizedPage = Math.max(1, Number(page) || 1);
    const [items, total] = await Promise.all([
      prisma.user.findMany({
        where: filter,
        orderBy: { createdAt: "desc" },
        skip: (normalizedPage - 1) * normalizedLimit,
        take: normalizedLimit
      }),
      prisma.user.count({ where: filter })
    ]);
    return { items: items.map((u) => this.userDto(u)), total, page: normalizedPage, limit: normalizedLimit };
  }

  async setUserStatus({ userId, isActive }) {
    let user;
    // Admin accounts are managed from the Admins screen, where the "keep one Super Admin" rules apply.
    const target = await prisma.user.findUnique({ where: { id: objectId(userId, "INVALID_USER_ID") }, select: { role: true } });
    if (target?.role === "admin") {
      throw new AppError({ message: "Admin accounts are managed under Admins & roles.", statusCode: 403, code: "USE_ADMIN_SCREEN" });
    }
    try {
      user = await prisma.user.update({ where: { id: objectId(userId, "INVALID_USER_ID") }, data: { isActive: Boolean(isActive) } });
    } catch (e) {
      if (e?.code === "P2025") throw new AppError({ message: "User not found", statusCode: 404, code: "USER_NOT_FOUND" });
      throw e;
    }
    forgetUserActive(user.id);
    return this.userDto(user);
  }

  async listProviders({ q, status, categoryId, subscriptionStatus, page = 1, limit = 50 }) {
    const filter = {};
    if (status) filter.moderationStatus = status;
    if (categoryId) filter.categoryId = categoryId;
    if (subscriptionStatus) filter.subscriptionStatus = subscriptionStatus;
    if (q) {
      const term = String(q).trim();
      filter.OR = [
        { businessName: { contains: term } },
        { description: { contains: term } }
      ];
    }
    const normalizedLimit = Math.min(200, Math.max(1, Number(limit) || 50));
    const normalizedPage = Math.max(1, Number(page) || 1);
    const [providers, total] = await Promise.all([
      prisma.provider.findMany({
        where: filter,
        orderBy: { createdAt: "desc" },
        skip: (normalizedPage - 1) * normalizedLimit,
        take: normalizedLimit
      }),
      prisma.provider.count({ where: filter })
    ]);
    const hydrated = await this.hydrateProviders(providers);
    return { items: hydrated, total, page: normalizedPage, limit: normalizedLimit };
  }

  async setProviderStatus({ providerId, status }) {
    if (!["pending", "approved", "rejected", "suspended"].includes(status)) {
      throw new AppError({ message: "Invalid provider status", statusCode: 400, code: "INVALID_PROVIDER_STATUS" });
    }
    let provider;
    try {
      provider = await prisma.provider.update({
        where: { id: objectId(providerId, "INVALID_PROVIDER_ID") },
        data: { moderationStatus: status, isApproved: status === "approved" }
      });
    } catch (e) {
      if (e?.code === "P2025") throw new AppError({ message: "Provider not found", statusCode: 404, code: "PROVIDER_NOT_FOUND" });
      throw e;
    }
    return (await this.hydrateProviders([provider]))[0];
  }

  async setProviderOnlinePayments({ providerId, enabled }) {
    let provider;
    try {
      provider = await prisma.provider.update({
        where: { id: objectId(providerId, "INVALID_PROVIDER_ID") },
        data: { onlinePaymentsEnabled: Boolean(enabled) }
      });
    } catch (e) {
      if (e?.code === "P2025") throw new AppError({ message: "Provider not found", statusCode: 404, code: "PROVIDER_NOT_FOUND" });
      throw e;
    }
    return (await this.hydrateProviders([provider]))[0];
  }

  async deleteProvider({ providerId }) {
    if (!providerId) {
      throw new AppError({ message: "Invalid provider id", statusCode: 400, code: "INVALID_PROVIDER_ID" });
    }

    const provider = await prisma.provider.findUnique({
      where: { id: objectId(providerId, "INVALID_PROVIDER_ID") },
      select: { userId: true }
    });
    if (!provider) {
      throw new AppError({ message: "Provider not found", statusCode: 404, code: "PROVIDER_NOT_FOUND" });
    }

    try {
      // Deleting the user cascades to the provider profile and everything it owns,
      // so no orphaned login account is left behind.
      await prisma.user.delete({ where: { id: provider.userId } });
    } catch (e) {
      if (e?.code === "P2003") {
        // The user directly requested a withdrawal (restricted reference), blocking its own
        // removal. Deleting the provider first cascades that withdrawal away, so retry the
        // user delete afterward — it only stays around if it has ties to other providers too.
        await prisma.provider.delete({ where: { id: providerId } });
        try {
          await prisma.user.delete({ where: { id: provider.userId } });
        } catch (e2) {
          if (e2?.code === "P2003") {
            await prisma.user.update({ where: { id: provider.userId }, data: { isActive: false } });
          } else if (e2?.code !== "P2025") {
            throw e2;
          }
        }
      } else {
        throw e;
      }
    }

    return { deleted: true };
  }

  // Note: deliberately no moderationStatus filter here - this always returns the full tree
  // (admin_ui flattens it client-side to build the "pending review" list) since filtering server-
  // side by moderationStatus would silently drop a pending subcategory whose parent is already
  // approved (and vice versa), breaking the parent/child nesting below.
  async listCategories({ viewType } = {}) {
    const where = {};
    if (viewType) where.viewType = viewType;
    const [categories, providerCounts, listingCounts] = await Promise.all([
      prisma.category.findMany({ where, orderBy: [{ parentId: "asc" }, { sortOrder: "asc" }, { name: "asc" }] }),
      prisma.provider.groupBy({ by: ["categoryId"], _count: { _all: true } }),
      prisma.$queryRaw`SELECT p.categoryId as categoryId, COUNT(sp.id) as count
        FROM service_products sp
        JOIN providers p ON p.id = sp.providerId
        GROUP BY p.categoryId`
    ]);
    const providerMap = new Map(providerCounts.map((c) => [String(c.categoryId), c._count._all]));
    const listingMap = new Map(listingCounts.map((c) => [String(c.categoryId), Number(c.count ?? 0)]));
    const children = new Map();
    for (const c of categories) {
      if (!c.parentId) continue;
      const pid = String(c.parentId);
      if (!children.has(pid)) children.set(pid, []);
      children.get(pid).push(c);
    }
    const toDto = (c) => ({
      id: c.id,
      taxonomyKind: c.taxonomyKind ?? "service",
      name: c.name,
      parentId: c.parentId ? String(c.parentId) : null,
      behavior: c.behavior ?? "general",
      viewType: c.viewType ?? "directory",
      appView: c.appView ?? c.viewType ?? "directory",
      providerFields: c.providerFields ?? [],
      listingFields: c.listingFields ?? [],
      settings: c.settings ?? {},
      providers: providerMap.get(String(c.id)) ?? 0,
      listings: listingMap.get(String(c.id)) ?? 0,
      isActive: c.isActive ?? true,
      status: c.isActive ? "active" : "paused",
      moderationStatus: c.moderationStatus ?? "approved",
      createdByProviderId: c.createdByProviderId ?? null,
      createdAt: c.createdAt,
      updatedAt: c.updatedAt,
      children: (children.get(String(c.id)) ?? []).map(toDto)
    });
    const top = categories.filter((c) => !c.parentId).map(toDto);
    return { items: top, total: categories.length };
  }

  // Same shape/rationale as listCategories above, for the dedicated shop/product category tree -
  // no viewType filter here since this model only ever holds product categories, and "providers"
  // doesn't apply (a product category isn't a provider's business type), so it counts listings only.
  async listProductCategories({ kind = "product" } = {}) {
    const isService = kind === "service";
    const fk = isService ? "serviceCategoryId" : "productCategoryId";
    const [categories, listingCounts] = await Promise.all([
      (isService ? prisma.serviceCategory : prisma.productCategory).findMany({ orderBy: [{ parentId: "asc" }, { sortOrder: "asc" }, { name: "asc" }] }),
      prisma.serviceProduct.groupBy({ by: [fk], _count: { _all: true } })
    ]);
    const listingMap = new Map(listingCounts.map((c) => [String(c[fk]), c._count._all]));
    const children = new Map();
    for (const c of categories) {
      if (!c.parentId) continue;
      const pid = String(c.parentId);
      if (!children.has(pid)) children.set(pid, []);
      children.get(pid).push(c);
    }
    // Same inherited-field merge as ProductCategoryService#getNestedCategories - a child's own
    // listingFields override an ancestor's by key rather than hiding it, so the admin editor here
    // (and the storefront's product-creation form) both see the fully-resolved field set.
    const mergeFields = (inherited, own) => {
      const merged = new Map();
      for (const field of inherited) merged.set(field.key, field);
      for (const field of own) merged.set(field.key, field);
      return Array.from(merged.values());
    };
    const toDto = (c, inheritedListingFields = []) => {
      const ownListingFields = Array.isArray(c.listingFields) ? c.listingFields : [];
      const effectiveListingFields = mergeFields(inheritedListingFields, ownListingFields);
      return {
        id: c.id,
        name: c.name,
        parentId: c.parentId ? String(c.parentId) : null,
        imageUrl: c.imageUrl ?? null,
        ...(!isService ? {providerCategoryId:c.providerCategoryId ?? null} : {}),
        products: listingMap.get(String(c.id)) ?? 0,
        isActive: c.isActive ?? true,
        status: c.isActive ? "active" : "paused",
        moderationStatus: c.moderationStatus ?? "approved",
        createdByProviderId: c.createdByProviderId ?? null,
        listingFields: ownListingFields,
        effectiveListingFields,
        ...(isService ? { bookable: Boolean(c.bookable), bookingUnit: c.bookingUnit ?? null } : {}),
        createdAt: c.createdAt,
        updatedAt: c.updatedAt,
        children: (children.get(String(c.id)) ?? []).map((child) => toDto(child, effectiveListingFields))
      };
    };
    const top = categories.filter((c) => !c.parentId).map((c) => toDto(c));
    return { items: top, total: categories.length };
  }

  async listListings({ q, type, status, providerId, categoryId, page = 1, limit = 100 }) {
    const filter = {};
    if (type) filter.type = type;
    if (status) filter.status = status;
    if (providerId) filter.providerId = providerId;
    if (q) filter.name = { contains: String(q).trim() };
    if (categoryId) {
      const providerIds = (await prisma.provider.findMany({ where: { categoryId }, select: { id: true } })).map((p) => p.id);
      filter.providerId = { in: providerIds };
    }
    const normalizedLimit = Math.min(200, Math.max(1, Number(limit) || 100));
    const normalizedPage = Math.max(1, Number(page) || 1);
    const [items, total] = await Promise.all([
      prisma.serviceProduct.findMany({
        where: filter,
        orderBy: { createdAt: "desc" },
        skip: (normalizedPage - 1) * normalizedLimit,
        take: normalizedLimit
      }),
      prisma.serviceProduct.count({ where: filter })
    ]);
    return { items: await this.hydrateListings(items), total, page: normalizedPage, limit: normalizedLimit };
  }

  async updateListing({ listingId, patch }) {
    const update = {};
    if (patch.name !== undefined) update.name = patch.name;
    if (patch.description !== undefined) update.description = patch.description ?? "";
    if (patch.price !== undefined) update.price = patch.price;
    if (patch.type !== undefined) update.type = patch.type;
    if (patch.status !== undefined) update.status = patch.status;
    if (patch.featured !== undefined) update.featured = Boolean(patch.featured);
    if (patch.onlinePaymentEnabled !== undefined) update.onlinePaymentEnabled = Boolean(patch.onlinePaymentEnabled);
    if (patch.media !== undefined) update.media = patch.media ?? {};
    if (patch.customFields !== undefined) update.customFields = patch.customFields ?? {};
    let listing;
    try {
      listing = await prisma.serviceProduct.update({ where: { id: objectId(listingId, "INVALID_LISTING_ID") }, data: update });
    } catch (e) {
      if (e?.code === "P2025") throw new AppError({ message: "Listing not found", statusCode: 404, code: "LISTING_NOT_FOUND" });
      throw e;
    }
    return (await this.hydrateListings([listing]))[0];
  }

  async createListing({ providerId, name, description, price = 0, type, status, featured, onlinePaymentEnabled, media, customFields }) {
    const provider = await prisma.provider.findUnique({ where: { id: objectId(providerId, "INVALID_PROVIDER_ID") } });
    if (!provider) throw new AppError({ message: "Provider not found", statusCode: 404, code: "PROVIDER_NOT_FOUND" });
    const created = await prisma.serviceProduct.create({
      data: {
        providerId,
        name,
        description: description ?? "",
        price,
        type,
        status: status ?? "approved",
        featured: Boolean(featured),
        onlinePaymentEnabled: onlinePaymentEnabled === undefined ? true : Boolean(onlinePaymentEnabled),
        media: media ?? {},
        customFields: customFields ?? {}
      }
    });
    return (await this.hydrateListings([created]))[0];
  }

  async deleteListing({ listingId }) {
    try {
      await prisma.serviceProduct.delete({ where: { id: objectId(listingId, "INVALID_LISTING_ID") } });
    } catch (e) {
      if (e?.code === "P2025") throw new AppError({ message: "Listing not found", statusCode: 404, code: "LISTING_NOT_FOUND" });
      throw e;
    }
    return { deleted: true };
  }

  async listTransactions(query) {
    const filter = {};
    if (query.type) filter.type = query.type;
    if (query.status) filter.status = query.status;
    if (query.providerId) filter.providerId = query.providerId;
    const take = Math.min(200, Number(query.limit) || 100);
    const [items, total] = await Promise.all([
      prisma.transaction.findMany({ where: filter, orderBy: { createdAt: "desc" }, take }),
      prisma.transaction.count({ where: filter })
    ]);
    return { items: await this.hydrateTransactions(items), total };
  }

  async listWithdrawals() {
    const requests = await prisma.withdrawalRequest.findMany({ orderBy: { createdAt: "desc" }, take: 200 });
    const providers = await this.hydrateProviders(
      await prisma.provider.findMany({ where: { id: { in: requests.map((r) => r.providerId) } } })
    );
    const users = await prisma.user.findMany({
      where: { id: { in: requests.flatMap((r) => [r.requestedBy, r.approvedBy, r.rejectedBy, r.paidBy].filter(Boolean)) } }
    });
    const providerMap = new Map(providers.map((p) => [p.id, p]));
    const userMap = new Map(users.map((u) => [u.id, u]));
    const payoutContacts = await prisma.provider.findMany({ where: { id: { in: requests.map((r) => r.providerId) } }, select: { id: true, contact: true } });
    const phoneByProvider = new Map(payoutContacts.map((p) => [p.id, p.contact?.phone || p.contact?.whatsapp || null]));
    return {
      items: requests.map((r) => ({
        id: r.id,
        payoutPhone: phoneByProvider.get(r.providerId) ?? null,
        providerId: r.providerId,
        provider: providerMap.get(String(r.providerId))?.businessName ?? "Unknown provider",
        amount: moneyString(r.amount),
        fee: moneyString(r.fee),
        netAmount: moneyString(r.netAmount),
        status: r.status,
        transactionId: r.transactionId,
        requestedBy: userMap.get(String(r.requestedBy))?.name ?? null,
        approvedBy: r.approvedBy ? userMap.get(String(r.approvedBy))?.name ?? null : null,
        rejectedBy: r.rejectedBy ? userMap.get(String(r.rejectedBy))?.name ?? null : null,
        paidBy: r.paidBy ? userMap.get(String(r.paidBy))?.name ?? null : null,
        note: r.note,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
        approvedAt: r.approvedAt,
        rejectedAt: r.rejectedAt,
        paidAt: r.paidAt
      }))
    };
  }

  async approveWithdrawal({ adminUserId, withdrawalRequestId, note }) {
    return this.paymentService.adminApproveWithdrawal({ adminUserId, withdrawalRequestId, note });
  }

  async rejectWithdrawal({ adminUserId, withdrawalRequestId, note }) {
    return this.paymentService.adminRejectWithdrawal({ adminUserId, withdrawalRequestId, note });
  }

  async markWithdrawalPaid({ adminUserId, withdrawalRequestId, note }) {
    return this.paymentService.adminMarkWithdrawalPaid({ adminUserId, withdrawalRequestId, note });
  }

  async getPlatformWallet() {
    return this.paymentService.getPlatformWallet();
  }

  // The generic /admin/transactions endpoint can't filter for "platform-owned" rows (a falsy
  // providerId there just means "no filter"), so the platform wallet view goes through
  // TransactionService.adminList directly, which treats providerId: null as a real filter.
  // Everything that moves money into or out of the platform wallet. Most of these (contact unlocks,
  // subscriptions, order, ride and bus fees) are recorded against the PROVIDER they relate to, so they
  // are found by type, not by "no provider". Only platform withdrawals have no provider.
  async listRefundQueue() {
    return this.paymentService.listRefundQueue();
  }

  async resolveRefund(args) {
    return this.paymentService.resolveRefund(args);
  }

  async listPlatformWalletTransactions(query) {
    const { type, status, ...rest } = query;
    const types = type ? PLATFORM_LEDGER_TYPES.filter((t) => t === type) : PLATFORM_LEDGER_TYPES;
    const coinSettlement = status === "review" ? "review"
      : ["succeeded", "completed"].includes(status) ? "settled" : undefined;
    // Demo bus payments (see scripts/seed-demo-bus.js) are not real money and stay out of the platform ledger.
    const result = await this.transactionService.adminList({
      ...rest, status: status === "review" ? "succeeded" : status, coinSettlement,
      types: types.length ? types : ["__none__"], excludeReferencePrefix: DEMO_REFERENCE_PREFIX
    });
    const actorId = (row) => row.type === "platform_withdrawal" ? row.metadata?.initiatedBy : row.userId;
    const ids = [...new Set(result.items.map(actorId).filter(Boolean))];
    const users = ids.length ? await prisma.user.findMany({
      where: { id: { in: ids } },
      select: { id: true, name: true, email: true }
    }) : [];
    const byId = new Map(users.map((user) => [user.id, user]));
    return {
      ...result,
      items: result.items.map((row) => ({
        id: row.id, type: row.type, amount: row.amount, fee: row.fee, netAmount: row.netAmount,
        createdAt: row.createdAt, updatedAt: row.updatedAt, coinSettledAt: row.coinSettledAt,
        reference: row.reference, account: byId.get(actorId(row)) ?? null,
        status: row.type === "coin_topup" && row.status !== "refunded" && row.metadata?.refundDue
          ? "review" : row.status,
        coins: row.type === "coin_topup" ? row.metadata?.coins ?? null : null,
        coinAmount: row.type === "platform_withdrawal" ? row.metadata?.coinAmount ?? null : null,
        sourceType: row.type === "platform_withdrawal" ? row.metadata?.sourceType ?? null : null,
        payoutUnknown: row.type === "platform_withdrawal" && row.metadata?.payoutUnknown === true
      }))
    };
  }

  getCoinRechargeReport(days) {
    return this.paymentService.coinWallet.rechargeReport(days);
  }

  async getPlatformRevenueByType() {
    return this.paymentService.getPlatformRevenueByType();
  }

  async platformWithdraw({ adminUserId, amount, phone, type, note }) {
    return this.paymentService.platformWithdraw({ adminUserId, amount, phone, type, note });
  }

  async listWallets() {
    const providers = await prisma.provider.findMany({ orderBy: { createdAt: "desc" } });
    const providerIds = providers.map((p) => p.id);
    const [wallets, transactions, withdrawals] = await Promise.all([
      prisma.wallet.findMany({ where: { providerId: { in: providerIds } } }),
      prisma.transaction.findMany({ where: { providerId: { in: providerIds } }, orderBy: { createdAt: "desc" }, take: 1000 }),
      prisma.withdrawalRequest.findMany({ where: { providerId: { in: providerIds } }, orderBy: { createdAt: "desc" }, take: 1000 })
    ]);
    const walletMap = new Map(wallets.map((w) => [String(w.providerId), w]));
    const txByProvider = new Map();
    for (const t of transactions) {
      const key = String(t.providerId);
      if (!txByProvider.has(key)) txByProvider.set(key, []);
      txByProvider.get(key).push(t);
    }
    const pendingByProvider = new Map();
    for (const w of withdrawals) {
      if (w.status !== "requested" && w.status !== "approved") continue;
      const key = String(w.providerId);
      pendingByProvider.set(key, (pendingByProvider.get(key) ?? 0) + decimalToNumber(w.amount));
    }
    const hydratedProviders = await this.hydrateProviders(providers);
    return {
      items: hydratedProviders.map((p) => {
        const tx = txByProvider.get(p.id) ?? [];
        return {
          providerId: p.id,
          provider: p.businessName,
          category: p.category?.name ?? null,
          avatar: p.media?.avatarUrl ?? null,
          initials: initials(p.businessName),
          status: p.walletEnabled ? "enabled" : "disabled",
          balance: moneyString(walletMap.get(p.id)?.balance),
          totalEarned: moneyString(tx.filter((t) => t.status === "succeeded" && t.type === "purchase").reduce((sum, t) => sum + decimalToNumber(t.netAmount), 0)),
          totalWithdrawn: moneyString(tx.filter((t) => t.type === "withdrawal").reduce((sum, t) => sum + decimalToNumber(t.amount), 0)),
          pendingWithdrawals: String(pendingByProvider.get(p.id) ?? 0),
          lastActivityAt: tx[0]?.createdAt ?? p.updatedAt,
          transactions: tx.map((t) => this.transactionDto(t))
        };
      })
    };
  }

  async listSubscriptions() {
    const subs = await prisma.subscription.findMany({ orderBy: { expiresAt: "desc" } });
    const providerIds = subs.map((s) => s.providerId);
    const providers = await prisma.provider.findMany({ where: { id: { in: providerIds } } });
    const providerMap = new Map((await this.hydrateProviders(providers)).map((p) => [p.id, p]));
    return {
      items: subs.map((s) => ({
        id: s.id,
        providerId: s.providerId,
        provider: providerMap.get(String(s.providerId))?.businessName ?? "Unknown provider",
        avatar: providerMap.get(String(s.providerId))?.media?.avatarUrl ?? null,
        plan: decimalToNumber(s.amount) >= 99000 ? "pro" : decimalToNumber(s.amount) >= 49000 ? "premium" : "basic",
        amount: moneyString(s.amount),
        expiresAt: s.expiresAt,
        status: s.expiresAt < new Date() ? "expired" : s.status,
        createdAt: s.createdAt,
        updatedAt: s.updatedAt
      }))
    };
  }

  async listReviews({ status, providerId, page = 1, limit = 100 }) {
    const normalizedLimit = Math.min(200, Math.max(1, Number(limit) || 100));
    const normalizedPage = Math.max(1, Number(page) || 1);
    const where = { ...(status ? { status } : {}), ...(providerId ? { providerId } : {}) };
    const [items, total] = await Promise.all([
      prisma.review.findMany({
        where,
        orderBy: { createdAt: "desc" },
        skip: (normalizedPage - 1) * normalizedLimit,
        take: normalizedLimit
      }),
      prisma.review.count({ where })
    ]);
    const providers = await this.hydrateProviders(await prisma.provider.findMany({ where: { id: { in: items.map((i) => i.providerId) } } }));
    const users = await prisma.user.findMany({ where: { id: { in: items.map((i) => i.userId) } } });
    const providerMap = new Map(providers.map((p) => [p.id, p]));
    const userMap = new Map(users.map((u) => [u.id, u]));
    return {
      items: items.map((r) => ({
        id: r.id,
        providerId: r.providerId,
        provider: providerMap.get(r.providerId)?.businessName ?? "Unknown provider",
        userId: r.userId,
        user: userMap.get(r.userId)?.name ?? "Unknown user",
        rating: r.rating,
        comment: r.comment,
        status: r.status,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt
      })),
      total,
      page: normalizedPage,
      limit: normalizedLimit
    };
  }

  async updateReview({ reviewId, status }) {
    const review = await prisma.review.update({ where: { id: objectId(reviewId, "INVALID_REVIEW_ID") }, data: { status } });
    await this.recomputeProviderRating(review.providerId);
    return review;
  }

  async listInquiries({ status, providerId, page = 1, limit = 100 }) {
    const normalizedLimit = Math.min(200, Math.max(1, Number(limit) || 100));
    const normalizedPage = Math.max(1, Number(page) || 1);
    const where = { ...(status ? { status } : {}), ...(providerId ? { providerId } : {}) };
    const [items, total] = await Promise.all([
      prisma.inquiry.findMany({
        where,
        orderBy: { createdAt: "desc" },
        skip: (normalizedPage - 1) * normalizedLimit,
        take: normalizedLimit
      }),
      prisma.inquiry.count({ where })
    ]);
    const providers = await this.hydrateProviders(await prisma.provider.findMany({ where: { id: { in: items.map((i) => i.providerId) } } }));
    const providerMap = new Map(providers.map((p) => [p.id, p]));
    return {
      items: items.map((i) => ({
        id: i.id,
        providerId: i.providerId,
        provider: providerMap.get(i.providerId)?.businessName ?? "Unknown provider",
        listingId: i.listingId,
        type: i.type,
        status: i.status,
        name: i.name,
        email: i.email,
        phone: i.phone,
        message: i.message,
        metadata: i.metadata ?? {},
        createdAt: i.createdAt,
        updatedAt: i.updatedAt
      })),
      total,
      page: normalizedPage,
      limit: normalizedLimit
    };
  }

  async updateInquiry({ inquiryId, status }) {
    return prisma.inquiry.update({ where: { id: objectId(inquiryId, "INVALID_INQUIRY_ID") }, data: { status } });
  }

  async listOrders({ status, providerId, page = 1, limit = 100 }) {
    const normalizedLimit = Math.min(200, Math.max(1, Number(limit) || 100));
    const normalizedPage = Math.max(1, Number(page) || 1);
    const where = { ...(status ? { status } : {}), ...(providerId ? { providerId } : {}) };
    const [items, total] = await Promise.all([
      prisma.order.findMany({
        where,
        orderBy: { createdAt: "desc" },
        skip: (normalizedPage - 1) * normalizedLimit,
        take: normalizedLimit,
        include: { items: true }
      }),
      prisma.order.count({ where })
    ]);
    const providers = await this.hydrateProviders(await prisma.provider.findMany({ where: { id: { in: items.map((i) => i.providerId) } } }));
    const users = await prisma.user.findMany({ where: { id: { in: items.map((i) => i.userId).filter(Boolean) } } });
    const providerMap = new Map(providers.map((p) => [p.id, p]));
    const userMap = new Map(users.map((u) => [u.id, u]));
    return {
      items: items.map((o) => ({
        id: o.id,
        providerId: o.providerId,
        provider: providerMap.get(o.providerId)?.businessName ?? "Unknown provider",
        userId: o.userId,
        user: o.userId ? userMap.get(o.userId)?.name ?? "Unknown user" : null,
        status: o.status,
        subtotal: moneyString(o.subtotal),
        fee: moneyString(o.fee),
        total: moneyString(o.total),
        customer: o.customer ?? {},
        fulfillment: o.fulfillment ?? {},
        itemCount: o.items.reduce((sum, item) => sum + item.quantity, 0),
        items: o.items,
        createdAt: o.createdAt,
        updatedAt: o.updatedAt
      })),
      total,
      page: normalizedPage,
      limit: normalizedLimit
    };
  }

  async updateOrder({ orderId, status }) {
    return prisma.order.update({ where: { id: objectId(orderId, "INVALID_ORDER_ID") }, data: { status } });
  }

  async listMedia({ providerId, kind, page = 1, limit = 100 }) {
    const normalizedLimit = Math.min(200, Math.max(1, Number(limit) || 100));
    const normalizedPage = Math.max(1, Number(page) || 1);
    const where = { ...(providerId ? { providerId } : {}), ...(kind ? { kind } : {}) };
    const [items, total] = await Promise.all([
      prisma.mediaAsset.findMany({
        where,
        orderBy: { createdAt: "desc" },
        skip: (normalizedPage - 1) * normalizedLimit,
        take: normalizedLimit
      }),
      prisma.mediaAsset.count({ where })
    ]);
    const providers = await this.hydrateProviders(await prisma.provider.findMany({ where: { id: { in: items.map((i) => i.providerId).filter(Boolean) } } }));
    const providerMap = new Map(providers.map((p) => [p.id, p]));
    return {
      items: items.map((m) => ({
        id: m.id,
        providerId: m.providerId,
        provider: m.providerId ? providerMap.get(m.providerId)?.businessName ?? "Unknown provider" : null,
        ownerId: m.ownerId,
        key: m.key,
        url: m.url,
        mimeType: m.mimeType,
        size: m.size,
        kind: m.kind,
        metadata: m.metadata ?? {},
        createdAt: m.createdAt
      })),
      total,
      page: normalizedPage,
      limit: normalizedLimit
    };
  }

  async deleteMedia({ mediaId }) {
    await prisma.mediaAsset.delete({ where: { id: objectId(mediaId, "INVALID_MEDIA_ID") } });
    return { deleted: true };
  }

  async listAdmins() {
    const users = await prisma.user.findMany({ where: { role: "admin" }, orderBy: { createdAt: "desc" }, include: { adminRole: true } });
    return { items: users.map((u) => this.adminDto(u)) };
  }

  // Admin accounts are created only via the email-invite flow (AdminInviteService.createInvite /
  // acceptInvite) - there is no direct create-with-password path anymore.
  async updateAdmin({ adminId, patch, actorId }) {
    const user = await prisma.user.findFirst({ where: { id: objectId(adminId, "INVALID_ADMIN_ID"), role: "admin" }, include: { adminRole: true } });
    if (!user) throw new AppError({ message: "Admin not found", statusCode: 404, code: "ADMIN_NOT_FOUND" });

    const willDeactivate = patch.isActive === false && user.isActive !== false;
    const willChangeRole = patch.roleId !== undefined && patch.roleId !== user.adminRoleId;
    const actingOnSelf = actorId && actorId === user.id;

    if (actingOnSelf && (willDeactivate || willChangeRole)) {
      throw new AppError({ message: "You cannot change your own access level", statusCode: 403, code: "CANNOT_MODIFY_SELF_ACCESS" });
    }

    if ((willDeactivate || willChangeRole) && user.adminRoleId) {
      const currentRole = user.adminRole;
      if (currentRole?.key === "super_admin") {
        await this.adminRoleService.ensureAtLeastOneSuperAdmin({ excludingUserId: user.id });
      }
    }

    const update = {};
    if (patch.name !== undefined) update.name = patch.name;
    if (patch.phone !== undefined) update.phone = patch.phone ?? null;
    if (patch.isActive !== undefined) update.isActive = Boolean(patch.isActive);
    if (patch.roleId !== undefined) {
      const role = await prisma.adminRole.findUnique({ where: { id: patch.roleId } });
      if (!role) throw new AppError({ message: "Role not found", statusCode: 404, code: "ROLE_NOT_FOUND" });
      update.adminRoleId = role.id;
    }

    const updated = await prisma.user.update({ where: { id: user.id }, data: update, include: { adminRole: true } });
    forgetUserActive(user.id);

    if (willDeactivate || patch.isActive === true) {
      await prisma.auditLog.create({
        data: { actorId: actorId ?? null, action: patch.isActive === false ? "admin.deactivate" : "admin.reactivate", entity: "User", entityId: user.id, metadata: {} }
      });
    }
    if (willChangeRole) {
      await prisma.auditLog.create({
        data: { actorId: actorId ?? null, action: "admin.role_change", entity: "User", entityId: user.id, metadata: { from: user.adminRoleId, to: patch.roleId } }
      });
    }

    return this.adminDto(updated);
  }

  userDto(u) {
    return {
      id: u.id,
      name: u.name,
      email: u.email,
      phone: u.phone,
      role: u.role,
      status: u.isActive === false ? "suspended" : "active",
      isActive: u.isActive !== false,
      initials: initials(u.name),
      createdAt: u.createdAt,
      updatedAt: u.updatedAt
    };
  }

  adminDto(u) {
    return {
      ...this.userDto(u),
      roleId: u.adminRoleId ?? null,
      role: u.adminRole ? { id: u.adminRole.id, key: u.adminRole.key, name: u.adminRole.name, isProtected: Boolean(u.adminRole.isProtected) } : null,
      permissions: Array.isArray(u.adminRole?.permissions) ? u.adminRole.permissions : []
    };
  }

  async hydrateProviders(providers) {
    const userIds = providers.map((p) => p.userId).filter(Boolean);
    const categoryIds = providers.map((p) => p.categoryId).filter(Boolean);
    const providerIds = providers.map((p) => p.id);
    const [users, categories, wallets, listingCounts] = await Promise.all([
      prisma.user.findMany({ where: { id: { in: userIds } } }),
      prisma.category.findMany({ where: { id: { in: categoryIds } } }),
      prisma.wallet.findMany({ where: { providerId: { in: providerIds } } }),
      prisma.serviceProduct.groupBy({ by: ["providerId"], where: { providerId: { in: providerIds } }, _count: { _all: true } })
    ]);
    const userMap = new Map(users.map((u) => [u.id, u]));
    const catMap = new Map(categories.map((c) => [c.id, c]));
    const walletMap = new Map(wallets.map((w) => [String(w.providerId), w]));
    const countMap = new Map(listingCounts.map((c) => [String(c.providerId), c._count._all]));
    return providers.map((p) => {
      const user = userMap.get(String(p.userId));
      const category = p.categoryId ? catMap.get(String(p.categoryId)) : null;
      return {
        id: p.id,
        userId: p.userId,
        businessName: p.businessName,
        publicSlug: p.publicSlug,
        description: p.description,
        categoryId: p.categoryId ?? null,
        category: category ? { id: category.id, name: category.name, behavior: category.behavior } : null,
        contact: { ...(p.contact ?? {}), email: p.contact?.email ?? user?.email ?? null, phone: p.contact?.phone ?? user?.phone ?? null },
        owner: user ? this.userDto(user) : null,
        location: p.location,
        media: p.media ?? {},
        customFields: p.customFields ?? {},
        isApproved: Boolean(p.isApproved),
        moderationStatus: p.moderationStatus ?? (p.isApproved ? "approved" : "pending"),
        onboardingStatus: p.onboardingStatus ?? "draft",
        invitationSentAt: p.invitationSentAt,
        invitationAcceptedAt: p.invitationAcceptedAt,
        registeredAt: p.registeredAt,
        ratingAvg: p.ratingAvg ?? 0,
        ratingCount: p.ratingCount ?? 0,
        profileViews: p.profileViews ?? 0,
        contactClicks: p.contactClicks ?? 0,
        subscriptionStatus: p.subscriptionStatus,
        walletEnabled: Boolean(p.walletEnabled),
        onlinePaymentsEnabled: p.onlinePaymentsEnabled !== false,
        walletBalance: moneyString(walletMap.get(String(p.id))?.balance),
        listingCount: countMap.get(String(p.id)) ?? 0,
        createdAt: p.createdAt,
        updatedAt: p.updatedAt
      };
    });
  }

  async hydrateListings(items) {
    const providers = await this.hydrateProviders(
      await prisma.provider.findMany({ where: { id: { in: items.map((i) => i.providerId) } } })
    );
    const providerMap = new Map(providers.map((p) => [p.id, p]));
    // Buys and revenue come straight from the orders (every order that wasn't rejected or cancelled), so cash orders
    // count too; the stored soldCount only moves for online payments.
    const lines = await prisma.orderItem.findMany({
      where: { listingId: { in: items.map((i) => i.id) }, order: { status: { notIn: ["rejected", "canceled"] } } },
      select: { listingId: true, quantity: true, total: true }
    });
    const salesMap = new Map();
    for (const line of lines) {
      const row = salesMap.get(line.listingId) ?? { quantity: 0, total: 0 };
      row.quantity += Number(line.quantity) || 0;
      row.total += Number(line.total) || 0;
      salesMap.set(line.listingId, row);
    }
    return items.map((i) => {
      const provider = providerMap.get(String(i.providerId));
      const sold = salesMap.get(i.id);
      return {
        id: i.id,
        providerId: i.providerId,
        provider: provider ? { id: provider.id, businessName: provider.businessName, category: provider.category } : null,
        views: Number(i.viewCount ?? 0),
        purchases: Math.max(Number(sold?.quantity ?? 0), Number(i.soldCount ?? 0)),
        revenueUgx: Number(sold?.total ?? 0),
        name: i.name,
        description: i.description,
        price: moneyString(i.price),
        type: i.type,
        typeLabel: titleCase(i.type),
        status: i.status ?? "pending",
        featured: Boolean(i.featured),
        onlinePaymentEnabled: i.onlinePaymentEnabled !== false,
        media: i.media ?? {},
        customFields: i.customFields ?? {},
        createdAt: i.createdAt,
        updatedAt: i.updatedAt
      };
    });
  }

  async hydrateTransactions(items) {
    const providers = await this.hydrateProviders(
      await prisma.provider.findMany({ where: { id: { in: items.map((i) => i.providerId).filter(Boolean) } } })
    );
    const users = await prisma.user.findMany({ where: { id: { in: items.map((i) => i.userId).filter(Boolean) } } });
    const providerMap = new Map(providers.map((p) => [p.id, p]));
    const userMap = new Map(users.map((u) => [u.id, u]));
    return items.map((t) => this.transactionDto(t, providerMap.get(String(t.providerId)), userMap.get(String(t.userId))));
  }

  transactionDto(t, provider, user) {
    return {
      id: t.id,
      type: t.type,
      kind: titleCase(t.type),
      status: t.status,
      userId: t.userId ?? null,
      providerId: t.providerId ?? null,
      provider: provider ? { id: provider.id, name: provider.businessName } : null,
      user: user ? { id: user.id, name: user.name, email: user.email } : null,
      amount: moneyString(t.amount),
      fee: moneyString(t.fee),
      netAmount: moneyString(t.netAmount),
      metadata: t.metadata ?? {},
      reference: t.reference,
      coinSettledAt: t.coinSettledAt,
      createdAt: t.createdAt,
      updatedAt: t.updatedAt
    };
  }

  async recomputeProviderRating(providerId) {
    const agg = await prisma.review.aggregate({
      where: { providerId, status: "approved" },
      _avg: { rating: true },
      _count: { _all: true }
    });
    await prisma.provider.update({
      where: { id: providerId },
      data: {
        ratingAvg: agg._avg.rating ?? 0,
        ratingCount: agg._count._all ?? 0
      }
    });
  }
}
