import { createHash } from "node:crypto";
import { prisma } from "../config/db.js";
import { AppError } from "../utils/AppError.js";
import { haversineDistanceKm } from "../utils/geohash.js";
import { coinSettings, debitPreviewCoins, ensureWallet } from "./coinWallet.service.js";

const approved = { isApproved: true, moderationStatus: "approved" };
const publishedVenue = { active: true, provider: approved };
const venueFields = {
  id: true, name: true, address: true, lat: true, lng: true, info: true, photos: true
};
const spaceFields = {
  id: true, name: true, info: true, capacity: true, amenities: true, photos: true,
  weekdays: true, opensMinute: true, closesMinute: true
};
const packageFields = { id: true, name: true, info: true, baseUgx: true, extras: true, updatedAt: true };
const bookingFields = {
  id: true, spaceId: true, startsAt: true, endsAt: true, guests: true,
  totalUgx: true, details: true, note: true, status: true, source: true,
  user: { select: { name: true } },
  space: { select: { venue: { select: { id: true, provider: { select: { userId: true } } } } } }
};
const order = [{ name: "asc" }, { id: "asc" }];
const blockingStatuses = { in: ["confirmed", "blocked"] };
const dayMs = 86_400_000;
const minuteMs = 60_000;
const kampalaOffset = 180 * minuteMs;
const bookingPageSize = 24;
const contactCost = 1;

const fail = (statusCode, code, message) => new AppError({ statusCode, code, message });
const missing = () => fail(404, "VENUE_NOT_FOUND", "This venue, space or package could not be found.");
const bookingMissing = () => fail(404, "VENUE_BOOKING_NOT_FOUND", "This booking could not be found.");
const unavailable = () => fail(409, "VENUE_UNAVAILABLE", "This space is unavailable for the selected time.");
const overlap = (start, end) => ({ startsAt: { lt: end }, endsAt: { gt: start } });

function timeRange(startsAt, endsAt, allowStarted = false) {
  const now = new Date();
  if ((!allowStarted && startsAt < now) || endsAt <= now ||
      endsAt - startsAt < 30 * minuteMs || endsAt - startsAt > dayMs) {
    throw fail(400, "VENUE_TIME_RANGE", allowStarted
      ? "Choose a block between 30 minutes and 24 hours that ends in the future."
      : "Choose a future time between 30 minutes and 24 hours.");
  }
}

export function withinVenueHours(space, startsAt, endsAt) {
  const start = +startsAt + kampalaOffset;
  const end = +endsAt + kampalaOffset;
  const localDay = Math.floor(start / dayMs) * dayMs;
  const { opensMinute, closesMinute, weekdays } = space;
  const close = closesMinute <= opensMinute ? closesMinute + 1440 : closesMinute;
  let availableThrough = start;
  for (const day of [localDay - dayMs, localDay, localDay + dayMs]) {
    if (!weekdays.includes(new Date(day).getUTCDay())) continue;
    const opening = day + opensMinute * minuteMs;
    const closing = day + close * minuteMs;
    if (opening <= availableThrough && closing > availableThrough) availableThrough = closing;
  }
  return end <= availableThrough;
}

async function venueContact(db, venueId) {
  const venue = await db.venue.findFirst({
    where: { id: venueId, ...publishedVenue },
    select: { contactPhone: true, provider: { select: { userId: true } } }
  });
  if (!venue) throw missing();
  if (!venue.contactPhone) throw fail(404, "VENUE_CONTACT_UNAVAILABLE", "This venue has not added a phone number.");
  return venue;
}

function bookingDto(row) {
  const { id, spaceId, startsAt, endsAt, guests, totalUgx, details, note, status, source, space, user } = row;
  return { id, spaceId, startsAt, endsAt, guests, totalUgx, details, note, status, source,
    venueId: space.venue.id, guestName: user?.name ?? null };
}

function spaceAvailability(query) {
  const slot = query.startsAt && overlap(query.startsAt, query.endsAt);
  return {
    ...spaceFields,
    packages: { where: { active: true }, select: packageFields, orderBy: order },
    ...(slot ? {
      bookings: { where: { status: blockingStatuses, ...slot }, take: 1, select: { id: true } }
    } : {})
  };
}

