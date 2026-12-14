// Run db:push first. Use --live only on the production volume.
import { createHash } from "node:crypto";
import { isAbsolute } from "node:path";
import { PrismaClient } from "@prisma/client";

const args = process.argv.slice(2);
const live = args.length === 1 && args[0] === "--live";
if (!live && args.length) throw new Error("Usage: node scripts/seed-kampala-demo-education.mjs [--live]");
const file = (process.env.DATABASE_URL ?? "").match(/^file:([^?#]+)$/)?.[1];
if (!file || !isAbsolute(file) || (live
  ? file !== "/data/sidra.db" || process.env.NODE_ENV !== "production"
  : file.startsWith("/data/") || process.env.NODE_ENV === "production")) {
  throw new Error("Use an isolated SQLite file, or run with --live on the production volume.");
}

function commons(title, author, license, width = 960) {
  const filename = title.replaceAll(" ", "_");
  const file = encodeURIComponent(filename);
  const hash = createHash("md5").update(filename).digest("hex").slice(0, 2);
  return {
    url: `https://upload.wikimedia.org/wikipedia/commons/thumb/${hash[0]}/${hash}/${file}/${width}px-${file}`,
    credit: `${title} — ${author}, ${license.toUpperCase().replaceAll("-", " ").replace("BY SA", "BY-SA")}. Resized for display.\nhttps://commons.wikimedia.org/wiki/File:${file}\nhttps://creativecommons.org/licenses/${license.replace(/-(\d+)/, "/$1")}/`
  };
}

const photos = {
  makerere: commons("Makerere University - Kampala.jpg", "sarahemcc", "by-2.0"),
  earlyYears: commons("Schools of Uganda.jpg", "Zahara5555", "by-sa-4.0"),
  computerLab: commons("New interior computer labaratory of Kawempe Community Library 03.jpg", "Fiktube", "by-sa-4.0"),
  schoolLibrary: commons("Creamland Primary School Library .jpg", "Mollykellogg17", "by-sa-4.0"),
  school: commons("Administration Block at Kololo Senior Secondary School, Kampala.jpg", "Ghobster", "by-sa-3.0"),
  campusLibrary: commons("Kyambogo University Central library.jpg", "Belovedliz", "by-sa-4.0", 500),
  books: commons("Books in bookshelves at Uganda Community Culture Centre 01.jpg", "Micheal Kaluba", "by-sa-4.0")
};

const sources = {
  digital: "https://www.aptech.ac.ug/short-courses",
  computing: "https://cocis.mak.ac.ug/cipsd/",
  management: "https://www.mtac.ac.ug/courses/short-courses",
  business: "https://mubs.ac.ug/programmes/",
  trades: "https://acct.ac.ug/new/wp-content/uploads/2026/07/ACCT-Brochure-2026.pdf",
  community: "https://unik.ac.ug/short-courses/"
};

// Prices, course descriptions, site names and pins are illustrative.
const catalog = [
  {
    slug: "ntinda-digital", name: "Ntinda Digital Skills Centre", type: "training",
    area: "Ntinda", lat: .355, lng: 32.623,
    info: "Practical evening classes for learners switching into technology or building skills for work.",
    photos: [photos.computerLab, photos.books], sources: [sources.digital, sources.computing],
    courses: [
      ["Advanced Excel", 400_000, "6 weeks", "Build dashboards with pivot tables and prepare recurring reports with Power Query."],
      ["Python and SQL for Data Analysis", 1_600_000, "12 weeks", "Clean spreadsheets, join datasets and write queries for a portfolio project."],
      ["Cybersecurity Fundamentals", 850_000, "8 weeks", "Practise secure workstation setup and work through simulated incident scenarios."]
    ]
  },
  {
    slug: "nakawa-business", name: "Nakawa Business and Hospitality College", type: "college",
    area: "Nakawa", lat: .328, lng: 32.618,
    info: "Career-focused training for hospitality, office administration and small business operations.",
    photos: [photos.campusLibrary, photos.computerLab], sources: [sources.business, sources.trades],
    courses: [
      ["Certificate in Hospitality Operations", 350_000, "1 term", "Practise front-desk routines, guest relations and food-service safety."],
      ["Bookkeeping for Small Businesses", 300_000, "2 weeks", "Record transactions, reconcile a cashbook and prepare a basic financial summary."],
      ["Diploma in Office Administration", 450_000, "1 semester", "Learn records management, meeting coordination and business correspondence."]
    ]
  },
  {
    slug: "makerere-extension", name: "Wandegeya Continuing Studies University", type: "university",
    area: "Wandegeya", lat: .336, lng: 32.575,
    info: "Continuing education for working adults, with short computing and project management programmes.",
    photos: [photos.makerere, photos.campusLibrary], sources: [sources.computing, sources.management],
    courses: [
      ["Computer Applications", 300_000, "5 weeks", "Use office software and shared documents to complete everyday study and workplace tasks."],
      ["Applied Machine Learning with Python", 700_000, "6 weeks", "Train and evaluate introductory prediction models using public datasets."],
      ["Project Planning and Reporting", 480_000, "2 weeks", "Create a work plan, assign responsibilities and build a progress report."]
    ]
  },
  {
    slug: "kololo-foundation", name: "Kololo Foundation School", type: "school",
    area: "Kololo", lat: .330, lng: 32.592,
    info: "A sample day-school profile with holiday learning clubs for primary and lower-secondary learners.",
    photos: [photos.school, photos.schoolLibrary], sources: [],
    courses: [
      ["Primary Reading Club", 80_000, "4 weeks", "Build reading confidence through guided practice and short storytelling activities."],
      ["Holiday Mathematics Workshop", 120_000, "3 weeks", "Work through practical numeracy exercises and revision activities in small groups."],
      ["Introduction to Coding for Learners", 150_000, "6 Saturdays", "Create simple animated stories and games with block-based coding."]
    ]
  },
  {
    slug: "banda-trades", name: "Banda Applied Trades Centre", type: "training",
    area: "Banda", lat: .347, lng: 32.634,
    info: "Workshop-led training for people pursuing entry-level roles in installation and maintenance.",
    photos: [photos.campusLibrary, photos.school], sources: [sources.trades],
    courses: [
      ["Solar Installation Basics", 350_000, "1 term", "Read installation diagrams and practise sizing and testing small solar systems."],
      ["Domestic Electrical Installation", 550_000, "1 semester", "Practise safe cable routing, circuit assembly and testing on training boards."],
      ["Workshop Safety Orientation", 0, null, "Review tool handling and safety procedures before using the practice workshop."]
    ]
  },
  {
    slug: "kawempe-community", name: "Kawempe Community Learning Hub", type: "other",
    area: "Kawempe", lat: .380, lng: 32.560,
    info: "A neighbourhood learning space with short courses in digital literacy, communication and enterprise skills.",
    photos: [photos.books, photos.earlyYears], sources: [sources.community, sources.management],
    courses: [
      ["Digital Literacy Drop-in", 0, null, "Practise email, online forms and safe browsing with a tutor on hand."],
      ["Introductory Ugandan Sign Language", 120_000, "4 weeks", "Learn greetings, fingerspelling and basic everyday exchanges."],
      ["Small Business Record Keeping", 180_000, "3 weeks", "Create simple records for sales, expenses, stock and cash."]
    ]
  }
];

const ownerId = "demo-kampala-education-owner";
const providerId = "demo-kampala-education-provider";
const prisma = new PrismaClient();
try {
  await prisma.$transaction(async (tx) => {
    await tx.user.upsert({
      where: { id: ownerId },
      create: { id: ownerId, name: "Education Demo Publisher", role: "provider", isActive: false },
      update: {}
    });
    await tx.provider.upsert({
      where: { id: providerId, userId: ownerId },
      create: {
        id: providerId, userId: ownerId, businessName: "Kampala Education Demo",
        isApproved: true, moderationStatus: "approved", onboardingStatus: "completed",
        onlinePaymentsEnabled: false
      },
      update: {}
    });
    for (const site of catalog) {
      const id = `demo-education-${site.slug}`;
      const info = [
        site.info,
        "Demo institution. Fees, courses and pins are illustrative. Gallery photos show other real Ugandan education spaces. Contact details are for testing.",
        ...(site.sources.length ? [`Course references\n${site.sources.join("\n")}`] : []),
        `Photo credits\n${site.photos.map(({ credit }) => credit).join("\n\n")}`
      ].join("\n\n");
      const data = {
        name: `Demo • ${site.name}`, type: site.type, address: `${site.area}, Kampala`,
        lat: site.lat, lng: site.lng, info, photos: site.photos.map(({ url }) => url),
        contactPhone: "+1 202-555-0142", contactEmail: "admissions@example.invalid", active: true
      };
      await tx.educationInstitution.upsert({ where: { id, providerId }, create: { id, providerId, ...data }, update: data });
      for (const [index, [name, costUgx, duration, description]] of site.courses.entries()) {
        const courseId = `${id}-course-${index + 1}`;
        const course = { name, costUgx, duration, description, active: true };
        await tx.educationCourse.upsert({
          where: { id: courseId, institutionId: id },
          create: { id: courseId, institutionId: id, ...course },
          update: course
        });
      }
    }
  });
  const courses = catalog.reduce((count, site) => count + site.courses.length, 0);
  console.log(`Seeded ${catalog.length} Kampala Education demo institutions and ${courses} courses.`);
} finally {
  await prisma.$disconnect();
}
