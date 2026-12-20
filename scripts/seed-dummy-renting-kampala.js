// Seeds a handful of dummy Renting listings around Kampala for one provider, so the Renting map/
// list screens have real data to show while testing. Locations, prices, amenities and photos are
// drawn from NyumbaUg's own mock catalog (../NyumbaUg/frontend/src/lib/mockRentals.ts), so they
// match the reference project's neighbourhoods and look like real Kampala listings, not placeholders.
//
//   node scripts/seed-dummy-renting-kampala.js            seed (adds to the provider's listings)
//   node scripts/seed-dummy-renting-kampala.js --clear     remove just the listings this script created
//   node scripts/seed-dummy-renting-kampala.js --provider <id>   target a different provider
import dotenv from "dotenv";
import { PrismaClient } from "@prisma/client";

dotenv.config();

if (process.env.NODE_ENV === "production") {
  process.stderr.write("Refusing to seed dummy listings in production.\n");
  process.exit(1);
}

const prisma = new PrismaClient();
const args = process.argv.slice(2);
const CLEAR_ONLY = args.includes("--clear");
const providerArgIdx = args.indexOf("--provider");
const PROVIDER_ID = providerArgIdx >= 0 ? args[providerArgIdx + 1] : "cmx0vvjz30002m1qn7y3n1cow"; // DEMO Rentals Agent

const log = (message) => process.stdout.write(`${message}\n`);
const img = (id) => `https://images.unsplash.com/photo-${id}?auto=format&fit=crop&w=1200&q=80`;

// A tag in each listing's customFields so --clear only ever removes what this script created,
// never a listing the provider (or another seed) actually made.
const SEED_TAG = "dummy-kampala-seed";

// Real Unsplash photo ids already used by the NyumbaUg reference project for house/apartment
// exteriors and interiors - verified to exist by grepping its source rather than guessed.
const EXTRA_PHOTOS = [
  "1449247709967-d4461a6a6103", "1484154218962-a197022b5858", "1501183638710-841dd1904471",
  "1505693314120-0d443867891c", "1505873242700-f289a29e1e0f", "1512918728675-ed5a9ecdebfd",
  "1519710164239-da123dc03ef4", "1522156373667-4c7234bbd804", "1541123437800-1bb1317badc2",
  "1560185009-5bf9f2849488", "1560448204-603b3fc33ddc", "1600607687939-ce8a6c25118c",
];

// amenity text used in NyumbaUg's mock data -> the Renting category's own multi_select options
// (see Category.listingFields for "Renting" / taxonomyKind "service"), so these dummy listings
// carry the same kind of values a provider's own submission would.
const AMENITY_MAP = {
  "24/7 water": "Water supply", "Water tank": "Water supply", "Flood safe": "Water supply",
  Parking: "Parking", Security: "Security", "Secure gate": "Security", "24/7 security": "Security",
  "Gated community": "Gated compound", Balcony: "Balcony", "WiFi ready": "Internet ready",
  "Self contained": "Private bathroom", "Prepaid power": "Prepaid electricity", Furnished: "Furnished",
};
const mapAmenities = (list) => [...new Set(list.map((a) => AMENITY_MAP[a]).filter(Boolean))];

// propertyType must be one of the category's own options: Apartment | House | Bedsitter | Single Room | Rooms.
const PROPERTY_TYPE = {
  Apartment: "Apartment", Furnished: "Apartment", Bedsitter: "Bedsitter", "Single Room": "Single Room",
};

