// Run db:push before seeding an isolated local database. Production requires --live.
import { isAbsolute } from "node:path";
import { PrismaClient } from "@prisma/client";

const args = process.argv.slice(2);
const live = args.length === 1 && args[0] === "--live";
if (!live && args.length) throw new Error("Usage: node scripts/seed-kampala-demo-venues.mjs [--live]");
const database = process.env.DATABASE_URL ?? "";
const file = database.startsWith("file:") ? database.slice(5) : "";
if (!isAbsolute(file) || /[?#]/.test(file) ||
    (live ? file !== "/data/sidra.db" || process.env.NODE_ENV !== "production"
      : process.env.NODE_ENV === "production" || file.startsWith("/data/"))) {
  throw new Error("Set an explicit isolated SQLite path or run --live on the production volume.");
}

const catalog = [
  { slug: "acacia-pavilion", name: "Acacia Pavilion", area: "Kololo", lat: .335, lng: 32.597,
    profile: "A timber-roofed reception pavilion with a separate covered veranda for smaller parties.",
    rooms: [["Reception pavilion", 180, 1_200_000], ["Covered veranda", 45, 650_000]] },
  { slug: "hilltop-lawns", name: "Hilltop Lawns", area: "Naguru", lat: .350, lng: 32.614,
    profile: "A terraced garden for outdoor ceremonies and receptions, with a smaller lawn for private gatherings.",
    rooms: [["Terrace lawn", 240, 1_500_000], ["Upper garden", 65, 800_000]] },
  { slug: "eastbank-forum", name: "Eastbank Forum", area: "Bugolobi", lat: .315, lng: 32.615,
    profile: "An indoor conference venue with a stage, meeting tables and a separate room for workshops.",
    rooms: [["Conference auditorium", 160, 950_000], ["Workshop room", 32, 400_000]] },
  { slug: "shoreline-terrace", name: "Shoreline Terrace", area: "Munyonyo", lat: .247, lng: 32.627,
    profile: "A lakeside event garden with a covered terrace and room for a marquee.",
    rooms: [["Lakeside garden", 280, 1_800_000], ["Covered terrace", 80, 900_000]] },
  { slug: "courtyard-cafe", name: "Courtyard Café", area: "Ntinda", lat: .357, lng: 32.622,
    profile: "A shaded café courtyard for birthdays, family meals and small community events.",
    rooms: [["Main courtyard", 90, 500_000], ["Café patio", 30, 250_000]] },
  { slug: "canopy-hall", name: "Canopy Hall", area: "Muyenga", lat: .295, lng: 32.609,
    profile: "A glass-sided banquet hall and a smaller dining salon overlooking tropical greenery.",
    rooms: [["Banquet hall", 200, 1_350_000], ["Dining salon", 55, 700_000]] },
];

const ownerId = "demo-kampala-venues-owner";
const providerId = "demo-kampala-venues-provider";
const media = "https://sidra-api.fly.dev/demo-venues";
const allDays = [0, 1, 2, 3, 4, 5, 6];
const option = (index, label, priceUgx, perGuest = false) => ({
  id: `00000000-0000-4000-8000-00000000000${index}`, label, priceUgx, perGuest
});

function kampalaSlot(offset, hour) {
  const kampala = new Date(Date.now() + 3 * 3_600_000);
  return new Date(Date.UTC(
    kampala.getUTCFullYear(), kampala.getUTCMonth(), kampala.getUTCDate() + offset, hour - 3
  ));
}

const prisma = new PrismaClient();
try {
  await prisma.$transaction(async (tx) => {
    await tx.user.upsert({
      where: { id: ownerId },
      create: { id: ownerId, name: "Venue Demo Publisher", role: "provider", isActive: false },
      update: {}
    });
    await tx.provider.upsert({
      where: { id: providerId },
      create: { id: providerId, userId: ownerId, businessName: "Kampala Venues Demo",
        isApproved: true, moderationStatus: "approved", onboardingStatus: "completed", onlinePaymentsEnabled: false },
      update: {}
    });
    for (const [index, site] of catalog.entries()) {
      const venueId = `demo-venue-${site.slug}`;
      const name = `Demo • ${site.name}`;
      const photos = [`${media}/${site.slug}.webp`, `${media}/${site.slug}-detail.webp`];
      const venue = { name, address: `${site.area}, Kampala`, lat: site.lat, lng: site.lng, photos, active: true,
        info: `${site.profile}\n\nFictional venue for testing Gabla. The prices, location pin and generated photos are illustrative.` };
      await tx.venue.upsert({ where: { id: venueId, providerId }, create: { id: venueId, providerId, ...venue }, update: venue });

      for (const [position, [spaceName, capacity, baseUgx]] of site.rooms.entries()) {
        const spaceId = `${venueId}-space-${position + 1}`;
        const space = { name: spaceName, capacity, photos: [photos[position]], weekdays: allDays,
          opensMinute: index === 2 ? 480 : 540, closesMinute: index === 2 ? 1140 : 1380, active: true,
          info: position === 0 ? "Main event space with a flexible floor plan." : "A more intimate space for smaller groups.",
          amenities: index === 2 ? ["Chairs", "Tables", "Parking", "Projector"] : ["Chairs", "Tables", "Parking", "Catering area"] };
        await tx.venueSpace.upsert({ where: { id: spaceId, venueId }, create: { id: spaceId, venueId, ...space }, update: space });

        const packages = [
          { name: "Space only", info: "Hire the space and arrange the rest yourself.", baseUgx, extras: [] },
          { name: index === 2 ? "Conference setup" : "Hosted event",
            info: "Start with the venue and customize the extras to suit your event.", baseUgx,
            extras: index === 2
              ? [option(1, "Lunch and refreshments", 30_000, true), option(2, "Screen and microphones", 160_000)]
              : [option(1, "Buffet catering", 42_000, true), option(2, "Decor and table linen", 280_000), option(3, "DJ and sound", 330_000)] }
        ];
        for (const [slot, plan] of packages.entries()) {
          const id = `${spaceId}-package-${slot + 1}`;
          await tx.venuePackage.upsert({ where: { id, spaceId },
            create: { id, spaceId, ...plan, active: true }, update: { ...plan, active: true } });
        }

        if (position === 0 && index < 4) {
          const id = `${spaceId}-demo-block`;
          const block = {
            startsAt: kampalaSlot(index + 1, 14),
            endsAt: kampalaSlot(index + 1, 18),
            status: "blocked", source: "external", note: "Synthetic calendar block for demo.",
            details: { venueName: name, spaceName },
          };
          await tx.venueBooking.upsert({ where: { id, spaceId }, create: { id, spaceId, ...block }, update: block });
        }
      }
    }
  });
  console.log("Seeded 6 demo venues, 12 spaces, 24 packages and 4 manual blocks.");
  console.log(`Acacia Pavilion sample block: ${kampalaSlot(1, 14).toISOString()} to ${kampalaSlot(1, 18).toISOString()}`);
} finally {
  await prisma.$disconnect();
}
