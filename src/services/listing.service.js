import { coinSettings, rentalCategoryIds } from "./coinWallet.service.js";
import { discoveryOrder } from "../domain/discoveryOrder.js";
import { rankSearchResults } from "../domain/searchIntent.js";
import { AppError } from "../utils/AppError.js";
import { prisma } from "../config/db.js";
import { findNearbyProviderIds } from "./geoProviderSearch.js";
import { haversineDistanceKm } from "../utils/geohash.js";
import { AudienceService, audienceProviderWhere } from "./audience.service.js";
import { BOOKING_MODES, normalizeBookingConfig, normalizeServiceItems } from "./serviceListingBooking.js";

import { effectiveProviderCategory, categoryWithin, lineage } from "../domain/productTaxonomy.js";

const GEOHASH_SAFE_RADIUS_KM = 20; // a 3x3 geohash5 cell grid covers ~15km across - beyond this,
// cell lookup would silently miss real matches, so wider radii fall back to a full provider scan
const MAX_GEO_PRODUCTS = 500; // secondary safety cap on the product fetch itself
const RADIUS_WIDEN_MULTIPLIER = 3;
const NATIONWIDE_RADIUS_KM = 900; // covers all of Uganda (~800km across) while still ranking by distance
const MAX_FILTER_CANDIDATES = 1500; // attribute filters match inside the customFields JSON, so they run in memory
const MAX_FACET_CANDIDATES = 3000;
const PROVIDER_CARD_SELECT = { id: true, businessName: true, onlinePaymentsEnabled: true, district: true };

