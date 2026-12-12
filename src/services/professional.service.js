import { createHash } from "node:crypto";
import { prisma } from "../config/db.js";
import { generalMedicalSearch, professionKey, professions, professionalTerms, searchKinds } from "../domain/professions.js";
import { AppError } from "../utils/AppError.js";
import { scanText } from "./ai/contactGuard.service.js";
import { coinSettings, debitPreviewCoins, ensureWallet } from "./coinWallet.service.js";

const approved = { isApproved: true, moderationStatus: "approved" };
const visible = { active: true, provider: approved };
const publicCard = { id: true, name: true, profession: true, professionKey: true, location: true, photo: true };
const offerFields = { id: true, name: true, priceUgx: true, description: true, photos: true };
const offerOrder = [{ name: "asc" }, { id: "asc" }];
const profileOrder = [{ name: "asc" }, { id: "asc" }];
const directoryPageSize = 24;
const contactCost = 1;
const medicalProfessions = { professionKey: { in: ["doctor", "physician", "general practitioner", "family physician"] } };
const consultationTerms = ["general consultation", "family medicine consultation", "consultation", "checkup", "wellness visit", "primary care"];

const fail = (statusCode, code, message) => new AppError({ statusCode, code, message });
const notFound = () => fail(404, "PROFESSIONAL_NOT_FOUND", "Professional not found.");
const missingOffer = () => fail(404, "PROFESSIONAL_SERVICE_NOT_FOUND", "Service not found.");
const contains = (fields, terms) => fields.flatMap((field) => terms.map((term) => ({ [field]: { contains: term } })));

function assertPrivateNumber(...publicFields) {
  const containsPhone = publicFields.some((field) => {
    // The shared detector scans 2,000 characters. Overlap the chunks for longer profile bios.
    const chunks = field.length > 2000 ? [field.slice(0, 2000), field.slice(1900)] : [field];
    return chunks.some((text) => scanText(text).some(({ kind }) => kind === "phone"));
  });
  if (containsPhone) {
    throw fail(422, "CONTACT_DETAILS_NOT_ALLOWED", "Keep phone numbers in the private contact field.");
  }
}

async function owner(userId) {
  const provider = await prisma.provider.findFirst({ where: { userId, ...approved }, select: { id: true } });
  if (!provider) throw fail(403, "PROVIDER_APPROVAL_REQUIRED", "An approved provider account is required.");
  return provider.id;
}

async function visibleProfile(db, id, select) {
  const row = await db.professionalProfile.findFirst({ where: { ...visible, id }, select });
  if (!row) throw notFound();
  return row;
}

function score(query, values, local, related) {
  const fields = values.map(professionKey);
  if (fields.includes(query)) return 100;
  if (fields.some((field) => field.startsWith(query))) return 80;
  const matches = (terms) => terms.filter((term) => fields.some((field) => field.includes(term))).length;
  return 10 * matches(local) + 2 * matches(related);
}

export class ProfessionalService {
  constructor({ aiSearchService } = {}) {
    this.aiSearchService = aiSearchService;
  }

  async search(raw, enhance) {
    const query = professionKey(raw);
    const medical = generalMedicalSearch(query);
    const local = medical ? consultationTerms : query.length >= 2 ? professionalTerms(query) : [];
    const intent = enhance && !medical ? await this.aiSearchService?.professionalIntent(query.replace(/\+?\d[\d\s().-]{6,}\d/g, " ")) : null;
    const related = intent?.terms?.filter((term) => !local.includes(term)) ?? [];
    const terms = [...local, ...related].filter(Boolean);
    const categoryMatches = medical ? medicalProfessions : query ? { OR: contains(["professionKey"], terms) } : {};
    const profileMatches = medical ? medicalProfessions : { OR: contains(["name", "professionKey", "location"], terms) };
    const offerProfile = medical ? { ...visible, ...medicalProfessions } : visible;
    const [categoryRows, profiles, offers] = await Promise.all([
      prisma.professionalProfile.groupBy({
        by: ["professionKey", "profession"], where: { ...visible, ...categoryMatches },
        _count: { _all: true }, orderBy: { profession: "asc" }, take: 100
      }),
      terms.length ? prisma.professionalProfile.findMany({
        where: { ...visible, ...profileMatches },
        select: publicCard, orderBy: profileOrder, take: 100
      }) : [],
      terms.length ? prisma.professionalService.findMany({
        where: { active: true, profile: offerProfile, OR: contains(["name", "description"], terms) },
        select: { ...offerFields, profile: { select: publicCard } }, orderBy: offerOrder, take: 100
      }) : []
    ]);
    const rank = (rows, fields) => rows.map((row) => ({ row, score: score(query, fields(row), local, related) }))
      .sort((a, b) => b.score - a.score);
    const byKey = new Map();
    for (const row of categoryRows) {
      const category = byKey.get(row.professionKey) ?? { key: row.professionKey, name: row.profession, count: 0 };
      category.count += row._count._all;
      byKey.set(row.professionKey, category);
    }
    const categories = rank([...byKey.values()], (row) => [row.name]);
    const professionals = rank(profiles, (row) => [row.name, row.profession, row.location]);
    const services = rank(offers, (row) => [row.name, row.description]);
    const ranked = { categories, professionals, services };
    const order = medical ? searchKinds : [...searchKinds].sort((a, b) => {
      const weight = (kind) => (ranked[kind][0]?.score ?? -100) + (intent?.kind === kind ? 25 : 0);
      return weight(b) - weight(a);
    });
    return {
      order, categories: categories.slice(0, 24).map(({ row }) => row),
      professionals: professionals.slice(0, 12).map(({ row }) => row),
      services: services.slice(0, 12).map(({ row }) => row)
    };
  }