function publicSpace(space, query) {
  const { bookings, ...result } = space;
  return {
    ...result,
    available: query.startsAt ? !bookings.length && withinVenueHours(result, query.startsAt, query.endsAt) : null
  };
}

async function approvedProvider(userId) {
  const account = await prisma.provider.findFirst({
    where: { userId, ...approved }, select: { id: true }
  });
  if (!account) throw fail(403, "VENUE_HOST_APPROVAL_REQUIRED", "An approved provider account is required.");
  return account.id;
}

async function ownedSpace(providerId, spaceId) {
  const space = await prisma.venueSpace.findFirst({
    where: { id: spaceId, venue: { providerId } }, include: { venue: { select: { name: true } } }
  });
  if (!space) throw missing();
  return space;
}

async function conflict(db, spaceId, startsAt, endsAt, excludeId) {
  return db.venueBooking.findFirst({
    where: { spaceId, status: blockingStatuses, ...overlap(startsAt, endsAt),
      ...(excludeId ? { id: { not: excludeId } } : {}) },
    select: { id: true }
  });
}

export class VenueService {
  constructor({ pushService } = {}) {
    this.pushService = pushService;
  }

  async search(query) {
    const { q, lat, lng, radiusKm, minPrice, maxPrice, guests, startsAt, endsAt, page, limit } = query;
    if (startsAt) timeRange(startsAt, endsAt);
    const text = q ? { OR: [
      ...["name", "address", "info"].map((field) => ({ [field]: { contains: q } })),
      { spaces: { some: { name: { contains: q }, active: true } } }
    ] } : {};
    const packages = { active: true, baseUgx: { gte: minPrice, lte: maxPrice } };
    const activeSpace = { active: true, capacity: { gte: guests }, packages: { some: packages } };
    const sites = await prisma.venue.findMany({
      where: { ...publishedVenue, ...text, spaces: { some: activeSpace } },
      orderBy: order,
      select: {
        id: true, name: true, address: true, lat: true, lng: true, photos: true,
        spaces: { where: activeSpace, select: {
          id: true, capacity: true, weekdays: true, opensMinute: true, closesMinute: true,
          packages: { where: packages, select: { baseUgx: true } },
          ...(startsAt ? { bookings: { where: { status: blockingStatuses, ...overlap(startsAt, endsAt) },
            take: 1, select: { id: true } } } : {})
        } }
      }
    });
    const results = sites.flatMap(({ spaces, photos, lat: siteLat, lng: siteLng, ...site }) => {
      const distanceKm = lat == null ? null : haversineDistanceKm(lat, lng, siteLat, siteLng);
      if (distanceKm != null && distanceKm > radiusKm) return [];
      const matches = spaces.filter((space) => !startsAt ||
        (!space.bookings.length && withinVenueHours(space, startsAt, endsAt)));
      if (!matches.length) return [];
      return [{
        ...site, photo: photos[0] ?? null, distanceKm,
        fromUgx: Math.min(...matches.flatMap((space) => space.packages.map((item) => item.baseUgx))),
        capacity: Math.max(...matches.map((space) => space.capacity)), spaceCount: matches.length
      }];
    });
    if (lat != null) results.sort((a, b) => a.distanceKm - b.distanceKm);
    return { items: results.slice((page - 1) * limit, page * limit), total: results.length, page };
  }

  async details(id, query) {
    if (query.startsAt) timeRange(query.startsAt, query.endsAt);
    const venue = await prisma.venue.findFirst({
      where: { ...publishedVenue, id },
      select: {
        ...venueFields, contactPhone: true, provider: { select: { businessName: true } },
        spaces: { where: { active: true, packages: { some: { active: true } } }, orderBy: order, select: spaceAvailability(query) }
      }
    });
    if (!venue) throw missing();
    const { contactPhone, ...publicVenue } = venue;
    return { ...publicVenue, hasContact: Boolean(contactPhone), spaces: venue.spaces.map((space) => publicSpace(space, query)) };
  }

  async contactQuote(userId, venueId) {
    const venue = await venueContact(prisma, venueId);
    const [settings, unlocked] = await Promise.all([
      coinSettings(prisma),
      prisma.venueContact.findUnique({ where: { userId_venueId: { userId, venueId } } })
    ]);
    const wallet = await ensureWallet(prisma, userId, settings.starterCoins);
    return { cost: unlocked || venue.provider.userId === userId ? 0 : contactCost, balance: wallet.balance };
  }

