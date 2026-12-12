import { prisma } from "../config/db.js";
import { AppError } from "../utils/AppError.js";
import { haversineDistanceKm } from "../utils/geohash.js";
import { coinSettings, debitPreviewCoins, ensureWallet } from "./coinWallet.service.js";

const hostApproved = { isApproved: true, moderationStatus: "approved" };
const visibleRooms = () => ({ active: true, OR: [{ availableUntil: null }, { availableUntil: { gt: new Date() } }] });
const providerCard = { select: { userId: true, businessName: true } };
const bookingIncludes = {
  rooms: { select: { roomId: true, name: true, rateUgx: true } },
  site: { select: { id: true, name: true, providerId: true, provider: { select: { userId: true } } } },
  user: { select: { name: true } }
};

const fail = (statusCode, code, message) => new AppError({ statusCode, code, message });
const siteMissing = () => fail(404, "GUEST_HOUSE_NOT_FOUND", "Guest house not found.");
const bookingMissing = () => fail(404, "STAY_BOOKING_NOT_FOUND", "Booking request not found.");
const closed = () => fail(409, "STAY_BOOKING_CLOSED", "This booking can no longer be changed.");
const unavailable = () => fail(409, "ROOMS_UNAVAILABLE", "At least one room is unavailable for those dates and times.");
const overlap = (start, end) => ({ startsAt: { lt: end }, endsAt: { gt: start } });
const insideWindow = (room, start, end) =>
  room.active && (!room.availableFrom || room.availableFrom <= start) &&
  (!room.availableUntil || room.availableUntil >= end);
const hour = 3_600_000;
const maxBookingDays = 90;

function stayUnits(start, end, unit) {
  const duration = end - start;
  if (start < new Date() || duration < hour || duration > maxBookingDays * 24 * hour) {
    throw fail(400, "INVALID_STAY_RANGE", "Choose a future stay between one hour and 90 days.");
  }
  return Math.ceil(duration / (unit === "hour" ? hour : 24 * hour));
}

function roomRate(room, unit) {
  return unit === "hour" ? room.hourlyRate : room.dailyRate;
}

function siteSummary(site, distance) {
  const min = (key) => site.rooms.reduce((price, room) =>
    room[key] == null ? price : Math.min(price ?? room[key], room[key]), null);
  return {
    id: site.id, name: site.name, address: site.address,
    lat: Math.round(site.lat * 1000) / 1000, lng: Math.round(site.lng * 1000) / 1000,
    photo: site.rooms.find((room) => room.photos?.length)?.photos[0] ?? null,
    hourlyFrom: min("hourlyRate"), dailyFrom: min("dailyRate"),
    roomCount: site.rooms.length, distanceKm: distance == null ? null : Math.round(distance * 10) / 10
  };
}

function bookingDto(booking) {
  const { id, site, user, startsAt, endsAt, guests, unit, units, totalUgx, rules, note, status, createdAt, updatedAt, rooms } = booking;
  return { id, site: { id: site.id, name: site.name, providerId: status === "confirmed" ? site.providerId : null }, guestName: user?.name ?? null,
    startsAt, endsAt, guests, unit, units, totalUgx, rules, note, status, createdAt, updatedAt, rooms };
}

async function publicSite(db, id) {
  const rooms = visibleRooms();
  const site = await db.guestHouseSite.findFirst({
    where: { id, provider: hostApproved, rooms: { some: rooms } },
    include: { provider: providerCard, rooms: { where: rooms, orderBy: { createdAt: "asc" } } }
  });
  if (!site) throw siteMissing();
  return site;
}

async function hostAccount(userId) {
  const provider = await prisma.provider.findFirst({ where: { userId, ...hostApproved }, select: { id: true } });
  if (!provider) throw fail(403, "HOST_APPROVAL_REQUIRED", "An approved provider account is required.");
  return provider;
}

