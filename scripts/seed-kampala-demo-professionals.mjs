// Apply npm run db:push before loading this catalog into a local test database.
import { isAbsolute } from "node:path";
import { PrismaClient } from "@prisma/client";

const args = process.argv.slice(2);
const live = args.length === 1 && args[0] === "--live";
if (!live && args.length) throw new Error("Usage: node scripts/seed-kampala-demo-professionals.mjs [--live]");

const dbUrl = process.env.DATABASE_URL ?? "";
const dbPath = dbUrl.startsWith("file:") ? dbUrl.slice(5) : "";
if (!isAbsolute(dbPath) || /[?#]/.test(dbPath)) throw new Error("Set an explicit absolute SQLite path.");
if (live ? dbPath !== "/data/sidra.db" || process.env.NODE_ENV !== "production"
  : process.env.NODE_ENV === "production" || dbPath.startsWith("/data/")) {
  throw new Error("The live seed requires --live and the sidra-api production volume path.");
}

const ownerId = "demo-kampala-professionals-owner";
const providerId = "demo-kampala-professionals-provider";
const media = "https://sidra-api.fly.dev/demo-professionals";
const catalog = [
  {
    slug: "amani", name: "Amani Health Practice", profession: "Doctor", area: "Ntinda",
    bio: "A fictional primary care practice with sample listings for consultations and routine checkups.",
    offers: [
      ["General consultation", 50000, "Sample appointment to discuss general health concerns."],
      ["Routine wellness visit", 80000, "Sample preventive checkup and health history consultation."]
    ]
  },
  {
    slug: "kato", name: "Kato Family Clinic", profession: "Doctor", area: "Bukoto",
    bio: "A fictional family practice with sample options for a first visit and a follow-up consultation.",
    offers: [
      ["Family medicine consultation", 60000, "Sample first visit for an adult patient."],
      ["Follow-up consultation", 35000, "Sample review visit to discuss progress after a prior consultation."]
    ]
  },
  {
    slug: "nalubega", name: "Nalubega Legal Studio", profession: "Lawyer", area: "Kololo",
    bio: "A fictional legal practice with example services for reviewing agreements and planning a small business.",
    offers: [
      ["Contract review", 180000, "Sample review of a short agreement with written comments."],
      ["Small business legal consultation", 120000, "Sample meeting to discuss requirements for a new business."]
    ]
  },
  {
    slug: "mugisha", name: "Mugisha Legal Desk", profession: "Lawyer", area: "Nakasero",
    bio: "A fictional law office with sample consultation and drafting services for everyday agreements.",
    offers: [
      ["Lease review", 150000, "Sample review of key terms in a residential tenancy agreement."],
      ["Agreement drafting", 220000, "Sample preparation of a straightforward written agreement."]
    ]
  },
  {
    slug: "namuli", name: "Namuli Design Office", profession: "Architect", area: "Muyenga",
    bio: "A fictional architecture studio showing examples of early design and residential space planning.",
    offers: [
      ["Residential design consultation", 160000, "Sample review of a residential project brief and design ideas."],
      ["Room layout planning", 250000, "Sample concept layout for one interior space."]
    ]
  },
  {
    slug: "ssemanda", name: "Ssemanda Building Studio", profession: "Architect", area: "Naguru",
    bio: "A fictional architecture practice with a sample portfolio of compact homes and renovation concepts.",
    offers: [
      ["Building concept sketch", 380000, "Sample drawings to explore a residential building concept."],
      ["Renovation planning session", 180000, "Sample consultation about potential changes to an existing home."]
    ]
  },
  {
    slug: "akello", name: "Akello Portrait Studio", profession: "Photographer", area: "Kisaasi",
    bio: "A fictional photography studio with example portrait sessions and business branding packages.",
    offers: [
      ["Professional headshot", 90000, "Sample studio session with a plain backdrop and two edited images."],
      ["Personal branding photo session", 230000, "Sample portrait session with several looks and a curated set of photos."]
    ]
  },
  {
    slug: "okello", name: "Okello Product Photography", profession: "Photographer", area: "Bugolobi",
    bio: "A fictional product photographer with sample packages for online shops and small brands.",
    offers: [
      ["Product photography", 140000, "Sample tabletop shoot for up to five small products."],
      ["Product campaign shoot", 320000, "Sample styled session for a small product campaign."]
    ]
  }
];

const prisma = new PrismaClient();
try {
  await prisma.$transaction(async (tx) => {
    await tx.user.upsert({
      where: { id: ownerId },
      create: { id: ownerId, name: "Professionals Demo Publisher", role: "provider", isActive: false },
      update: {}
    });
    await tx.provider.upsert({
      where: { id: providerId, userId: ownerId },
      create: {
        id: providerId, userId: ownerId, businessName: "Kampala Professionals Demo",
        isApproved: true, moderationStatus: "approved", onboardingStatus: "completed", onlinePaymentsEnabled: false
      },
      update: {}
    });

    for (const [index, entry] of catalog.entries()) {
      const id = `demo-professional-${entry.slug}`;
      const kind = entry.profession.toLowerCase();
      const gallery = [`${media}/${kind}-space.webp`, `${media}/${kind}-work.webp`];
      const profile = {
        name: `Demo • ${entry.name}`, profession: entry.profession, professionKey: kind,
        location: `${entry.area}, Kampala`,
        bio: `${entry.bio}\n\nThis is a test profile with generated photos and a sample contact number. No real service is offered.`,
        photo: `${media}/${entry.slug}.webp`, showGallery: true, gallery, active: true,
        // NANPA reserves 202-555-0100 through 202-555-0199 for fictional use.
        phone: `+1 202-555-${String(100 + index).padStart(4, "0")}`
      };
      await tx.professionalProfile.upsert({
        where: { id, providerId }, create: { id, providerId, ...profile }, update: profile
      });

      for (const [position, [name, priceUgx, description]] of entry.offers.entries()) {
        const offerId = `${id}-service-${position + 1}`;
        const service = { name, priceUgx, description, photos: [gallery[position]], active: true };
        await tx.professionalService.upsert({
          where: { id: offerId, profileId: id }, create: { id: offerId, profileId: id, ...service }, update: service
        });
      }
    }
  });
  process.stdout.write("Seeded 8 fictional Kampala professional profiles and 16 services.\n");
} finally {
  await prisma.$disconnect();
}