  async revealContact(userId, venueId, expectedCost) {
    const { starterCoins } = await coinSettings(prisma);
    await ensureWallet(prisma, userId, starterCoins);
    return prisma.$transaction(async (tx) => {
      const venue = await venueContact(tx, venueId);
      const unlocked = await tx.venueContact.findUnique({ where: { userId_venueId: { userId, venueId } } });
      const spent = unlocked || venue.provider.userId === userId ? 0 : contactCost;
      if (spent > expectedCost) throw fail(409, "COIN_PRICE_CHANGED", "Check the current cost before revealing this number.");
      if (spent) {
        await debitPreviewCoins(tx, userId, spent, "You need one coin to reveal this venue's contact.");
        await tx.venueContact.create({ data: { userId, venueId, coins: spent } });
      }
      return { phone: venue.contactPhone, spent };
    });
  }

  async hostSites(userId) {
    return prisma.venue.findMany({
      where: { providerId: await approvedProvider(userId) }, orderBy: order,
      include: { spaces: { orderBy: order, include: { packages: { orderBy: order } } } }
    });
  }

  async saveVenue(userId, id, data) {
    const providerId = await approvedProvider(userId);
    if (!id) return prisma.venue.create({ data: { ...data, providerId } });
    const updated = await prisma.venue.updateMany({ where: { id, providerId }, data });
    if (!updated.count) throw missing();
    return prisma.venue.findUniqueOrThrow({ where: { id } });
  }

  async saveSpace(userId, venueId, id, data) {
    const providerId = await approvedProvider(userId);
    const venue = await prisma.venue.findFirst({ where: { id: venueId, providerId }, select: { id: true } });
    if (!venue) throw missing();
    if (!id) return prisma.venueSpace.create({ data: { ...data, venueId } });
    const updated = await prisma.venueSpace.updateMany({ where: { id, venueId }, data });
    if (!updated.count) throw missing();
    return prisma.venueSpace.findUniqueOrThrow({ where: { id } });
  }

  async savePackage(userId, spaceId, id, data) {
    await ownedSpace(await approvedProvider(userId), spaceId);
    if (!id) return prisma.venuePackage.create({ data: { ...data, spaceId } });
    const updated = await prisma.venuePackage.updateMany({ where: { id, spaceId }, data });
    if (!updated.count) throw missing();
    return prisma.venuePackage.findUniqueOrThrow({ where: { id } });
  }

  async request(userId, spaceId, body) {
    const { startsAt, endsAt, guests, packageId, packageVersion, extraIds, expectedTotalUgx, note, requestId } = body;
    const requestHash = createHash("sha256").update(JSON.stringify([
      spaceId, startsAt, endsAt, guests, packageId, packageVersion, [...extraIds].sort(), expectedTotalUgx, note
    ])).digest("hex");
    const key = { userId_requestId: { userId, requestId } };
    const previous = () => prisma.venueBooking.findUnique({ where: key, select: { ...bookingFields, requestHash: true } });
    const repeat = (booking) => {
      if (booking.requestHash !== requestHash) throw fail(409, "VENUE_REQUEST_REUSED", "This request ID is already in use.");
      return bookingDto(booking);
    };
    const existing = await previous();
    if (existing) return repeat(existing);
    timeRange(startsAt, endsAt);

    let booking;
    try {
      booking = await prisma.$transaction(async (tx) => {
        const plan = await tx.venuePackage.findFirst({
          where: { id: packageId, spaceId, active: true, space: { active: true, venue: publishedVenue } },
          include: { space: { include: { venue: { include: { provider: { select: { userId: true } } } } } } }
        });
        if (!plan) throw missing();
        const { space } = plan;
        if (space.venue.provider.userId === userId) throw fail(409, "VENUE_OWN_BOOKING", "You can’t request your own venue.");
        if (guests > space.capacity || !withinVenueHours(space, startsAt, endsAt) ||
            await conflict(tx, spaceId, startsAt, endsAt)) throw unavailable();
        const selected = plan.extras.filter((extra) => extraIds.includes(extra.id));
        const totalUgx = plan.baseUgx + selected.reduce(
          (total, extra) => total + extra.priceUgx * (extra.perGuest ? guests : 1), 0
        );
        if (+packageVersion !== +plan.updatedAt || selected.length !== extraIds.length || totalUgx !== expectedTotalUgx) {
          throw fail(409, "VENUE_QUOTE_CHANGED", "The package changed. Reopen it to see the current options and price.");
        }
        return tx.venueBooking.create({
          data: {
            spaceId, packageId, userId, requestId, requestHash, startsAt, endsAt, guests, totalUgx, note,
            details: { venueName: space.venue.name, spaceName: space.name, packageName: plan.name,
              baseUgx: plan.baseUgx, extras: selected }
          },
          select: bookingFields
        });
      });
    } catch (error) {
      if (error.code !== "P2002") throw error;
      const duplicate = await previous();
      if (!duplicate) throw error;
      return repeat(duplicate);
    }
    this.notify(booking.space.venue.provider.userId, "New venue booking request", booking.details.venueName, true);
    return bookingDto(booking);
  }