function checkRoom(room) {
  if (!room.hourlyRate && !room.dailyRate) throw fail(400, "ROOM_RATE_REQUIRED", "Set an hourly or daily rate.");
  if (room.availableFrom && room.availableUntil && room.availableFrom >= room.availableUntil) {
    throw fail(400, "INVALID_ROOM_WINDOW", "The availability end must be after its start.");
  }
}

export class GuestHouseService {
  constructor({ pushService } = {}) {
    this.pushService = pushService;
  }

  async search({ q, lat, lng, radiusKm = 25, page = 1, limit = 20 }) {
    const rooms = visibleRooms();
    const where = { provider: hostApproved, rooms: { some: rooms } };
    if (q) where.OR = [{ name: { contains: q } }, { address: { contains: q } }];
    if (lat == null) {
      const [sites, total] = await prisma.$transaction([
        prisma.guestHouseSite.findMany({
          where, orderBy: [{ createdAt: "desc" }, { id: "asc" }],
          skip: (page - 1) * limit, take: limit,
          include: { rooms: { where: rooms, orderBy: { createdAt: "asc" } } }
        }),
        prisma.guestHouseSite.count({ where })
      ]);
      return { items: sites.map((site) => siteSummary(site)), page, total };
    }
    const latDelta = radiusKm / 110;
    const lonDelta = radiusKm / (110 * Math.max(Math.cos(lat * Math.PI / 180), 0.01));
    const sites = await prisma.guestHouseSite.findMany({
      where: { ...where, lat: { gte: lat - latDelta, lte: lat + latDelta }, lng: { gte: lng - lonDelta, lte: lng + lonDelta } },
      include: { rooms: { where: rooms, orderBy: { createdAt: "asc" } } }
    });
    const nearby = sites.map((site) => ({ site, distance: haversineDistanceKm(lat, lng, site.lat, site.lng) }))
      .filter((entry) => entry.distance <= radiusKm)
      .sort((a, b) => a.distance - b.distance || a.site.id.localeCompare(b.site.id));
    return {
      items: nearby.slice((page - 1) * limit, page * limit).map(({ site, distance }) => siteSummary(site, distance)),
      page, total: nearby.length
    };
  }

  async details(id, viewerId) {
    const [site, settings] = await Promise.all([publicSite(prisma, id), coinSettings(prisma)]);
    const previous = viewerId && await prisma.guestHousePreview.findUnique({
      where: { userId_siteId: { userId: viewerId, siteId: id } }
    });
    const owned = viewerId === site.provider.userId;
    const cost = previous || owned ? 0 : settings.rentalPreviewCoins;
    const balance = viewerId ? (await ensureWallet(prisma, viewerId, settings.starterCoins)).balance : null;
    const summary = siteSummary(site);
    if (cost > 0) return { site: summary, cost, balance, unlocked: false };
    const reservations = await prisma.guestHouseBookingRoom.findMany({
      where: {
        roomId: { in: site.rooms.map((room) => room.id) },
        booking: { status: "confirmed", endsAt: { gt: new Date() } }
      },
      select: { roomId: true, booking: { select: { startsAt: true, endsAt: true } } },
      orderBy: { booking: { startsAt: "asc" } }
    });
    return {
      site: {
        ...summary, lat: site.lat, lng: site.lng, description: site.description, rules: site.rules,
        host: site.provider.businessName,
        rooms: site.rooms.map((room) => ({
          ...room, booked: reservations.filter((entry) => entry.roomId === room.id).map((entry) => entry.booking)
        }))
      },
      cost: 0, balance, unlocked: true, owned
    };
  }

  async open(id, userId, expectedCost) {
    const initial = await coinSettings(prisma);
    await ensureWallet(prisma, userId, initial.starterCoins);
    return prisma.$transaction(async (tx) => {
      const [site, settings, previous] = await Promise.all([
        publicSite(tx, id), coinSettings(tx),
        tx.guestHousePreview.findUnique({ where: { userId_siteId: { userId, siteId: id } } })
      ]);
      const spent = previous || site.provider.userId === userId ? 0 : settings.rentalPreviewCoins;
      if (spent > 0) {
        if (spent !== expectedCost) throw fail(409, "COIN_PRICE_CHANGED", "The preview price changed. Check the new price.");
        await debitPreviewCoins(tx, userId, spent);
        await tx.guestHousePreview.create({ data: { userId, siteId: id, coins: spent } });
      }
      return { spent };
    });
  }

