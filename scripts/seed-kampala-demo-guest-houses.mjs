// Initialize the selected test database with npm run db:push before running this script.
// DATABASE_URL=file:/absolute/path/demo.db node scripts/seed-kampala-demo-guest-houses.mjs
import { isAbsolute } from "node:path";
import { PrismaClient } from "@prisma/client";

const args = process.argv.slice(2);
const live = args.length === 1 && args[0] === "--live";
if (!live && args.length) throw new Error("Usage: node scripts/seed-kampala-demo-guest-houses.mjs [--live]");

const dbUrl = process.env.DATABASE_URL ?? "";
const dbPath = dbUrl.startsWith("file:") ? dbUrl.slice(5) : "";
if (!isAbsolute(dbPath) || /[?#]/.test(dbPath)) throw new Error("Set an explicit absolute SQLite path.");
if (live ? dbPath !== "/data/sidra.db" || process.env.NODE_ENV !== "production"
  : process.env.NODE_ENV === "production" || dbPath.startsWith("/data/")) {
  throw new Error("The live seed requires --live and the sidra-api production volume path.");
}

const ownerId = "demo-kampala-guest-house-owner";
const providerId = "demo-kampala-guest-house-provider";
const guestId = "demo-kampala-guest-house-guest";

// Illustrative Unsplash photographs. Sites, rates and bookings are synthetic.
const photo = (id) => `https://images.unsplash.com/photo-${id}?auto=format&fit=crop&w=1000&q=80`;
const bedrooms = [
  "1505693314120-0d443867891c",
  "1522708323590-d24dbb6b0267",
  "1560448204-e02f11c3d0e2",
  "1502672260266-1c1ef2d93688",
  "1501183638710-841dd1904471",
  "1536376072261-38c75010e6c9",
  "1560448204-603b3fc33ddc",
];
const interior = "1600607687939-ce8a6c25118c";

// [id suffix, site name, area, approximate coordinates, cover photo, rate tier]
const catalog = [
  ["garden-court", "Garden Court", "Ntinda, Kampala", 0.354, 32.615, "1449247709967-d4461a6a6103", 0],
  ["acacia-terrace", "Acacia Terrace", "Bukoto, Kampala", 0.353, 32.598, "1512917774080-9991f1c4c750", 1],
  ["courtyard-lodge", "Courtyard Lodge", "Kisaasi, Kampala", 0.378, 32.602, "1494526585095-c41746248156", 0],
  ["ridge-house", "Ridge House", "Naguru, Kampala", 0.348, 32.605, "1600596542815-ffad4c1539a9", 2],
  ["canopy-stay", "Canopy Stay", "Muyenga, Kampala", 0.296, 32.611, "1523217582562-09d0def993a6", 2],
  ["shoreline-court", "Shoreline Court", "Munyonyo, Kampala", 0.252, 32.624, "1600585154340-be6161a56a0c", 3],
  ["palm-annex", "Palm Annex", "Buziga, Kampala", 0.257, 32.615, "1570129477492-45c003edd2be", 1],
  ["little-garden", "Little Garden", "Naalya, Wakiso", 0.363, 32.642, "1560448204-603b3fc33ddc", 0],
];

const roomTypes = {
  Double: { name: "Garden double", capacity: 2, hourly: 14000, daily: 100000,
    amenities: ["Wi-Fi", "Private bathroom", "Hot water"] },
  Twin: { name: "Courtyard twin", capacity: 2, hourly: 16000, daily: 110000,
    amenities: ["Wi-Fi", "Private bathroom", "Parking"] },
  Single: { name: "Compact single", capacity: 1, hourly: 10000, daily: 65000,
    amenities: ["Wi-Fi", "Hot water"] },
  Family: { name: "Family room", capacity: 4, hourly: 26000, daily: 175000,
    amenities: ["Wi-Fi", "Kitchen", "Private bathroom", "Parking"] },
  Suite: { name: "Terrace suite", capacity: 3, hourly: 35000, daily: 220000,
    amenities: ["Wi-Fi", "Air conditioning", "Breakfast", "Private bathroom"] },
  Dormitory: { name: "Group bunk room", capacity: 6, hourly: 28000, daily: 150000,
    amenities: ["Wi-Fi", "Parking", "Hot water"] },
};

function kampalaDate(dayOffset, localHour) {
  const today = new Date(Date.now() + 3 * 3_600_000);
  return new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate() + dayOffset, localHour - 3));
}