  async listBookings(userId, host, page, status) {
    const owner = host ? { space: { venue: { providerId: await approvedProvider(userId) } } } : { userId };
    const where = { ...owner, ...(status ? { status } : {}) };
    const [items, total] = await prisma.$transaction([
      prisma.venueBooking.findMany({ where, select: bookingFields, take: bookingPageSize,
        skip: (page - 1) * bookingPageSize, orderBy: [{ createdAt: "desc" }, { id: "desc" }] }),
      prisma.venueBooking.count({ where })
    ]);
    return { items: items.map(bookingDto), total, page, more: page * bookingPageSize < total };
  }

  async decide(userId, id, action, host) {
    const ownership = host ? { space: { venue: { providerId: await approvedProvider(userId) } } } : { userId };
    const status = { approve: "confirmed", decline: "declined", cancel: "cancelled", unblock: "cancelled" }[action];
    const allowed = action === "unblock" ? ["blocked"] : action === "cancel" ? ["pending", "confirmed"] : ["pending"];
    const outcome = await prisma.$transaction(async (tx) => {
      // Write first. SQLite serializes overlapping approvals and external blocks.
      const changed = await tx.venueBooking.updateMany({
        where: { id, ...ownership, status: { in: allowed },
          source: action === "unblock" ? "external" : "gabla",
          ...(["approve", "cancel"].includes(action) ? { startsAt: { gt: new Date() } } : {}) },
        data: { status }
      });
      const current = await tx.venueBooking.findFirst({
        where: { id, ...ownership },
        select: { ...bookingFields, userId: true }
      });
      if (!current) throw bookingMissing();
      if (!changed.count && current.status !== status) throw fail(409, "VENUE_BOOKING_CLOSED", "This booking can no longer be changed.");
      if (changed.count && action === "approve") {
        const space = await tx.venueSpace.findFirst({ where: {
          id: current.spaceId, active: true, venue: publishedVenue
        } });
        if (!space || current.guests > space.capacity ||
            !withinVenueHours(space, current.startsAt, current.endsAt) ||
            await conflict(tx, current.spaceId, current.startsAt, current.endsAt, id)) throw unavailable();
      }
      return { current, changed: changed.count > 0 };
    });
    const { userId: customerId, ...current } = outcome.current;
    if (outcome.changed && current.source === "gabla") {
      this.notify(host ? customerId : current.space.venue.provider.userId,
        "Venue booking updated", `${current.details.venueName} · ${status}`, !host);
    }
    return bookingDto(current);
  }

  async block(userId, spaceId, { startsAt, endsAt, note }) {
    timeRange(startsAt, endsAt, true);
    const space = await ownedSpace(await approvedProvider(userId), spaceId);
    const row = await prisma.$transaction(async (tx) => {
      const block = await tx.venueBooking.create({
        data: { spaceId, startsAt, endsAt, note, status: "blocked", source: "external",
          details: { venueName: space.venue.name, spaceName: space.name } },
        select: bookingFields
      });
      if (await conflict(tx, spaceId, startsAt, endsAt, block.id)) throw unavailable();
      return block;
    });
    return bookingDto(row);
  }

  notify(userId, title, body, host) {
    if (!userId || !this.pushService) return;
    void this.pushService.sendToUser({ userId, title, body, data: {
      type: host ? "venue_host" : "venue_booking"
    } }).catch(() => {});
  }
}