// attrs arrive as a JSON string ({"brand":["Apple","Dell"],"condition":["Used"]}): OR within a
// key, AND across keys. Anything malformed is treated as "no attribute filter" rather than an error.
const parseAttrs = (raw) => {
  if (!raw) return {};
  let parsed = raw;
  if (typeof raw === "string") {
    try {
      parsed = JSON.parse(raw);
    } catch {
      return {};
    }
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return {};
  const attrs = {};
  for (const [key, values] of Object.entries(parsed)) {
    const list = (Array.isArray(values) ? values : [values]).map((v) => String(v)).filter(Boolean);
    if (list.length) attrs[key] = list;
  }
  return attrs;
};

const answerValues = (customFields, key) => {
  const raw = customFields?.[key];
  if (raw === undefined || raw === null || raw === "") return [];
  if (Array.isArray(raw)) return raw.map((v) => String(v));
  if (typeof raw === "object") return [];
  return [String(raw)];
};

const matchesAttrs = (customFields, attrs, skipKey) =>
  Object.entries(attrs).every(([key, wanted]) => {
    if (key === skipKey) return true;
    const have = answerValues(customFields, key);
    return wanted.some((w) => have.includes(w));
  });

// Rounds to 2 significant digits so price buckets read as 35K / 140K / 700K, not 137,482.
const niceRound = (n) => {
  if (!(n > 0)) return 0;
  const magnitude = 10 ** Math.floor(Math.log10(n));
  const step = magnitude / 10;
  return Math.round(n / step) * step;
};

// District -> where its sellers are on average. Used to arrange results around a shopper's chosen
// district when they haven't shared their exact location; cached because it is read on every browse.
const centroidCache = new Map();
const CENTROID_TTL_MS = 10 * 60 * 1000;

export class ListingService {
  constructor({ aiSearchService, contactGuardService } = {}) {
    this.aiSearchService = aiSearchService ?? null;
    this.contactGuardService = contactGuardService ?? null;
    this.audienceService = new AudienceService();
  }

  // A service must sit in a leaf of the service-category tree, like a product does in the product tree.
  async assertServiceCategory(serviceCategoryId, providerCategoryId) {
    if (!serviceCategoryId) {
      throw new AppError({ message: "Choose a category for this service", statusCode: 400, code: "CATEGORY_REQUIRED" });
    }
    const category = await prisma.serviceCategory.findUnique({ where: { id: serviceCategoryId } });
    if (!category) throw new AppError({ message: "Category not found", statusCode: 404, code: "CATEGORY_NOT_FOUND" });
    const directory=await prisma.category.findMany();
    const canonical=directory.find(c=>c.id===serviceCategoryId);
    // The provider category picker exposes the canonical Renting root to every provider.
    const isRenting = canonical?.name === "Renting" && !canonical.parentId;
    if (!canonical || canonical.taxonomyKind !== "service" ||
        (!isRenting && !categoryWithin(directory, serviceCategoryId, providerCategoryId))) {
      throw new AppError({ message: "Choose a service subcategory within your business category", statusCode: 400, code: "SERVICE_CATEGORY_OUTSIDE_BUSINESS" });
    }
    if(!canonical.isActive || directory.some(c=>lineage(directory,serviceCategoryId).includes(c.id) && !c.isActive)) throw new AppError({message:"This category is inactive",statusCode:400,code:"CATEGORY_INACTIVE"});
    const childCount = await prisma.category.count({ where: { parentId: serviceCategoryId, isActive:true } });
    if (childCount > 0) throw new AppError({ message: "Choose a more specific subcategory", statusCode: 400, code: "CATEGORY_NOT_LEAF" });
    return { ...category, isRenting };
  }

  // The questions that apply to a category: its own plus every ancestor's (a child overrides by key).
  async _effectiveServiceFields(serviceCategoryId) {
    const rows = await prisma.serviceCategory.findMany({ select: { id: true, parentId: true, listingFields: true } });
    const byId = new Map(rows.map((r) => [r.id, r]));
    const chain = [];
    for (let node = byId.get(serviceCategoryId); node; node = node.parentId ? byId.get(node.parentId) : undefined) chain.unshift(node);
    const merged = new Map();
    for (const node of chain) for (const field of Array.isArray(node.listingFields) ? node.listingFields : []) merged.set(field.key, field);
    return [...merged.values()];
  }

  // Server-side check of the answers a service provider gave to its category's required questions.
  async assertRequiredAnswers(serviceCategoryId, customFields) {
    const missing = (await this._effectiveServiceFields(serviceCategoryId))
      .filter((f) => f.required && f.type !== "boolean")
      .filter((f) => {
        const v = customFields?.[f.key];
        return Array.isArray(v) ? v.length === 0 : v === undefined || v === null || String(v).trim() === "";
      })
      .map((f) => f.label || f.key);
    if (missing.length) {
      throw new AppError({ message: `Please answer: ${missing.join(", ")}`, statusCode: 400, code: "MISSING_ANSWERS", details: missing });
    }
  }

  // bookingMode + the details that go with it, validated and tidied. "none" clears the booking details.
  normalizeBooking({ bookingMode, booking, price }) {
    const mode = bookingMode ?? "none";
    if (!BOOKING_MODES.includes(mode)) throw new AppError({ message: "Invalid booking mode", statusCode: 400, code: "INVALID_BOOKING_MODE" });
    if (mode === "none") return { bookingMode: "none", booking: {} };
    if (!(Number(price) > 0)) throw new AppError({ message: "Set a price per night, day or hour so guests can book.", statusCode: 400, code: "PRICE_REQUIRED_FOR_BOOKING" });
    return { bookingMode: mode, booking: normalizeBookingConfig(booking) };
  }

  // The gate on a service submission: no phone numbers, links, handles or addresses.
  async guardService({ name, description, customFields, booking, items, imageUrls }) {
    if (!this.contactGuardService) return;
    await this.contactGuardService.assertClean({
      name,
      description,
      customFields: {
        ...(customFields ?? {}),
        _bookingInstructions: booking?.instructions ?? "",
        _bookingDeposit: booking?.depositNote ?? "",
        _items: (items ?? []).map((it) => it.name).join(", ")
      },
      imageUrls
    });
  }

  // The "what the AI understood" part of a search: related words plus the product and provider
  // categories they point at (children included), as one OR condition on the listing.
  async _aiSearchClauses(text, ai) {
    // Once we know the shelf, anchor results there. Otherwise "Apple laptop"
    // could return iPhones merely because "apple" was one of the search terms.
    const categoryScoped = ai.productCategoryIds.length || ai.serviceCategoryIds.length || ai.listingServiceCategoryIds?.length;
    const or = categoryScoped ? [] : [{ name: { contains: text } }];
    if (!categoryScoped) for (const term of ai.terms) or.push({ name: { contains: term } });

    if (ai.productCategoryIds.length) {
      const groups = await Promise.all(ai.productCategoryIds.map((id) => this._expandProductCategoryIds(id)));
      or.push({ productCategoryId: { in: [...new Set(groups.flat())] } });
    }
    if (ai.listingServiceCategoryIds?.length) {
      const groups = await Promise.all(ai.listingServiceCategoryIds.map((id) => this._expandServiceCategoryIds(id)));
      or.push({ serviceCategoryId: { in: [...new Set(groups.flat())] } });
    }
    if (ai.serviceCategoryIds.length) {
      const children = await prisma.category.findMany({ where: { parentId: { in: ai.serviceCategoryIds } }, select: { id: true } });
      const ids = [...new Set([...ai.serviceCategoryIds, ...children.map((c) => c.id)])];
      or.push({ categoryId: { in: ids } }, { categoryId: null, provider: { categoryId: { in: ids } } });
    }
    return or;
  }
  async _districtCentroid(district) {
    const cached = centroidCache.get(district);
    if (cached && Date.now() - cached.at < CENTROID_TTL_MS) return cached.value;
    const rows = await prisma.provider.findMany({
      where: { district, isApproved: true, moderationStatus: "approved", lat: { not: null }, lng: { not: null } },
      select: { lat: true, lng: true },
      take: 200
    });
    const value = rows.length
      ? { lat: rows.reduce((sum, r) => sum + r.lat, 0) / rows.length, lng: rows.reduce((sum, r) => sum + r.lng, 0) / rows.length }
      : null;
    centroidCache.set(district, { at: Date.now(), value });
    return value;
  }

  async getProviderForUser(userId) {
    const provider = await prisma.provider.findUnique({ where: { userId } });
    if (!provider) {
      throw new AppError({ message: "Provider not found", statusCode: 404, code: "PROVIDER_NOT_FOUND" });
    }
    return provider;
  }

  // A listing's shop category is the provider's own (ShopCategory), never another provider's -
  // callers only ever pass an id they claim to own, so this is the one place that actually checks.
  async assertShopCategoryOwnership({ shopCategoryId, providerId }) {
    if (!shopCategoryId) return;
    const category = await prisma.shopCategory.findUnique({ where: { id: shopCategoryId } });
    if (!category || category.providerId !== providerId) {
      throw new AppError({ message: "Shop category not found", statusCode: 404, code: "SHOP_CATEGORY_NOT_FOUND" });
    }
  }

  // A product must be placed in the dedicated shop/product category tree (ProductCategory, not
  // the directory Category), and specifically at a leaf of it - if the chosen category has
  // subcategories, the provider has to drill into one of them (or add one via
  // /product-categories/mine) rather than leave the product sitting one level too high. Services
  // keep using the general directory category (optional, inherited from the provider), unaffected
  // by this rule.
  async assertProductCategory(productCategoryId, providerCategoryId) {
    if (!productCategoryId) {
      throw new AppError({ message: "Choose a category for this product", statusCode: 400, code: "CATEGORY_REQUIRED" });
    }
    const category = await prisma.productCategory.findUnique({ where: { id: productCategoryId } });
    if (!category) {
      throw new AppError({ message: "Category not found", statusCode: 404, code: "CATEGORY_NOT_FOUND" });
    }
    const products = await prisma.productCategory.findMany({select:{id:true,parentId:true,providerCategoryId:true}});
    const owner = effectiveProviderCategory(products, productCategoryId);
    if (!owner) throw new AppError({message:"This shop category is not configured yet",statusCode:400,code:"PRODUCT_CATEGORY_OUTSIDE_BUSINESS"});
    if (owner) {
      const directory = await prisma.category.findMany({select:{id:true,parentId:true}});
      if (!categoryWithin(directory, owner, providerCategoryId)) throw new AppError({message:"Choose a product category linked to your business category",statusCode:400,code:"PRODUCT_CATEGORY_OUTSIDE_BUSINESS"});
    }
    if (!category.isActive || (await prisma.category.findMany()).some(c=>lineage(products,productCategoryId).includes(c.id) && !c.isActive)) throw new AppError({message:"This category is inactive",statusCode:400,code:"CATEGORY_INACTIVE"});
    const childCount = await prisma.productCategory.count({ where: { parentId: productCategoryId, isActive:true } });
    if (childCount > 0) {
      throw new AppError({ message: "Choose a more specific subcategory", statusCode: 400, code: "CATEGORY_NOT_LEAF" });
    }
  }

  async createListing({ actorUserId, name, description, price = 0, type, categoryId, productCategoryId, serviceCategoryId, bookingMode, booking, items, shopCategoryId, media, customFields, featured, onlinePaymentEnabled, originalPrice, discountPercent, isNew, sku, inventory, lat, lng, address }) {
    const provider = await this.getProviderForUser(actorUserId);

    const normalizedType = String(type ?? "").toLowerCase();
    if (!["service", "product"].includes(normalizedType)) {
      throw new AppError({ message: "Invalid type", statusCode: 400, code: "INVALID_TYPE" });
    }
    await this.assertShopCategoryOwnership({ shopCategoryId, providerId: provider.id });
    let bookingFields = { bookingMode: "none", booking: {} };
    let normalizedItems = [];
    if (normalizedType === "product") {
      await this.assertProductCategory(productCategoryId, provider.categoryId);
    } else {
      const { isRenting } = await this.assertServiceCategory(serviceCategoryId, provider.categoryId);
      if (isRenting) {
        if (!Number.isFinite(lat) || Math.abs(lat) > 90 || !Number.isFinite(lng) || Math.abs(lng) > 180) {
          throw new AppError({ message: "Confirm the property location", statusCode: 400, code: "RENTAL_LOCATION_REQUIRED" });
        }
        if (!media?.imageUrl) {
          throw new AppError({ message: "Add a cover photo for the rental", statusCode: 400, code: "RENTAL_PHOTO_REQUIRED" });
        }
        if (!Number.isFinite(Number(price)) || Number(price) <= 0) {
          throw new AppError({ message: "Enter a monthly rent greater than zero", statusCode: 400, code: "RENTAL_PRICE_REQUIRED" });
        }
      }
      await this.assertRequiredAnswers(serviceCategoryId, customFields);
      bookingFields = this.normalizeBooking({ bookingMode, booking, price });
      normalizedItems = normalizeServiceItems(items);
      await this.guardService({ name, description, customFields, booking: bookingFields.booking, items: normalizedItems, imageUrls: [media?.imageUrl, ...(media?.gallery ?? [])].filter(Boolean) });
    }

    if (discountPercent !== undefined && discountPercent !== null) {
      const dp = Number(discountPercent);
      if (!Number.isInteger(dp) || dp < 1 || dp > 100) {
        throw new AppError({ message: "discountPercent must be an integer between 1 and 100", statusCode: 400, code: "INVALID_DISCOUNT_PERCENT" });
      }
      const op = Number(originalPrice ?? 0);
      const p = Number(price ?? 0);
      if (op <= 0 || op < p) {
        throw new AppError({ message: "originalPrice is required when setting a discount and must be >= price", statusCode: 400, code: "INVALID_ORIGINAL_PRICE" });
      }
    }

    const obj = await prisma.serviceProduct.create({
      data: {
        providerId: provider.id,
        categoryId: normalizedType === "product" ? null : (categoryId !== undefined ? categoryId : provider.categoryId),
        productCategoryId: normalizedType === "product" ? productCategoryId : null,
        serviceCategoryId: normalizedType === "service" ? serviceCategoryId : null,
        ...bookingFields,
        items: normalizedItems,
        shopCategoryId: shopCategoryId ?? null,
        name,
        description: description ?? "",
        price,
        type: normalizedType,
        status: "approved",
        featured: Boolean(featured),
        media: media ?? {},
        customFields: customFields ?? {},
        onlinePaymentEnabled: onlinePaymentEnabled === undefined ? true : Boolean(onlinePaymentEnabled),
        originalPrice: originalPrice ?? 0,
        discountPercent: discountPercent !== undefined ? (discountPercent === null ? null : Number(discountPercent)) : null,
        isNew: Boolean(isNew),
        sku: sku !== undefined ? (sku === null ? null : String(sku)) : null,
        inventory: inventory !== undefined ? (inventory === null ? null : Math.max(0, Number(inventory) | 0)) : null,
        lat: lat !== undefined ? (lat === null ? null : Number(lat)) : null,
        lng: lng !== undefined ? (lng === null ? null : Number(lng)) : null,
        address: address !== undefined ? (address === null ? null : String(address)) : null
      }
    });
    return this._toDto(obj);
  }

  async updateListing({ actorUserId, listingId, updates }) {
    if (!listingId) {
      throw new AppError({ message: "Invalid listingId", statusCode: 400, code: "INVALID_LISTING_ID" });
    }

    const provider = await this.getProviderForUser(actorUserId);
    const listing = await prisma.serviceProduct.findFirst({ where: { id: listingId, providerId: provider.id } });
    if (!listing) {
      throw new AppError({ message: "Listing not found", statusCode: 404, code: "LISTING_NOT_FOUND" });
    }

    const update = {};
    if (updates.name !== undefined) update.name = updates.name;
    if (updates.description !== undefined) update.description = updates.description ?? "";
    if (updates.price !== undefined) update.price = updates.price;
    if (updates.categoryId !== undefined) update.categoryId = updates.categoryId;
    if (updates.productCategoryId !== undefined) update.productCategoryId = updates.productCategoryId;
    if (updates.serviceCategoryId !== undefined) update.serviceCategoryId = updates.serviceCategoryId;
    if (updates.shopCategoryId !== undefined) {
      await this.assertShopCategoryOwnership({ shopCategoryId: updates.shopCategoryId, providerId: provider.id });
      update.shopCategoryId = updates.shopCategoryId || null;
    }
    if (updates.media !== undefined) update.media = updates.media ?? {};
    if (updates.customFields !== undefined) update.customFields = updates.customFields ?? {};
    if (updates.featured !== undefined) update.featured = Boolean(updates.featured);
    if (updates.onlinePaymentEnabled !== undefined) update.onlinePaymentEnabled = Boolean(updates.onlinePaymentEnabled);
    if (updates.type !== undefined) {
      const normalizedType = String(updates.type ?? "").toLowerCase();
      if (!["service", "product"].includes(normalizedType)) {
        throw new AppError({ message: "Invalid type", statusCode: 400, code: "INVALID_TYPE" });
      }
      update.type = normalizedType;
    }
    if (updates.originalPrice !== undefined) update.originalPrice = updates.originalPrice ?? 0;
    if (updates.isNew !== undefined) update.isNew = Boolean(updates.isNew);
    if (updates.sku !== undefined) update.sku = updates.sku === null ? null : String(updates.sku);
    if (updates.inventory !== undefined) update.inventory = updates.inventory === null ? null : Math.max(0, Number(updates.inventory) | 0);
    if (updates.lat !== undefined) update.lat = updates.lat === null ? null : Number(updates.lat);
    if (updates.lng !== undefined) update.lng = updates.lng === null ? null : Number(updates.lng);
    if (updates.address !== undefined) update.address = updates.address === null ? null : String(updates.address);
    if (updates.discountPercent !== undefined) {
      if (updates.discountPercent === null) {
        update.discountPercent = null;
      } else {
        const dp = Number(updates.discountPercent);
        if (!Number.isInteger(dp) || dp < 1 || dp > 100) {
          throw new AppError({ message: "discountPercent must be an integer between 1 and 100", statusCode: 400, code: "INVALID_DISCOUNT_PERCENT" });
        }
        const candidatePrice = Number(update.price ?? updates.originalPrice ?? listing.price ?? 0);
        const candidateOriginal = Number(update.originalPrice ?? updates.price ?? listing.originalPrice ?? 0);
        if (candidateOriginal <= 0 || candidateOriginal < candidatePrice) {
          throw new AppError({ message: "originalPrice is required when setting a discount and must be >= price", statusCode: 400, code: "INVALID_ORIGINAL_PRICE" });
        }
        update.discountPercent = dp;
      }
    }

    const effectiveType = update.type ?? listing.type;
    const productCategoryChanging = updates.productCategoryId !== undefined && updates.productCategoryId !== listing.productCategoryId;
    const becomingProduct = effectiveType === "product" && listing.type !== "product";
    const becomingService = effectiveType === "service" && listing.type !== "service";
    if (effectiveType === "product" && (productCategoryChanging || becomingProduct)) {
      await this.assertProductCategory(update.productCategoryId !== undefined ? update.productCategoryId : listing.productCategoryId, provider.categoryId);
    }
    if (becomingProduct) update.categoryId = null;
    if (becomingProduct) {
      update.serviceCategoryId = null;
      update.bookingMode = "none";
      update.booking = {};
      update.items = [];
    }
    if (becomingService) update.productCategoryId = null;

    if (effectiveType === "service") {
      const nextCategoryId = update.serviceCategoryId !== undefined ? update.serviceCategoryId : listing.serviceCategoryId;
      if (update.serviceCategoryId !== undefined || becomingService) await this.assertServiceCategory(nextCategoryId, provider.categoryId);
      const nextFields = update.customFields !== undefined ? update.customFields : listing.customFields;
      if (nextCategoryId && (update.customFields !== undefined || update.serviceCategoryId !== undefined)) await this.assertRequiredAnswers(nextCategoryId, nextFields);

      const bookingTouched = updates.bookingMode !== undefined || updates.booking !== undefined || updates.price !== undefined;
      let nextBooking = listing.booking;
      if (bookingTouched) {
        const normalized = this.normalizeBooking({
          bookingMode: updates.bookingMode !== undefined ? updates.bookingMode : listing.bookingMode,
          booking: updates.booking !== undefined ? updates.booking : listing.booking,
          price: update.price !== undefined ? update.price : listing.price
        });
        update.bookingMode = normalized.bookingMode;
        update.booking = normalized.booking;
        nextBooking = normalized.booking;
      }

      let nextItems = listing.items;
      if (updates.items !== undefined) {
        update.items = normalizeServiceItems(updates.items);
        nextItems = update.items;
      }

      const textTouched = ["name", "description", "customFields"].some((k) => update[k] !== undefined) || updates.booking !== undefined || updates.items !== undefined || update.media !== undefined;
      if (textTouched) {
        const media = update.media !== undefined ? update.media : null;
        await this.guardService({
          name: update.name ?? listing.name,
          description: update.description ?? listing.description,
          customFields: nextFields,
          booking: nextBooking,
          items: nextItems,
          imageUrls: media ? [media.imageUrl, ...(media.gallery ?? [])].filter(Boolean) : []
        });
      }
    }

    const updated = await prisma.serviceProduct.update({ where: { id: listingId }, data: update });

    return this._toDto(updated);
  }

  async deleteListing({ actorUserId, listingId }) {
    if (!listingId) {
      throw new AppError({ message: "Invalid listingId", statusCode: 400, code: "INVALID_LISTING_ID" });
    }

    const provider = await this.getProviderForUser(actorUserId);
    const deleted = await prisma.serviceProduct.deleteMany({ where: { id: listingId, providerId: provider.id } });
    if (!deleted.count) {
      throw new AppError({ message: "Listing not found", statusCode: 404, code: "LISTING_NOT_FOUND" });
    }

    return { deleted: true };
  }

  async bumpSoldCounts(items) {
    if (!Array.isArray(items)) return;
    for (const { listingId, qty } of items) {
      if (!listingId || !qty) continue;
      await prisma.serviceProduct.updateMany({
        where: { id: listingId },
        data: { soldCount: { increment: Math.max(1, Number(qty) | 0) } }
      });
    }
  }

  // Public so other services (recommendations) build listing DTOs the same way the listing pages do.
  toDto(i, provider, distanceKm) {
    return this._toDto(i, provider, distanceKm);
  }

  _toDto(i, provider, distanceKm) {
    return {
      id: i.id,
      providerId: i.providerId,
      provider: provider
        ? {
            id: provider.id,
            businessName: provider.businessName,
            onlinePaymentsEnabled: provider.onlinePaymentsEnabled,
            district: provider.district ?? null,
            // Only present on the single-listing page, which selects the extra seller fields.
            ...(provider.ratingAvg !== undefined
              ? {
                  ratingAvg: provider.ratingAvg,
                  ratingCount: provider.ratingCount,
                  memberSince: provider.createdAt,
                  avatarUrl: provider.media?.avatarUrl ?? null,
                  productCount: provider.productCount
                }
              : {})
          }
        : undefined,
      ...(distanceKm !== undefined ? { distanceKm: Math.round(distanceKm * 10) / 10 } : {}),
      categoryId: i.categoryId,
      productCategoryId: i.productCategoryId,
      serviceCategoryId: i.serviceCategoryId ?? null,
      bookingMode: i.bookingMode ?? "none",
      booking: i.bookingMode && i.bookingMode !== "none" ? normalizeBookingConfig(i.booking) : null,
      items: Array.isArray(i.items) ? i.items : [],
      shopCategoryId: i.shopCategoryId,
      name: i.name,
      description: i.description,
      price: i.price,
      originalPrice: i.originalPrice,
      discountPercent: i.discountPercent,
      isNew: Boolean(i.isNew),
      soldCount: Number(i.soldCount ?? 0),
      viewCount: Number(i.viewCount ?? 0),
      sku: i.sku ?? null,
      inventory: i.inventory ?? null,
      status: i.status,
      type: i.type,
      featured: i.featured,
      media: i.media,
      customFields: i.customFields,
      availability: i.availability,
      onlinePaymentEnabled: i.onlinePaymentEnabled,
      lat: i.lat ?? null,
      lng: i.lng ?? null,
      address: i.address ?? null,
      createdAt: i.createdAt,
      updatedAt: i.updatedAt
    };
  }

  async listMine({ actorUserId, page = 1, limit = 50, type, status, shopCategoryId }) {
    const provider = await this.getProviderForUser(actorUserId);
    const normalizedPage = Math.max(1, Number(page) || 1);
    const normalizedLimit = Math.min(100, Math.max(1, Number(limit) || 50));
    const where = { providerId: provider.id };
    if (type) where.type = String(type).toLowerCase();
    if (status) where.status = String(status).toLowerCase();
    if (shopCategoryId) where.shopCategoryId = shopCategoryId;

    const [items, total] = await Promise.all([
      prisma.serviceProduct.findMany({
        where,
        orderBy: { createdAt: "desc" },
        skip: (normalizedPage - 1) * normalizedLimit,
        take: normalizedLimit
      }),
      prisma.serviceProduct.count({ where })
    ]);

    return {
      items: items.map((i) => this._toDto(i)),
      page: normalizedPage,
      limit: normalizedLimit,
      total
    };
  }

  async listByProvider({ providerId, page = 1, limit = 20, type, shopCategoryId }) {
    if (!providerId) {
      throw new AppError({ message: "Invalid providerId", statusCode: 400, code: "INVALID_PROVIDER_ID" });
    }

    const provider = await prisma.provider.findUnique({ where: { id: providerId } });
    if (!provider || !provider.isApproved || provider.moderationStatus !== "approved") {
      throw new AppError({ message: "Provider not found", statusCode: 404, code: "PROVIDER_NOT_FOUND" });
    }

    const normalizedPage = Math.max(1, Number(page) || 1);
    const normalizedLimit = Math.min(100, Math.max(1, Number(limit) || 20));
    const skip = (normalizedPage - 1) * normalizedLimit;

    const filter = { providerId: provider.id, status: "approved" };
    if (type) {
      const normalizedType = String(type ?? "").toLowerCase();
      if (!["service", "product"].includes(normalizedType)) {
        throw new AppError({ message: "Invalid type", statusCode: 400, code: "INVALID_TYPE" });
      }
      filter.type = normalizedType;
    }
    if (shopCategoryId) filter.shopCategoryId = shopCategoryId;

    const [items, total] = await Promise.all([
      prisma.serviceProduct.findMany({
        where: filter,
        orderBy: { createdAt: "desc" },
        skip,
        take: normalizedLimit
      }),
      prisma.serviceProduct.count({ where: filter })
    ]);

    return {
      items: items.map((i) => this._toDto(i)),
      page: normalizedPage,
      limit: normalizedLimit,
      total
    };
  }

  // A product's productCategoryId is always a leaf (assertProductCategory), but a shop category
  // page can be clicked on any ancestor of that leaf - so browsing "Electronics" has to match
  // every product filed under any of its descendant subcategories, not just
  // productCategoryId === "Electronics" itself.
  async _expandProductCategoryIds(productCategoryId) {
    const rows = await prisma.productCategory.findMany({ select: { id: true, parentId: true } });
    const childrenByParent = new Map();
    for (const row of rows) {
      if (!row.parentId) continue;
      if (!childrenByParent.has(row.parentId)) childrenByParent.set(row.parentId, []);
      childrenByParent.get(row.parentId).push(row.id);
    }
    const ids = [productCategoryId];
    const queue = [productCategoryId];
    while (queue.length) {
      const current = queue.shift();
      for (const childId of childrenByParent.get(current) ?? []) {
        ids.push(childId);
        queue.push(childId);
      }
    }
    return ids;
  }

  // A provider's own ShopCategory subtree (browsing a parent shop category matches its children too).
  async _expandShopCategoryIds(shopCategoryId) {
    const rows = await prisma.shopCategory.findMany({ select: { id: true, parentId: true } });
    const childrenByParent = new Map();
    for (const row of rows) {
      if (!row.parentId) continue;
      if (!childrenByParent.has(row.parentId)) childrenByParent.set(row.parentId, []);
      childrenByParent.get(row.parentId).push(row.id);
    }
    const ids = [shopCategoryId];
    for (let i = 0; i < ids.length; i += 1) ids.push(...(childrenByParent.get(ids[i]) ?? []));
    return ids;
  }

  async _expandServiceCategoryIds(serviceCategoryId) {
    const rows = await prisma.serviceCategory.findMany({ select: { id: true, parentId: true } });
    const childrenByParent = new Map();
    for (const row of rows) {
      if (!row.parentId) continue;
      if (!childrenByParent.has(row.parentId)) childrenByParent.set(row.parentId, []);
      childrenByParent.get(row.parentId).push(row.id);
    }
    const ids = [serviceCategoryId];
    for (let i = 0; i < ids.length; i += 1) ids.push(...(childrenByParent.get(ids[i]) ?? []));
    return ids;
  }

  async _buildPublicFilter({ countryId, cultureId, type, q, ai, serviceCategoryId, bookable, categoryId, productCategoryId, shopCategoryId, providerId, discountOnly, isNew, newArrivals, district, minPrice, maxPrice }) {
    const filter = { status: "approved" };

    let normalizedType = null;
    if (type) {
      normalizedType = String(type ?? "").toLowerCase();
      if (!["service", "product"].includes(normalizedType)) {
        throw new AppError({ message: "Invalid type", statusCode: 400, code: "INVALID_TYPE" });
      }
      filter.type = normalizedType;
    }

    if (q && ai && (ai.terms.length || ai.productCategoryIds.length || ai.serviceCategoryIds.length || ai.listingServiceCategoryIds?.length)) {
      filter.AND = [...(filter.AND ?? []), { OR: await this._aiSearchClauses(String(q).trim(), ai) }];
    } else if (q) {
      filter.name = { contains: String(q).trim() };
    }
    if (shopCategoryId) filter.shopCategoryId = { in: await this._expandShopCategoryIds(shopCategoryId) };
    if (serviceCategoryId) filter.serviceCategoryId = { in: await this._expandServiceCategoryIds(serviceCategoryId) };
    // Retired service categories (and their listings) stay in the database but are no longer
    // customer-discoverable - only categories still active (e.g. "Renting") can surface here.
    if (normalizedType !== "product") {
      const activeServiceCategoryIds = await this._activeServiceCategoryIds();
      if (filter.serviceCategoryId) {
        filter.serviceCategoryId = { in: filter.serviceCategoryId.in.filter((id) => activeServiceCategoryIds.includes(id)) };
      } else {
        filter.AND = [
          ...(filter.AND ?? []),
          { OR: [{ type: { not: "service" } }, { serviceCategoryId: { in: activeServiceCategoryIds } }] }
        ];
      }
    }
    if (bookable === "true" || bookable === true) filter.bookingMode = { not: "none" };
    if (discountOnly === "true" || discountOnly === true) filter.discountPercent = { not: null };
    if (isNew === "true" || isNew === true) filter.isNew = true;
    // "New arrivals" = flagged new OR listed in the last 30 days - the same rule the Shop homepage row uses.
    if (newArrivals === "true" || newArrivals === true) {
      const since = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000);
      filter.AND = [...(filter.AND ?? []), { OR: [{ isNew: true }, { createdAt: { gte: since } }] }];
    }
    const priceBounds = {};
    if (Number.isFinite(Number(minPrice)) && minPrice !== undefined && minPrice !== "") priceBounds.gte = Number(minPrice);
    if (Number.isFinite(Number(maxPrice)) && maxPrice !== undefined && maxPrice !== "") priceBounds.lte = Number(maxPrice);
    if (Object.keys(priceBounds).length) filter.price = priceBounds;

    const providerFilter = {
      isApproved: true,
      moderationStatus: "approved",
      ...(providerId ? { id: providerId } : {}),
      ...(district ? { district } : {})
    };
    if (normalizedType === "product" && productCategoryId) {
      const categoryIds = await this._expandProductCategoryIds(productCategoryId);
      filter.productCategoryId = { in: categoryIds };
      filter.provider = providerFilter;
    } else if (categoryId && !serviceCategoryId) {
      filter.OR = [
        { categoryId, provider: providerFilter },
        { categoryId: null, provider: { ...providerFilter, categoryId } }
      ];
    } else {
      filter.provider = providerFilter;
    }

    // Only providers that serve the chosen country / culture (or that don't restrict it).
    const audienceWhere = audienceProviderWhere({ countryId, cultureId });
    if (audienceWhere) filter.AND = [...(filter.AND ?? []), { provider: audienceWhere }];

    return filter;
  }

  _orderByForSort(sort) {
    switch (sort) {
      case "newest": return [{ createdAt: "desc" }];
      case "price_asc": return [{ price: "asc" }];
      case "price_desc": return [{ price: "desc" }];
      case "bestsellers": return [{ soldCount: "desc" }, { createdAt: "desc" }];
      case "featured": return [{ featured: "desc" }, { createdAt: "desc" }];
      default: return [{ createdAt: "desc" }];
    }
  }

  // One radius attempt: nearby providers -> their products (capped, distance-ranked). Returns []
  // if nothing matches at this radius, so the caller can widen and retry.
  async _rankedProductsWithinRadius({ lat, lng, radiusKm, useGeohash, filterBase, providerId, attrs = {} }) {
    const { orderedIds, distanceById } = await findNearbyProviderIds({ lat, lng, radiusKm, useGeohash });
    const nearbyProviderIds = providerId ? orderedIds.filter((id) => id === providerId) : orderedIds;
    if (!nearbyProviderIds.length) return [];

    const filter = { ...filterBase, provider: { id: { in: nearbyProviderIds } } };
    const candidates = await prisma.serviceProduct.findMany({
      where: filter,
      orderBy: [{ createdAt: "desc" }], // tiebreak only - real ranking is the distance sort below
      take: MAX_GEO_PRODUCTS,
      include: { provider: { select: PROVIDER_CARD_SELECT } }
    });

    const hasAttrs = Object.keys(attrs).length > 0;
    return candidates
      .filter((item) => !hasAttrs || matchesAttrs(item.customFields, attrs))
      .map((item) => ({ item, distanceKm: distanceById.get(item.providerId) }))
      .sort((a, b) => a.distanceKm - b.distanceKm || new Date(b.item.createdAt) - new Date(a.item.createdAt));
  }

  // One page of products for a plain (non-geo) filter. Attribute answers live inside the
  // customFields JSON, so when any are requested the match runs in memory over a capped candidate
  // set (already ordered by the DB); otherwise it stays a straight indexed query.
  async _fetchPage({ filter, attrs, sort, seed = "gabla", skip, take, q, ai }) {
    const include = { provider: { select: PROVIDER_CARD_SELECT } };
    if (sort === "discovery" || (q && (!sort || sort === "featured"))) {
      const candidates = await prisma.serviceProduct.findMany({
        where: filter,
        select: { id: true, productCategoryId: true, serviceCategoryId: true,
          ...(q ? {name: true} : {}),
          ...(Object.keys(attrs).length ? { customFields: true } : {}) },
        ...(sort !== "discovery" ? {orderBy: this._orderByForSort(sort)} : {}),
      });
      const matched = candidates.filter((item) => matchesAttrs(item.customFields, attrs));
      const ordered = rankSearchResults(sort === "discovery" ? discoveryOrder(matched, seed) : matched, q, ai);
      const pageIds = ordered.slice(skip, skip + take).map((item) => item.id);
      const rows = pageIds.length ? await prisma.serviceProduct.findMany({
        where: { ...filter, id: { in: pageIds } }, include,
      }) : [];
      const byId = new Map(rows.map((row) => [row.id, row]));
      return { items: pageIds.map((id) => byId.get(id)).filter(Boolean), total: matched.length };
    }
    const orderBy = this._orderByForSort(sort);
    if (!Object.keys(attrs).length) {
      const [items, total] = await Promise.all([
        prisma.serviceProduct.findMany({ where: filter, orderBy, skip, take, include }),
        prisma.serviceProduct.count({ where: filter })
      ]);
      return { items, total };
    }
    const candidates = await prisma.serviceProduct.findMany({ where: filter, orderBy, take: MAX_FILTER_CANDIDATES, include });
    const matched = candidates.filter((c) => matchesAttrs(c.customFields, attrs));
    return { items: matched.slice(skip, skip + take), total: matched.length };
  }

  // "What would you like to find nearby?": matching products and services, nearest first, each with a map pin.
  // The pin is the provider's area rounded to ~1 km, never their exact spot - exact location stays behind
  // the contact unlock. `centre` is where the map should open (the shopper, or the middle of their district).
  // Every service-taxonomy category id still active - i.e. still customer-discoverable. Retired
  // categories (and their listings) are kept in the database (isActive: false) rather than
  // deleted, so this just needs re-checking, not caching across the process lifetime.
  async _activeServiceCategoryIds() {
    const rows = await prisma.category.findMany({ where: { taxonomyKind: "service", isActive: true }, select: { id: true } });
    return rows.map((r) => r.id);
  }

  // Looks up the "Renting" ServiceCategory (created once via scripts/create-renting-category.mjs)
  // and its subtree, so the search below still works if it's ever given child categories later.
  async _rentingCategoryIds() {
    return rentalCategoryIds(prisma);
  }

  // Dedicated search for the Renting module. Houses are listings, not providers - one agent can
  // list several differently-located properties - so this ranks by the LISTING's own lat/lng
  // (falling back to its provider's when the listing didn't set one), unlike the provider-centric
  // marketplace geo-search above. The Renting category is small enough that, like the attrs match
  // elsewhere in this file, filtering runs in memory over a capped candidate set rather than in SQL.
  async searchRentals({
    lat, lng, radiusKm, q, propertyType, furnished, minBedrooms, minBathrooms, amenities,
    minPrice, maxPrice, sort = "newest", page = 1, limit = 20
  }) {
    const categoryIds = await this._rentingCategoryIds();
    if (!categoryIds.length) return { items: [], total: 0, page: 1, pages: 0 };

    const filter = { status: "approved", serviceCategoryId: { in: categoryIds } };
    const priceBounds = {};
    if (Number.isFinite(Number(minPrice)) && minPrice !== undefined && minPrice !== "") priceBounds.gte = Number(minPrice);
    if (Number.isFinite(Number(maxPrice)) && maxPrice !== undefined && maxPrice !== "") priceBounds.lte = Number(maxPrice);
    if (Object.keys(priceBounds).length) filter.price = priceBounds;
    if (q && String(q).trim()) {
      const needle = String(q).trim();
      filter.OR = [{ name: { contains: needle } }, { address: { contains: needle } }, { description: { contains: needle } }];
    }
    filter.provider = { isApproved: true, moderationStatus: "approved" };

    const candidates = await prisma.serviceProduct.findMany({
      where: filter,
      orderBy: [{ createdAt: "desc" }],
      take: MAX_FILTER_CANDIDATES,
      include: { provider: { select: { ...PROVIDER_CARD_SELECT, lat: true, lng: true } } }
    });

    const hasGeo = Number.isFinite(Number(lat)) && Number.isFinite(Number(lng)) && Number.isFinite(Number(radiusKm));
    const wantedAmenities = (Array.isArray(amenities) ? amenities : amenities ? [amenities] : [])
      .map((a) => String(a).trim())
      .filter(Boolean);

    const filtered = candidates
      .map((item) => {
        const effLat = item.lat ?? item.provider?.lat ?? null;
        const effLng = item.lng ?? item.provider?.lng ?? null;
        const distanceKm = hasGeo && effLat != null && effLng != null
          ? haversineDistanceKm(Number(lat), Number(lng), effLat, effLng)
          : null;
        return { item, effLat, effLng, distanceKm };
      })
      .filter(({ effLat, effLng, distanceKm }) => {
        if (!hasGeo) return true;
        if (effLat == null || effLng == null) return false;
        return distanceKm <= Number(radiusKm);
      })
      .filter(({ item }) => {
        const cf = item.customFields ?? {};
        if (propertyType && String(cf.propertyType ?? "") !== String(propertyType)) return false;
        if (furnished !== undefined) {
          const wantsFurnished = furnished === true || furnished === "true";
          const isFurnished = cf.furnished === true || cf.furnished === "true";
          if (isFurnished !== wantsFurnished) return false;
        }
        if (Number.isFinite(Number(minBedrooms)) && !(Number(cf.bedrooms) >= Number(minBedrooms))) return false;
        if (Number.isFinite(Number(minBathrooms)) && !(Number(cf.bathrooms) >= Number(minBathrooms))) return false;
        if (wantedAmenities.length) {
          const have = Array.isArray(cf.amenities) ? cf.amenities.map(String) : [];
          if (!wantedAmenities.every((a) => have.includes(a))) return false;
        }
        return true;
      });

    const sorted = filtered.sort((a, b) => {
      if (sort === "price_asc") return a.item.price - b.item.price;
      if (sort === "price_desc") return b.item.price - a.item.price;
      if (sort === "nearest" && hasGeo) return (a.distanceKm ?? Infinity) - (b.distanceKm ?? Infinity);
      return new Date(b.item.createdAt) - new Date(a.item.createdAt);
    });

    const normalizedLimit = Math.min(Math.max(Number(limit) || 20, 1), 100);
    const normalizedPage = Math.max(Number(page) || 1, 1);
    const start = (normalizedPage - 1) * normalizedLimit;
    const pageItems = sorted
      .slice(start, start + normalizedLimit)
      .map(({ item, distanceKm }) => ({ ...this._toDto(item, item.provider, distanceKm ?? undefined), isRental: true }));

    return {
      items: pageItems,
      total: sorted.length,
      page: normalizedPage,
      pages: Math.max(1, Math.ceil(sorted.length / normalizedLimit))
    };
  }

  async nearbyMap({ q, type, lat, lng, radiusKm = 15, district, around, limit = 40 }) {
    const normalizedLimit = Math.min(60, Math.max(1, Number(limit) || 40));
    const hasGeo = Number.isFinite(Number(lat)) && Number.isFinite(Number(lng));
    // Understand what the shopper means ("I want to eat" -> restaurants); null when AI is off or fails.
    const ai = q ? await this.aiSearchService?.expand(q) : null;
    const result = await this.publicList({
      q,
      ai,
      type,
      page: 1,
      limit: normalizedLimit,
      ...(hasGeo ? { lat: Number(lat), lng: Number(lng), radiusKm: Number(radiusKm) || 15 } : { district, around })
    });

    let centre = hasGeo ? { lat: Number(lat), lng: Number(lng) } : null;
    if (!centre && (district || around)) centre = await this._districtCentroid(district || around);

    const providerIds = [...new Set(result.items.map((i) => i.providerId))];
    const providers = providerIds.length
      ? await prisma.provider.findMany({ where: { id: { in: providerIds } }, select: { id: true, lat: true, lng: true } })
      : [];
    const spot = new Map(providers.map((p) => [p.id, p]));
    const round = (n) => Math.round(n * 100) / 100;

    const needle = String(q ?? "").trim().toLowerCase();
    const items = result.items
      .map((item) => {
        const p = spot.get(item.providerId);
        const pin = p?.lat != null && p?.lng != null ? { lat: round(p.lat), lng: round(p.lng) } : null;
        let distanceKm = item.distanceKm;
        if (distanceKm === undefined && pin && centre) distanceKm = Math.round(haversineDistanceKm(centre.lat, centre.lng, pin.lat, pin.lng) * 10) / 10;
        const matchedBy = !ai || String(item.name ?? "").toLowerCase().includes(needle) ? "exact" : "related";
        return { ...item, pin, matchedBy, ...(distanceKm !== undefined ? { distanceKm } : {}) };
      })
      // Direct matches first, then the things the AI understood, each group nearest first.
      .sort((a, b) => (a.matchedBy === "exact" ? 0 : 1) - (b.matchedBy === "exact" ? 0 : 1) || (a.distanceKm ?? Infinity) - (b.distanceKm ?? Infinity));

    return {
      items,
      total: result.total,
      centre,
      effectiveRadiusKm: result.effectiveRadiusKm ?? null,
      widened: Boolean(result.widened),
      interpretedAs: ai?.intent || null
    };
  }

  async publicList(args) {
    const ai = args.ai === undefined && args.q ? await this.aiSearchService?.expand(args.q) : args.ai;
    const result = await this._publicList({...args, ai});
    result.interpretedAs = ai?.intent || null;
    // Listings from providers that named the chosen country or culture come first (stable within each group).
    if (args.sort !== "discovery" && (args.countryId || args.cultureId) && result.items?.length) {
      const matched = await this.audienceService.matchedProviderIds(result.items.map((i) => i.providerId), [args.countryId, args.cultureId]);
      result.items = [...result.items.filter((i) => matched.has(i.providerId)), ...result.items.filter((i) => !matched.has(i.providerId))];
    }
    return result;
  }

  async _publicList({ page = 1, limit = 20, type, q, ai, countryId, cultureId, serviceCategoryId, bookable, categoryId, productCategoryId, shopCategoryId, providerId, sort, seed = "gabla", discountOnly, isNew, newArrivals, lat, lng, radiusKm, district, around, minPrice, maxPrice, attrs: rawAttrs }) {
    const normalizedPage = Math.max(1, Number(page) || 1);
    const normalizedLimit = Math.min(100, Math.max(1, Number(limit) || 20));
    const skip = (normalizedPage - 1) * normalizedLimit;
    const attrs = parseAttrs(rawAttrs);
    const baseArgs = { countryId, cultureId, type, q, ai, serviceCategoryId, bookable, categoryId, productCategoryId, shopCategoryId, providerId, discountOnly, isNew, newArrivals, minPrice, maxPrice };

    // "Arrange around my district": no exact position and no explicit location, default ordering ->
    // rank everything nearest-first from the middle of the shopper's district. An explicit sort
    // (cheapest, newest, ...) always wins, since it can't be combined with a distance order.
    let aroundApplied = false;
    const hasExplicitGeo = Number.isFinite(Number(lat)) && Number.isFinite(Number(lng)) && Number.isFinite(Number(radiusKm));
    if (around && !hasExplicitGeo && !district && (!sort || sort === "featured")) {
      const centre = await this._districtCentroid(around);
      if (centre) {
        lat = centre.lat;
        lng = centre.lng;
        radiusKm = NATIONWIDE_RADIUS_KM;
        aroundApplied = true;
      }
    }

    const hasGeo = Number.isFinite(Number(lat)) && Number.isFinite(Number(lng)) && Number.isFinite(Number(radiusKm));

    // Geo takes precedence over district when both are somehow present - redundant, not
    // conflicting, so no validation error; just ignore district in that case.
    if (hasGeo) {
      const filterBase = await this._buildPublicFilter({ ...baseArgs, providerId: undefined });
      const requestedRadiusKm = Number(radiusKm);
      const tierRadii = [requestedRadiusKm, requestedRadiusKm * RADIUS_WIDEN_MULTIPLIER, NATIONWIDE_RADIUS_KM];

      let ranked = [];
      let effectiveRadiusKm = requestedRadiusKm;
      let widened = false;
      for (let i = 0; i < tierRadii.length; i += 1) {
        const tierRadiusKm = tierRadii[i];
        ranked = await this._rankedProductsWithinRadius({
          lat: Number(lat),
          lng: Number(lng),
          radiusKm: tierRadiusKm,
          useGeohash: tierRadiusKm <= GEOHASH_SAFE_RADIUS_KM,
          filterBase,
          providerId,
          attrs
        });
        effectiveRadiusKm = tierRadiusKm;
        widened = i > 0;
        if (ranked.length > 0 || i === tierRadii.length - 1) break;
      }

      const total = ranked.length;
      const ordered = sort === "discovery" ? rankSearchResults(discoveryOrder(ranked, seed, (entry) => entry.item), q, ai, entry => entry.item) : ranked;
      const pageItems = ordered.slice(skip, skip + normalizedLimit);

      return {
        // Distances from a district's middle would read as "km from you", so they are left off.
        items: pageItems.map(({ item, distanceKm }) => this._toDto(item, item.provider, aroundApplied ? undefined : distanceKm)),
        page: normalizedPage,
        limit: normalizedLimit,
        total,
        effectiveRadiusKm: aroundApplied ? null : effectiveRadiusKm,
        effectiveDistrict: null,
        widened: aroundApplied ? false : widened,
        arrangedAround: aroundApplied ? around : null
      };
    }

    if (district) {
      let filter = await this._buildPublicFilter({ ...baseArgs, district });
      let result = await this._fetchPage({ filter, attrs, sort, seed, skip, q, ai, take: normalizedLimit });
      let effectiveDistrict = district;
      let widened = false;

      if (result.total === 0) {
        filter = await this._buildPublicFilter(baseArgs);
        result = await this._fetchPage({ filter, attrs, sort, seed, skip, q, ai, take: normalizedLimit });
        effectiveDistrict = null;
        widened = true;
      }

      return {
        items: result.items.map((i) => this._toDto(i, i.provider)),
        page: normalizedPage,
        limit: normalizedLimit,
        total: result.total,
        effectiveRadiusKm: null,
        effectiveDistrict,
        widened
      };
    }

    const filter = await this._buildPublicFilter(baseArgs);
    const result = await this._fetchPage({ filter, attrs, sort, seed, skip, q, ai, take: normalizedLimit });

    return {
      items: result.items.map((i) => this._toDto(i, i.provider)),
      page: normalizedPage,
      limit: normalizedLimit,
      total: result.total,
      effectiveRadiusKm: null,
      effectiveDistrict: null,
      widened: false
    };
  }

  // Sidebar data for the Jiji-style browse page: how many products each filter option would
  // return. Every group's counts ignore that group's OWN selection (so ticking "Apple" still shows
  // what "Dell" would add) but respect every other active filter, and all of it is scoped to the
  // chosen location, so numbers always match what the result grid would show.
  async facets({ countryId, cultureId, type, q, serviceCategoryId, bookable, categoryId, productCategoryId, shopCategoryId, providerId, discountOnly, isNew, newArrivals, lat, lng, radiusKm, district, minPrice, maxPrice, attrs: rawAttrs }) {
    const ai = q ? await this.aiSearchService?.expand(q) : null;
    const attrs = parseAttrs(rawAttrs);
    const hasGeo = Number.isFinite(Number(lat)) && Number.isFinite(Number(lng)) && Number.isFinite(Number(radiusKm));
    const filter = await this._buildPublicFilter({ countryId, cultureId, type, q, ai, serviceCategoryId, bookable, categoryId, productCategoryId, shopCategoryId, providerId, discountOnly, isNew, newArrivals });

    let geo = null;
    if (hasGeo) {
      const requestedRadiusKm = Number(radiusKm);
      const tierRadii = [requestedRadiusKm, requestedRadiusKm * RADIUS_WIDEN_MULTIPLIER, NATIONWIDE_RADIUS_KM];
      for (let i = 0; i < tierRadii.length; i += 1) {
        const found = await findNearbyProviderIds({
          lat: Number(lat),
          lng: Number(lng),
          radiusKm: tierRadii[i],
          useGeohash: tierRadii[i] <= GEOHASH_SAFE_RADIUS_KM
        });
        geo = { ids: new Set(found.orderedIds), effectiveRadiusKm: tierRadii[i], widened: i > 0 };
        if (found.orderedIds.length || i === tierRadii.length - 1) break;
      }
    }

    const rows = await prisma.serviceProduct.findMany({
      where: filter,
      select: {
        id: true,
        providerId: true,
        price: true,
        discountPercent: true,
        productCategoryId: true,
        serviceCategoryId: true,
        shopCategoryId: true,
        customFields: true,
        provider: { select: { district: true } }
      },
      orderBy: [{ createdAt: "desc" }],
      take: MAX_FACET_CANDIDATES
    });

    const minP = Number.isFinite(Number(minPrice)) && minPrice !== undefined && minPrice !== "" ? Number(minPrice) : null;
    const maxP = Number.isFinite(Number(maxPrice)) && maxPrice !== undefined && maxPrice !== "" ? Number(maxPrice) : null;
    const wantDiscount = discountOnly === "true" || discountOnly === true;

    // `skip` names the one filter group to ignore for this particular count.
    const passes = (row, skip) => {
      if (geo && skip !== "district" && !geo.ids.has(row.providerId)) return false;
      if (!geo && district && skip !== "district" && row.provider?.district !== district) return false;
      const price = Number(row.price);
      if (skip !== "price" && ((minP !== null && price < minP) || (maxP !== null && price > maxP))) return false;
      if (skip !== "discount" && wantDiscount && row.discountPercent == null) return false;
      return matchesAttrs(row.customFields, attrs, skip?.startsWith("attr:") ? skip.slice(5) : undefined);
    };

    const matching = rows.filter((r) => passes(r));

    const countBy = (list, valuesOf) => {
      const counts = new Map();
      for (const row of list) for (const v of new Set(valuesOf(row))) counts.set(v, (counts.get(v) ?? 0) + 1);
      return counts;
    };

    const attributes = {};
    const attrKeys = new Set();
    for (const row of rows) for (const key of Object.keys(row.customFields ?? {})) attrKeys.add(key);
    for (const key of attrKeys) {
      const subset = rows.filter((r) => passes(r, `attr:${key}`));
      const counts = countBy(subset, (r) => {
        const raw = r.customFields?.[key];
        if (typeof raw === "boolean") return raw ? ["true"] : [];
        if (typeof raw === "number") return [];
        return answerValues(r.customFields, key).filter((v) => v.length <= 40);
      });
      if (counts.size) {
        attributes[key] = [...counts.entries()].map(([value, count]) => ({ value, count })).sort((a, b) => b.count - a.count || a.value.localeCompare(b.value));
      }
    }

    const priceSubset = rows.filter((r) => passes(r, "price")).map((r) => Number(r.price)).sort((a, b) => a - b);
    let buckets = [];
    if (priceSubset.length) {
      const edges = [];
      for (const q of [0.2, 0.4, 0.6, 0.8]) {
        const edge = niceRound(priceSubset[Math.min(priceSubset.length - 1, Math.floor(priceSubset.length * q))]);
        if (edge > 0 && edge > (edges[edges.length - 1] ?? 0)) edges.push(edge);
      }
      const bounds = [null, ...edges, null];
      buckets = bounds.slice(0, -1).map((lo, i) => {
        const hi = bounds[i + 1];
        const count = priceSubset.filter((p) => (lo === null || p >= lo) && (hi === null || p < hi)).length;
        return { min: lo, max: hi, count };
      }).filter((b) => b.count > 0);
    }

    // The location list always offers every district, whichever location is currently applied.
    const districtCounts = countBy(
      rows.filter((r) => passes(r, "district")),
      (r) => (r.provider?.district ? [r.provider.district] : [])
    );
    const categoryCounts = Object.fromEntries(countBy(matching, (r) => (r.productCategoryId ? [r.productCategoryId] : [])));

    return {
      total: matching.length,
      price: { min: priceSubset[0] ?? null, max: priceSubset[priceSubset.length - 1] ?? null, buckets },
      attributes,
      districts: [...districtCounts.entries()].map(([name, count]) => ({ name, count })).sort((a, b) => b.count - a.count || a.name.localeCompare(b.name)),
      categoryCounts,
      serviceCategoryCounts: Object.fromEntries(countBy(matching, (r) => (r.serviceCategoryId ? [r.serviceCategoryId] : []))),
      shopCategoryCounts: Object.fromEntries(countBy(matching, (r) => (r.shopCategoryId ? [r.shopCategoryId] : []))),
      discountCount: rows.filter((r) => passes(r, "discount") && r.discountPercent != null).length,
      truncated: rows.length >= MAX_FACET_CANDIDATES,
      ...(geo ? { effectiveRadiusKm: geo.effectiveRadiusKm, widened: geo.widened } : {})
    };
  }

  async listNewArrivals({ limit = 6, type }) {
    const normalizedLimit = Math.min(60, Math.max(1, Number(limit) || 6));
    const filter = await this._buildPublicFilter({ type });
    const thirtyDaysAgo = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000);
    filter.OR = [
      { ...filter, isNew: true },
      { ...filter, createdAt: { gte: thirtyDaysAgo } }
    ];
    delete filter.isNew;
    delete filter.createdAt;
    const rows = await prisma.serviceProduct.findMany({
      where: {
        status: "approved",
        provider: filter.provider,
        OR: [
          { isNew: true, ...(type ? { type } : {}) },
          { createdAt: { gte: thirtyDaysAgo }, ...(type ? { type } : {}) }
        ]
      },
      orderBy: [{ createdAt: "desc" }],
      take: normalizedLimit,
      include: { provider: { select: PROVIDER_CARD_SELECT } }
    });
    return { items: rows.map((r) => this._toDto(r, r.provider)), total: rows.length };
  }

  async listBestSellers({ limit = 3, type }) {
    const normalizedLimit = Math.min(60, Math.max(1, Number(limit) || 3));
    const filter = await this._buildPublicFilter({ type });
    const rows = await prisma.serviceProduct.findMany({
      where: {
        status: "approved",
        provider: filter.provider,
        ...(type ? { type } : {})
      },
      orderBy: [{ soldCount: "desc" }, { createdAt: "desc" }],
      take: normalizedLimit,
      include: { provider: { select: PROVIDER_CARD_SELECT } }
    });
    return { items: rows.map((r) => this._toDto(r, r.provider)), total: rows.length };
  }

  async listFeatured({ limit = 4, type }) {
    const normalizedLimit = Math.min(60, Math.max(1, Number(limit) || 4));
    const filter = await this._buildPublicFilter({ type });
    const rows = await prisma.serviceProduct.findMany({
      where: {
        status: "approved",
        featured: true,
        provider: filter.provider,
        ...(type ? { type } : {})
      },
      orderBy: [{ createdAt: "desc" }],
      take: normalizedLimit,
      include: { provider: { select: PROVIDER_CARD_SELECT } }
    });
    return { items: rows.map((r) => this._toDto(r, r.provider)), total: rows.length };
  }

  _rentalSummary(item) {
    const customFields = Object.fromEntries(
      ["propertyType", "bedrooms", "bathrooms", "furnished", "neighbourhood"]
        .filter((key) => item.customFields?.[key] !== undefined)
        .map((key) => [key, item.customFields[key]])
    );
    const round = (coordinate) => coordinate == null ? null : Math.round(coordinate * 1000) / 1000;
    return {
      ...item, isRental: true, description: null, address: null, customFields,
      lat: round(item.lat), lng: round(item.lng),
      media: { imageUrl: item.media?.imageUrl ?? item.media?.gallery?.[0] ?? null, gallery: [] },
      booking: null, items: [], availability: {}
    };
  }

  async publicCoinPreviews(result) {
    if (!result.items?.some((item) => item.type === "service")) return result;
    const [categories, config] = await Promise.all([this._rentingCategoryIds(), coinSettings(prisma)]);
    if (!config.rentalPreviewCoins) return result;
    return {
      ...result,
      items: result.items.map((item) => categories.includes(item.serviceCategoryId) ? this._rentalSummary(item) : item)
    };
  }

  async getPublicListing({ listingId, viewerId }) {
    if (!listingId) {
      throw new AppError({ message: "Invalid listingId", statusCode: 400, code: "INVALID_LISTING_ID" });
    }
    const listing = await prisma.serviceProduct.findUnique({
      where: { id: listingId },
      include: {
        provider: {
          select: {
            id: true,
            userId: true,
            businessName: true,
            isApproved: true,
            moderationStatus: true,
            onlinePaymentsEnabled: true,
            district: true,
            ratingAvg: true,
            ratingCount: true,
            createdAt: true,
            media: true
          }
        }
      }
    });
    if (
      !listing ||
      listing.status !== "approved" ||
      !listing.provider?.isApproved ||
      listing.provider.moderationStatus !== "approved"
    ) {
      throw new AppError({ message: "Listing not found", statusCode: 404, code: "LISTING_NOT_FOUND" });
    }
    prisma.serviceProduct.update({ where: { id: listingId }, data: { viewCount: { increment: 1 } } })
      .catch(() => {});
    const productCount = await prisma.serviceProduct.count({
      where: { providerId: listing.providerId, status: "approved", type: listing.type }
    });
    const isRental = listing.type === "service" && (await this._rentingCategoryIds()).includes(listing.serviceCategoryId);
    const result = { ...this._toDto(listing, { ...listing.provider, productCount }), isRental };
    if (!isRental || viewerId === listing.provider.userId) return result;
    const config = await coinSettings(prisma);
    if (!config.rentalPreviewCoins) return result;
    const access = viewerId && await prisma.rentalPreview.findUnique({
      where: { userId_listingId: { userId: viewerId, listingId } }
    });
    return access ? result : this._rentalSummary(result);
  }

  // "Similar products": same leaf category first, widening to its siblings, ranked so the first few
  // really are alternatives a buyer would compare - same brand and matching specs, a comparable
  // price, and nearby sellers ahead of far ones. Everything else is a tiebreak on recency.
  async similar({ listingId, limit = 8 }) {
    if (!listingId) {
      throw new AppError({ message: "Invalid listingId", statusCode: 400, code: "INVALID_LISTING_ID" });
    }
    const take = Math.min(24, Math.max(1, Number(limit) || 8));
    const base = await prisma.serviceProduct.findUnique({
      where: { id: listingId },
      include: { provider: { select: { id: true, district: true, lat: true, lng: true } } }
    });
    if (!base || base.status !== "approved") {
      throw new AppError({ message: "Listing not found", statusCode: 404, code: "LISTING_NOT_FOUND" });
    }

    const where = {
      status: "approved",
      id: { not: base.id },
      type: base.type,
      provider: { isApproved: true, moderationStatus: "approved" }
    };
    if (base.productCategoryId) {
      const category = await prisma.productCategory.findUnique({ where: { id: base.productCategoryId }, select: { parentId: true } });
      where.productCategoryId = { in: await this._expandProductCategoryIds(category?.parentId ?? base.productCategoryId) };
    } else if (base.categoryId) {
      where.categoryId = base.categoryId;
    } else {
      where.providerId = base.providerId;
    }

    const include = { provider: { select: { ...PROVIDER_CARD_SELECT, lat: true, lng: true } } };
    const exact = base.productCategoryId ? await prisma.serviceProduct.findMany({
      where: { ...where, productCategoryId: base.productCategoryId },
      orderBy: [{ createdAt: "desc" }], take: 150, include,
    }) : [];
    const broader = exact.length >= take ? [] : await prisma.serviceProduct.findMany({
      where: { ...where, ...(base.productCategoryId ? { AND: [{ productCategoryId: { not: base.productCategoryId } }] } : {}) },
      orderBy: [{ createdAt: "desc" }], take: 150, include,
    });
    const candidates = [...exact, ...broader];

    const basePrice = Number(base.price) || 0;
    const baseBrand = new Set([...answerValues(base.customFields, "brand"), ...answerValues(base.customFields, "make")]);
    const scored = candidates.map((item) => {
      let score = item.productCategoryId === base.productCategoryId ? 40 : 20;

      const brands = [...answerValues(item.customFields, "brand"), ...answerValues(item.customFields, "make")];
      if (brands.some((b) => baseBrand.has(b))) score += 15;

      let shared = 0;
      for (const key of Object.keys(base.customFields ?? {})) {
        if (key === "brand" || key === "make") continue;
        const mine = answerValues(base.customFields, key);
        if (mine.length && answerValues(item.customFields, key).some((v) => mine.includes(v))) shared += 1;
      }
      score += Math.min(shared, 5) * 2;

      const price = Number(item.price) || 0;
      if (basePrice > 0 && price > 0) {
        const ratio = Math.min(basePrice, price) / Math.max(basePrice, price);
        if (ratio >= 0.4) score += 20 * ratio;
      }

      let distanceKm;
      if (base.provider?.lat != null && item.provider?.lat != null) {
        distanceKm = haversineDistanceKm(base.provider.lat, base.provider.lng, item.provider.lat, item.provider.lng);
        score += distanceKm <= 5 ? 12 : distanceKm <= 25 ? 8 : distanceKm <= 100 ? 4 : 0;
      } else if (base.provider?.district && item.provider?.district === base.provider.district) {
        score += 8;
      }

      if (item.featured) score += 3;
      score += Math.min(Number(item.soldCount) || 0, 10) * 0.2;
      return { item, score, distanceKm };
    });

    scored.sort((a, b) => Number(b.item.productCategoryId === base.productCategoryId) - Number(a.item.productCategoryId === base.productCategoryId) || b.score - a.score || new Date(b.item.createdAt) - new Date(a.item.createdAt));
    const picked = scored.slice(0, take);
    return {
      items: picked.map(({ item, distanceKm }) => this._toDto(item, item.provider, distanceKm)),
      total: picked.length
    };
  }
}