// A representative dozen pulled from NyumbaUg's mockRentals.ts, spread across real Kampala/Wakiso
// neighbourhoods with their real coordinates, so the map pins land in sensible places.
const LISTINGS = [
  { title: "Premium 2BR Apartment with Balcony", neighbourhood: "Ntinda", price: 1_200_000, type: "Apartment", beds: 2, baths: 2, lat: 0.354, lng: 32.616, photo: "1600596542815-ffad4c1539a9", amenities: ["24/7 water", "Security", "Balcony", "Parking"], furnished: false, desc: "A bright apartment near Ntinda trading centre with quick access to taxi stages, shops, and a secure compound." },
  { title: "Modern 1BR Unit", neighbourhood: "Kisaasi", price: 850_000, type: "Furnished", beds: 1, baths: 1, lat: 0.382, lng: 32.600, photo: "1512917774080-9991f1c4c750", amenities: ["Furnished", "WiFi ready"], furnished: true, desc: "A furnished unit in a quiet Kisaasi lane with dependable utilities and a clean modern finish." },
  { title: "Spacious Bedsitter", neighbourhood: "Najjera", district: "Wakiso", price: 250_000, type: "Bedsitter", beds: 1, baths: 1, lat: 0.388, lng: 32.638, photo: "1522708323590-d24dbb6b0267", amenities: ["Self contained", "Prepaid power"], furnished: false, desc: "A practical bedsitter for budget-conscious renters who want fast road access and privacy." },
  { title: "Self Contained Single", neighbourhood: "Makerere", price: 500_000, type: "Single Room", beds: 1, baths: 1, lat: 0.333, lng: 32.568, photo: "1560448204-e02f11c3d0e2", amenities: ["Security", "Water tank"], furnished: false, desc: "A compact single room close to Makerere with a private bathroom and a reliable compound caretaker." },
  { title: "Cozy Bedsitter Near Bukoto Market", neighbourhood: "Bukoto", price: 320_000, type: "Bedsitter", beds: 1, baths: 1, lat: 0.356, lng: 32.596, photo: "1523217582562-09d0def993a6", amenities: ["Self contained", "Prepaid power"], furnished: false, desc: "A tidy bedsitter in Bukoto with quick access to transport, shops, and a calm neighborhood feel." },
  { title: "Executive Furnished Studio", neighbourhood: "Nakasero", price: 1_800_000, type: "Furnished", beds: 1, baths: 1, lat: 0.318, lng: 32.584, photo: "1502005229762-cf1b2da7c5d6", amenities: ["Furnished", "Security", "WiFi ready"], furnished: true, desc: "A modern furnished studio in Nakasero with reliable utilities, tight security, and fast access to CBD." },
  { title: "Luxury 2BR Apartment", neighbourhood: "Kololo", price: 3_200_000, type: "Apartment", beds: 2, baths: 2, lat: 0.334, lng: 32.597, photo: "1502672260266-1c1ef2d93688", amenities: ["Security", "Parking", "Balcony"], furnished: false, desc: "A polished Kololo apartment with bright interiors, ample parking, and a quiet, high-end compound." },
  { title: "Family-Friendly House", neighbourhood: "Naguru", price: 2_500_000, type: "House", beds: 3, baths: 2, lat: 0.348, lng: 32.603, photo: "1600607688969-a5bfcd646154", amenities: ["Parking", "Security", "Water tank"], furnished: false, desc: "A spacious 3-bedroom house in Naguru with a calm compound, good natural light, and easy access to schools and malls." },
  { title: "Chic 1BR Apartment", neighbourhood: "Bugolobi", price: 1_700_000, type: "Apartment", beds: 1, baths: 1, lat: 0.311, lng: 32.614, photo: "1560448075-bb485b067938", amenities: ["Security", "Parking"], furnished: false, desc: "A clean Bugolobi 1BR with modern finishes, reliable water supply, and quick access to the Village Mall area." },
  { title: "Hilltop 2BR with City Views", neighbourhood: "Muyenga", price: 2_200_000, type: "Apartment", beds: 2, baths: 2, lat: 0.303, lng: 32.611, photo: "1554995207-c18c203602cb", amenities: ["Balcony", "Security", "Parking", "Water tank"], furnished: false, desc: "A bright Muyenga 2BR set on higher ground with great airflow, views, and secure parking." },
  { title: "Gated 2BR House", neighbourhood: "Lubowa", district: "Wakiso", price: 1_500_000, type: "House", beds: 2, baths: 2, lat: 0.243, lng: 32.576, photo: "1600585154340-be6161a56a0c", amenities: ["Gated community", "Security", "Parking", "Water tank"], furnished: false, desc: "A well-kept Lubowa 2-bedroom house in a gated setting with secure access, calm surroundings, and reliable utilities." },
  { title: "Quiet Bedsitter in a Green Compound", neighbourhood: "Mbuya", price: 420_000, type: "Bedsitter", beds: 1, baths: 1, lat: 0.305, lng: 32.622, photo: "1493809842364-78817add7ffb", amenities: ["Self contained", "Parking"], furnished: false, desc: "A peaceful bedsitter in Mbuya with a green compound and dependable access roads." },
];

async function clearSeeded() {
  const removed = await prisma.serviceProduct.deleteMany({
    where: { providerId: PROVIDER_ID, customFields: { path: "seedTag", equals: SEED_TAG } }
  });
  log(`Removed ${removed.count} previously-seeded dummy listing(s).`);
}

async function seed() {
  const provider = await prisma.provider.findUnique({ where: { id: PROVIDER_ID } });
  if (!provider) throw new Error(`Provider ${PROVIDER_ID} not found.`);

  const rentingCategory = await prisma.category.findFirst({ where: { name: "Renting", taxonomyKind: "service" } });
  if (!rentingCategory) throw new Error('Renting service category not found - run scripts/create-renting-category.mjs first.');

  await clearSeeded();

  let created = 0;
  for (const [i, l] of LISTINGS.entries()) {
    const gallery = [l.photo, EXTRA_PHOTOS[(i * 2) % EXTRA_PHOTOS.length], EXTRA_PHOTOS[(i * 2 + 1) % EXTRA_PHOTOS.length]].map(img);
    await prisma.serviceProduct.create({
      data: {
        providerId: provider.id,
        serviceCategoryId: rentingCategory.id,
        name: l.title,
        description: l.desc,
        price: l.price,
        type: "service",
        status: "approved",
        media: { imageUrl: gallery[0], gallery },
        customFields: {
          seedTag: SEED_TAG,
          propertyType: PROPERTY_TYPE[l.type] ?? l.type,
          bedrooms: l.beds,
          bathrooms: l.baths,
          furnished: l.furnished,
          amenities: mapAmenities(l.amenities),
          neighbourhood: l.neighbourhood,
          landmark: `${l.neighbourhood} trading centre`,
          deposit: l.price,
          advanceMonths: 3,
          otherFees: 0,
          availableFrom: "2026-12-15",
        },
        lat: l.lat,
        lng: l.lng,
        address: `${l.neighbourhood}, ${l.district ?? "Kampala"}`,
        createdAt: new Date(Date.now() - i * 6 * 3600 * 1000),
      },
    });
    created += 1;
  }
  log(`Seeded ${created} dummy Renting listings around Kampala for provider "${provider.businessName}" (${provider.id}).`);
}

try {
  if (CLEAR_ONLY) await clearSeeded();
  else await seed();
} finally {
  await prisma.$disconnect();
}