  async hostSites(userId) {
    const host = await hostAccount(userId);
    return prisma.guestHouseSite.findMany({
      where: { providerId: host.id },
      include: { rooms: { orderBy: { createdAt: "asc" } } },
      orderBy: { createdAt: "desc" }
    });
  }

  async saveSite(userId, id, data) {
    const host = await hostAccount(userId);
    if (!id) return prisma.guestHouseSite.create({ data: { ...data, providerId: host.id } });
    const saved = await prisma.guestHouseSite.updateMany({ where: { id, providerId: host.id }, data });
    if (!saved.count) throw siteMissing();
    return prisma.guestHouseSite.findUniqueOrThrow({ where: { id } });
  }

  async saveRoom(userId, siteId, id, data) {
    const host = await hostAccount(userId);
    checkRoom(data);
    return prisma.$transaction(async (tx) => {
      const site = await tx.guestHouseSite.findFirst({ where: { id: siteId, providerId: host.id } });
      if (!site) throw siteMissing();
      if (!id) return tx.guestHouseRoom.create({ data: { ...data, siteId } });
      const saved = await tx.guestHouseRoom.updateMany({ where: { id, siteId }, data });
      if (!saved.count) throw fail(404, "ROOM_NOT_FOUND", "Room not found.");
      return tx.guestHouseRoom.findUniqueOrThrow({ where: { id } });
    });
  }

  async roomConflict(db, roomIds, startsAt, endsAt, excludeId) {
    return db.guestHouseBookingRoom.findFirst({
      where: {
        roomId: { in: roomIds },
        booking: { ...(excludeId ? { id: { not: excludeId } } : {}), status: "confirmed", ...overlap(startsAt, endsAt) }
      },
      select: { roomId: true }
    });
  }

  async book(siteId, userId, { roomIds, startsAt, endsAt, guests, unit, note, requestId, expectedTotalUgx, expectedRules }) {
    const key = { userId_requestId: { userId, requestId } };
    const loadPrevious = () => prisma.guestHouseBooking.findUnique({ where: key, include: bookingIncludes });
    const reuse = (booking) => {
      if (booking.siteId !== siteId || +booking.startsAt !== +startsAt || +booking.endsAt !== +endsAt ||
          booking.guests !== guests || booking.unit !== unit || booking.note !== note || booking.totalUgx !== expectedTotalUgx || booking.rules !== expectedRules ||
          booking.rooms.length !== roomIds.length || !booking.rooms.every((room) => roomIds.includes(room.roomId))) {
        throw fail(409, "STAY_REQUEST_REUSED", "This request ID was already used for another booking.");
      }
      return bookingDto(booking);
    };
    const previous = await loadPrevious();
    if (previous) return reuse(previous);
    const units = stayUnits(startsAt, endsAt, unit);
    let booking;
    try {
      booking = await prisma.$transaction(async (tx) => {
        const site = await publicSite(tx, siteId);
        if (site.provider.userId === userId) throw fail(409, "OWN_GUEST_HOUSE", "You can’t book your own rooms.");
        const config = await coinSettings(tx);
        if (config.rentalPreviewCoins > 0 && !await tx.guestHousePreview.findUnique({
          where: { userId_siteId: { userId, siteId } }
        })) throw fail(403, "GUEST_HOUSE_PREVIEW_REQUIRED", "Open the guest house preview before requesting a stay.");
        if (site.rules !== expectedRules) {
          throw fail(409, "STAY_RULES_CHANGED", "The house rules changed. Refresh the guest house and review the updated rules.");
        }
        const rooms = site.rooms.filter((room) => roomIds.includes(room.id));
        if (rooms.length !== roomIds.length || rooms.some((room) => !insideWindow(room, startsAt, endsAt) || !roomRate(room, unit))) {
          throw unavailable();
        }
        if (rooms.reduce((total, room) => total + room.capacity, 0) < guests) {
          throw fail(400, "STAY_CAPACITY", "The selected rooms don’t have enough space for your group.");
        }
        if (await this.roomConflict(tx, roomIds, startsAt, endsAt)) throw unavailable();
        const totalUgx = units * rooms.reduce((total, room) => total + roomRate(room, unit), 0);
        if (totalUgx !== expectedTotalUgx) {
          throw fail(409, "STAY_RATE_CHANGED", "The room price changed. Refresh the rooms and check the updated price.");
        }
        return tx.guestHouseBooking.create({
          data: {
            siteId, userId, requestId, startsAt, endsAt, guests, unit, units, totalUgx, rules: site.rules, note,
            rooms: { create: rooms.map((room) => ({ roomId: room.id, name: room.name, rateUgx: roomRate(room, unit) })) }
          },
          include: bookingIncludes
        });
      });
    } catch (error) {
      if (error.code !== "P2002") throw error;
      const existing = await loadPrevious();
      if (!existing) throw error;
      return reuse(existing);
    }
    this.notify(booking.site.provider.userId, "New guest house request", `Review a stay request for ${booking.site.name}.`, true);
    return bookingDto(booking);
  }