const prisma = new PrismaClient();
try {
  await prisma.$transaction(async (tx) => {
    await tx.user.upsert({
      where: { id: ownerId },
      create: { id: ownerId, name: "Guest Houses Demo Host", role: "provider", isActive: false },
      update: {}
    });
    await tx.user.upsert({
      where: { id: guestId },
      create: { id: guestId, name: "Demo Guest", role: "user", isActive: false },
      update: {}
    });
    await tx.provider.upsert({
      where: { id: providerId },
      create: { id: providerId, userId: ownerId, businessName: "Kampala Guest Houses Demo",
        isApproved: true, moderationStatus: "approved", onboardingStatus: "completed", onlinePaymentsEnabled: false },
      update: {}
    });

    for (const [index, [slug, name, area, lat, lng, cover, tier]] of catalog.entries()) {
      const siteId = `demo-guest-house-${slug}`;
      const rules = [
        "Demo stay for testing. No real accommodation is offered.",
        "Quiet hours are 10 pm to 7 am. Please respect shared areas.",
        index % 2 ? "Pets are allowed with prior approval." : "Smoking is allowed only in designated outdoor areas."
      ].join("\n");
      const site = {
        name: `Demo • ${name}`, address: area, lat, lng, rules,
        description: `Sample guest house in ${area} for browsing and booking tests. Map pin and photos are illustrative. Photos from Unsplash.`
      };
      await tx.guestHouseSite.upsert({
        where: { id: siteId, providerId },
        create: { id: siteId, providerId, ...site },
        update: site
      });

      const types = ["Double", index % 2 ? "Family" : "Twin", ["Single", "Suite", "Dormitory"][index % 3]];
      const rooms = [];
      for (const [position, type] of types.entries()) {
        const template = roomTypes[type];
        const roomId = `${siteId}-room-${position + 1}`;
        const room = {
          name: template.name, roomType: type, capacity: template.capacity,
          description: `Sample ${type.toLowerCase()} room at ${name}.`,
          amenities: template.amenities,
          photos: [
            photo(position === 0 ? cover : bedrooms[(index * 2 + position) % bedrooms.length]),
            photo(position === 0 ? bedrooms[index % bedrooms.length] : interior)
          ],
          hourlyRate: position === 1 ? null : template.hourly + tier * 3000,
          dailyRate: position === 2 && index % 3 === 0 ? null : template.daily + tier * 15000,
          availableFrom: position === 2 && index % 2 === 0 ? kampalaDate(3, 9) : null,
          availableUntil: position === 1 && index % 2 === 1 ? kampalaDate(21, 18) : null
        };
        await tx.guestHouseRoom.upsert({
          where: { id: roomId, siteId },
          create: { id: roomId, siteId, ...room },
          update: room
        });
        rooms.push({ id: roomId, ...room });
      }

      // A few stays give the availability view examples with available gaps.
      if (index < 6) {
        const status = index < 4 ? "confirmed" : "pending";
        const selected = status === "pending" ? rooms.slice(0, 2) : rooms.slice(0, 1);
        const startsAt = kampalaDate(index + 2, 14);
        const endsAt = kampalaDate(index + 3, 14);
        const bookingId = `${siteId}-sample-booking`;
        await tx.guestHouseBooking.upsert({
          where: { id: bookingId, siteId, userId: guestId },
          create: {
            id: bookingId, siteId, userId: guestId, requestId: bookingId,
            startsAt, endsAt, guests: status === "pending" ? 3 : 2, unit: "day", units: 1,
            totalUgx: selected.reduce((sum, room) => sum + room.dailyRate, 0),
            rules, status, note: "Synthetic booking for testing.",
            rooms: { create: selected.map((room) => ({ roomId: room.id, name: room.name, rateUgx: room.dailyRate })) }
          },
          update: {}
        });
      }
    }
  });
  process.stdout.write("Seeded 8 demo guest houses, 24 rooms and 6 sample bookings in Kampala and Wakiso.\n");
} finally {
  await prisma.$disconnect();
}
