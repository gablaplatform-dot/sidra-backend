// Run sqlite-push.js and create-renting-category.mjs against the same database first.
// DATABASE_URL=file:/absolute/path/demo.db node scripts/seed-kampala-demo-rentals.mjs
// Add --clear to remove the sample listings from that database.
import { isAbsolute } from "node:path";
import { PrismaClient } from "@prisma/client";

const args = process.argv.slice(2);
if (args.some((arg) => !["--live", "--clear"].includes(arg)) || new Set(args).size !== args.length) {
  throw new Error("Usage: node scripts/seed-kampala-demo-rentals.mjs [--live] [--clear]");
}

const databaseUrl = process.env.DATABASE_URL;
const databasePath = databaseUrl?.startsWith("file:") ? databaseUrl.slice(5) : "";
const live = args.includes("--live");
if (!isAbsolute(databasePath) || /[?#]/.test(databasePath)) {
  throw new Error("Set DATABASE_URL explicitly to an absolute SQLite file.");
}
if (live ? databasePath !== "/data/sidra.db" : process.env.NODE_ENV === "production" || databasePath === "/data/sidra.db") {
  throw new Error("The live database requires --live and the sidra-api volume path.");
}

const ownerId = "demo-kampala-rentals-owner";
const providerId = "demo-kampala-rentals-provider";

// Area centroids are approximate. Monthly asking-rent context:
// https://homes.ug/blog/rental-prices-in-kampala-2026-what-each-neighbourhood-costs
// https://mainstopproperties.com/houses-for-rent-in-kampala/
// Each area has two samples: [property type, bedrooms, bathrooms, monthly UGX].
const areas = [
  ["Ntinda", 0.354, 32.615, "Ntinda Trading Centre", [["Apartment", 2, 2, 1_250_000], ["House", 3, 2, 2_100_000]]],
  ["Kisaasi", 0.378, 32.602, "Kisaasi Trading Centre", [["Apartment", 2, 1, 900_000], ["Bedsitter", 0, 1, 380_000]]],
  ["Bukoto", 0.353, 32.598, "Bukoto Market", [["Apartment", 1, 1, 950_000], ["House", 3, 2, 2_300_000]]],
  ["Kyanja", 0.399, 32.597, "Kyanja Trading Centre", [["Apartment", 2, 2, 1_100_000], ["House", 3, 2, 1_850_000]]],
  ["Naalya", 0.363, 32.642, "Quality Shopping Village", [["Apartment", 2, 2, 1_150_000], ["House", 3, 2, 1_950_000]]],
  ["Najjera", 0.382, 32.634, "Najjera Trading Centre", [["Apartment", 1, 1, 750_000], ["House", 3, 2, 1_500_000]]],
  ["Kiwatule", 0.369, 32.624, "Kiwatule Recreation Centre", [["Apartment", 2, 2, 1_050_000], ["House", 3, 2, 1_800_000]]],
  ["Namugongo", 0.388, 32.652, "Uganda Martyrs Shrine", [["House", 2, 1, 850_000], ["Bedsitter", 0, 1, 330_000]]],
  ["Kireka", 0.347, 32.648, "Kireka Market", [["Apartment", 1, 1, 700_000], ["Single Room", 0, 1, 290_000]]],
  ["Makerere", 0.334, 32.569, "Makerere University Main Gate", [["Bedsitter", 0, 1, 450_000], ["Single Room", 0, 1, 300_000]]],
  ["Wandegeya", 0.333, 32.576, "Wandegeya Market", [["Apartment", 1, 1, 800_000], ["Rooms", 2, 1, 560_000]]],
  ["Kamwokya", 0.342, 32.594, "Kamwokya Market", [["Apartment", 1, 1, 950_000], ["Bedsitter", 0, 1, 420_000]]],
  ["Kololo", 0.332, 32.598, "Kololo Independence Grounds", [["Apartment", 2, 2, 3_800_000], ["House", 4, 3, 6_000_000]]],
  ["Naguru", 0.348, 32.605, "Naguru Hospital", [["Apartment", 2, 2, 2_600_000], ["House", 3, 2, 3_600_000]]],
  ["Bugolobi", 0.316, 32.615, "Village Mall", [["Apartment", 1, 1, 1_550_000], ["House", 3, 2, 2_950_000]]],
  ["Mbuya", 0.325, 32.627, "Mbuya Trading Centre", [["Apartment", 2, 2, 1_900_000], ["House", 3, 2, 2_500_000]]],
  ["Muyenga", 0.296, 32.611, "Tank Hill Road", [["Apartment", 2, 2, 1_600_000], ["House", 3, 2, 2_850_000]]],
  ["Buziga", 0.257, 32.615, "Buziga Trading Centre", [["House", 3, 2, 1_950_000], ["Apartment", 1, 1, 940_000]]],
  ["Munyonyo", 0.252, 32.624, "Speke Resort Munyonyo", [["Apartment", 2, 2, 2_250_000], ["House", 4, 3, 4_150_000]]],
  ["Lubowa", 0.245, 32.565, "Quality Shopping Village Lubowa", [["House", 3, 2, 2_150_000], ["Apartment", 2, 2, 1_400_000]]],
];

const stock = (id) => `https://images.unsplash.com/photo-${id}?auto=format&fit=crop&w=1000&q=80`;
const housePhotos = [
  "1600596542815-ffad4c1539a9", "1512917774080-9991f1c4c750", "1600585154340-be6161a56a0c",
  "1449247709967-d4461a6a6103", "1523217582562-09d0def993a6", "1494526585095-c41746248156",
  "1570129477492-45c003edd2be",
].map(stock);
const unitPhotos = [
  "1522708323590-d24dbb6b0267", "1560448204-e02f11c3d0e2", "1502672260266-1c1ef2d93688",
  "1501183638710-841dd1904471", "1536376072261-38c75010e6c9", "1560448204-603b3fc33ddc",
].map(stock);
const interiors = [
  "1505693314120-0d443867891c", "1484154218962-a197022b5858", "1600607687939-ce8a6c25118c",
].map(stock);
const localCovers = {
  "Kololo Apartment": ["e/ef/Apartment_block_in_kololo_Kampala.jpg", "Alvinategyeka"],
  "Kisaasi Apartment": ["8/88/Homes_in_Kisaasi_%2C_Kampala_uganda.jpg", "Ndahiro derrick"],
  "Lubowa House": ["6/68/A_mansion_in_Uganda.jpg", "Okware timothy"],
};

const now = Date.now();
const listings = areas.flatMap(([neighbourhood, lat, lng, landmark, variants], areaIndex) =>
  variants.map(([propertyType, bedrooms, bathrooms, price], index) => {
    const number = areaIndex * 2 + index;
    const house = propertyType === "House";
    const amenities = ["Water supply", "Private bathroom", "Prepaid electricity"];
    const furnished = propertyType === "Apartment" && areaIndex % 3 === 0;
    if (house || propertyType === "Apartment") amenities.push("Kitchen", "Parking");
    if (house) amenities.push("Security", "Gated compound");
    if (propertyType === "Apartment" && bathrooms > 1) amenities.push("Balcony");
    if (furnished) amenities.push("Internet ready");

    const photos = house ? housePhotos : unitPhotos;
    let imageUrl = photos[number % photos.length];
    let photoCredit = "Illustrative photos from Unsplash.";
    const local = localCovers[`${neighbourhood} ${propertyType}`];
    if (local) {
      const [path, author] = local;
      const filename = path.split("/").at(-1);
      imageUrl = `https://thumb.wikimedia.org/wikipedia/commons/thumb/${path}/960px-${filename}`;
      photoCredit = `Cover photo by ${author}, resized, CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/), source https://commons.wikimedia.org/wiki/File:${filename}. Illustrative interior from Unsplash.`;
    }

    return {
      id: `demo-kampala-rental-${neighbourhood.toLowerCase()}-${index + 1}`,
      name: `Demo • ${bedrooms ? `${bedrooms}-bed ` : ""}${propertyType} in ${neighbourhood}`,
      description: `Sample listing for testing. This property is unavailable for rent. The map pin is approximate. ${photoCredit}`,
      price,
      type: "service",
      status: "approved",
      bookingMode: "none",
      onlinePaymentEnabled: false,
      media: { imageUrl, gallery: [imageUrl, interiors[number % interiors.length]] },
      customFields: {
        propertyType, bedrooms, bathrooms, furnished, amenities, neighbourhood, landmark,
        deposit: price,
        advanceMonths: house ? 2 : 1,
        otherFees: 0,
        feesNote: "Sample terms only.",
        availableFrom: new Date(now + (7 + number % 24) * 86_400_000).toISOString().slice(0, 10),
      },
      lat: lat + (index ? 0.0016 : -0.0008),
      lng: lng + (index ? -0.0015 : 0.0006),
      address: `${neighbourhood}, Greater Kampala (approximate)`,
      createdAt: new Date(now - number * 60_000),
    };
  })
);

const prisma = new PrismaClient();
try {
  if (args.includes("--clear")) {
    const { count } = await prisma.serviceProduct.deleteMany({
      where: { providerId, id: { in: listings.map(({ id }) => id) } },
    });
    process.stdout.write(`Removed ${count} Kampala demo listings.\n`);
  } else {
    const category = await prisma.category.findFirst({
      where: { name: "Renting", taxonomyKind: "service" },
    });
    const serviceCategory = await prisma.serviceCategory.findFirst({ where: { name: "Renting" } });
    if (!category || !serviceCategory) throw new Error("Create the Renting category before seeding.");

    await prisma.$transaction([
      prisma.user.upsert({
        where: { id: ownerId },
        create: { id: ownerId, name: "Kampala Rentals Demo", role: "provider", isActive: false },
        update: {},
      }),
      prisma.provider.upsert({
        where: { id: providerId },
        create: {
          id: providerId, userId: ownerId, categoryId: category.id,
          businessName: "Kampala Rentals Demo", isApproved: true, moderationStatus: "approved",
          onboardingStatus: "completed", onlinePaymentsEnabled: false,
        },
        update: {},
      }),
      ...listings.map(({ id, ...fields }) => {
        const data = { ...fields, providerId, categoryId: category.id, serviceCategoryId: serviceCategory.id };
        return prisma.serviceProduct.upsert({
          where: { id, providerId },
          create: { id, ...data },
          update: data,
        });
      }),
    ]);
    process.stdout.write(`Seeded ${listings.length} demo rentals across ${areas.length} Kampala-area neighbourhoods.\n`);
  }
} finally {
  await prisma.$disconnect();
}