  async bookings(userId, hosting, page = 1) {
    const provider = hosting ? await hostAccount(userId) : null;
    const where = hosting ? { site: { providerId: provider.id } } : { userId };
    const [items, total] = await prisma.$transaction([
      prisma.guestHouseBooking.findMany({
        where, include: bookingIncludes, orderBy: [{ createdAt: "desc" }, { id: "desc" }], take: 30, skip: (page - 1) * 30
      }),
      prisma.guestHouseBooking.count({ where })
    ]);
    return { items: items.map(bookingDto), total, page };
  }

  async respond(userId, id, action, hosting) {
    const host = hosting ? await hostAccount(userId) : null;
    if (!hosting && action !== "cancel") throw bookingMissing();
    const ownership = hosting ? { site: { providerId: host.id } } : { userId };
    const next = { approve: "confirmed", reject: "declined", cancel: "cancelled" }[action];
    const booking = await prisma.$transaction(async (tx) => {
      // Claim the status before checking other overlapping approvals. SQLite serializes the writes.
      const changed = await tx.guestHouseBooking.updateMany({
        where: {
          id, ...ownership,
          status: action === "cancel" ? { in: ["pending", "confirmed"] } : "pending",
          ...(action === "reject" ? {} : { startsAt: { gt: new Date() } })
        },
        data: { status: next }
      });
      const current = await tx.guestHouseBooking.findFirst({ where: { id, ...ownership }, include: bookingIncludes });
      if (!current) throw bookingMissing();
      if (!changed.count) {
        if (current.status !== next) throw closed();
        return { current, changed: false };
      }
      if (action === "approve") {
        const roomIds = current.rooms.map((room) => room.roomId);
        const rooms = await tx.guestHouseRoom.findMany({ where: { id: { in: roomIds } } });
        if (!roomIds.length || rooms.length !== roomIds.length ||
            rooms.some((room) => !insideWindow(room, current.startsAt, current.endsAt)) ||
            rooms.reduce((total, room) => total + room.capacity, 0) < current.guests ||
            await this.roomConflict(tx, roomIds, current.startsAt, current.endsAt, id)) throw unavailable();
      }
      return { current, changed: true };
    });
    if (booking.changed) {
      this.notify(hosting ? booking.current.userId : booking.current.site.provider.userId,
        "Guest house booking updated", `${booking.current.site.name} · ${next}`, !hosting);
    }
    return bookingDto(booking.current);
  }

  notify(userId, title, body, hosting) {
    if (userId && this.pushService) {
      void this.pushService.sendToUser({ userId, title, body, data: { type: hosting ? "guest_house_host" : "guest_house_booking" } });
    }
  }
}