  async directory(key, page, seed, rotation = 0) {
    const where = { ...visible, professionKey: professionKey(key) };
    const skip = (page - 1) * directoryPageSize;

    if (seed !== undefined) {
      return prisma.$transaction(async (tx) => {
        const matches = await tx.professionalProfile.findMany({ where, select: { id: true } });
        const remaining = matches.length - skip;
        if (remaining <= 0) return { items: [], more: false };

        // Rank the whole category before paging so the shuffled pages never overlap.
        const ranked = matches.map(({ id }) => ({
          id, rank: createHash("sha256").update(`${seed}:${id}`).digest("hex")
        })).sort((a, b) => a.rank.localeCompare(b.rank) || a.id.localeCompare(b.id));
        const ids = Array.from(
          { length: Math.min(directoryPageSize, remaining) },
          (_, index) => ranked[(rotation + skip + index) % ranked.length].id
        );
        const cards = await tx.professionalProfile.findMany({
          where: { id: { in: ids } }, select: publicCard
        });
        const byId = new Map(cards.map((card) => [card.id, card]));
        return { items: ids.map((id) => byId.get(id)), more: remaining > directoryPageSize };
      });
    }

    const items = await prisma.professionalProfile.findMany({
      where, select: publicCard, orderBy: profileOrder, skip, take: directoryPageSize + 1
    });
    return { items: items.slice(0, directoryPageSize), more: items.length > directoryPageSize };
  }

  async profile(id) {
    const { gallery, ...profile } = await visibleProfile(prisma, id, {
      ...publicCard, bio: true, showGallery: true, gallery: true,
      services: { where: { active: true }, select: offerFields, orderBy: offerOrder }
    });
    return { ...profile, gallery: profile.showGallery ? gallery : [] };
  }

  async contactQuote(id, userId) {
    const profile = await visibleProfile(prisma, id, { provider: { select: { userId: true } } });
    const [settings, previous] = await Promise.all([
      coinSettings(prisma), prisma.professionalContact.findUnique({ where: { userId_profileId: { userId, profileId: id } } })
    ]);
    const wallet = await ensureWallet(prisma, userId, settings.starterCoins);
    return { balance: wallet.balance, cost: previous || profile.provider.userId === userId ? 0 : contactCost };
  }

  async contact(id, userId, expectedCost) {
    const { starterCoins } = await coinSettings(prisma);
    await ensureWallet(prisma, userId, starterCoins);
    return prisma.$transaction(async (tx) => {
      const profile = await visibleProfile(tx, id, { phone: true, provider: { select: { userId: true } } });
      const previous = await tx.professionalContact.findUnique({ where: { userId_profileId: { userId, profileId: id } } });
      const spent = previous || profile.provider.userId === userId ? 0 : contactCost;
      if (spent > expectedCost) throw fail(409, "COIN_PRICE_CHANGED", "Check the current cost before revealing this number.");
      if (spent) {
        await debitPreviewCoins(tx, userId, spent, "You need one coin to reveal this number.");
        await tx.professionalContact.create({ data: { userId, profileId: id, coins: spent } });
      }
      return { phone: profile.phone, spent };
    });
  }

  async managed(userId) {
    return prisma.professionalProfile.findMany({
      where: { providerId: await owner(userId) }, orderBy: profileOrder,
      include: { services: { orderBy: offerOrder } }
    });
  }

  async saveProfile(userId, id, body) {
    const providerId = await owner(userId);
    assertPrivateNumber(body.name, body.profession, body.location, body.bio);
    const key = professionKey(body.profession);
    const profession = professions.find((entry) => professionKey(entry) === key) ?? body.profession;
    const data = { ...body, profession, professionKey: key };
    if (!id) return prisma.professionalProfile.create({ data: { ...data, providerId } });
    const saved = await prisma.professionalProfile.updateMany({ where: { id, providerId }, data });
    if (!saved.count) throw notFound();
    return prisma.professionalProfile.findUniqueOrThrow({ where: { id } });
  }

  async saveOffer(userId, profileId, id, data) {
    const providerId = await owner(userId);
    const profile = await prisma.professionalProfile.findFirst({ where: { id: profileId, providerId }, select: { id: true } });
    if (!profile) throw notFound();
    assertPrivateNumber(data.name, data.description);
    if (!id) return prisma.professionalService.create({ data: { ...data, profileId } });
    const saved = await prisma.professionalService.updateMany({ where: { id, profileId }, data });
    if (!saved.count) throw missingOffer();
    return prisma.professionalService.findUniqueOrThrow({ where: { id } });
  }
}
