import { prisma } from "../config/db.js";
import { AppError } from "../utils/AppError.js";
import { coinSettings, debitPreviewCoins, ensureWallet } from "./coinWallet.service.js";

const approved = { isApproved: true, moderationStatus: "approved" };
const published = { active: true, provider: approved };
const orderBy = [{ name: "asc" }, { id: "asc" }];
const publicFields = { id: true, name: true, type: true, address: true, photos: true };
const courseFields = { id: true, name: true, description: true, costUgx: true, duration: true };
const pageSize = 18;
const contactCost = 1;

const fail = (statusCode, code, message) => new AppError({ statusCode, code, message });
const missing = () => fail(404, "EDUCATION_NOT_FOUND", "This institution or course could not be found.");
const unlockKey = (userId, institutionId) => ({ userId_institutionId: { userId, institutionId } });
const containsWords = (words, fields) => ({ AND: words.map((word) => ({
  OR: fields.map((field) => ({ [field]: { contains: word } }))
})) });

async function providerIdFor(userId) {
  const provider = await prisma.provider.findFirst({ where: { userId, ...approved }, select: { id: true } });
  if (!provider) throw fail(403, "EDUCATION_PROVIDER_APPROVAL_REQUIRED", "An approved provider account is required.");
  return provider.id;
}

async function contactFor(db, id) {
  const institution = await db.educationInstitution.findFirst({
    where: { id, ...published },
    select: { contactPhone: true, contactEmail: true, provider: { select: { userId: true } } }
  });
  if (!institution) throw missing();
  if (!institution.contactPhone && !institution.contactEmail) {
    throw fail(404, "EDUCATION_CONTACT_UNAVAILABLE", "This institution has not added contact details.");
  }
  return institution;
}

export class EducationService {
  async search({ q, type, location, maxCost, page }) {
    const words = q.split(/\s+/).filter(Boolean);
    const courses = { active: true, costUgx: maxCost === undefined ? undefined : { lte: maxCost } };
    const where = {
      ...published, type,
      address: location ? { contains: location } : undefined,
      ...(words.length ? {
        OR: [
          { ...containsWords(words, ["name", "type", "address", "info"]),
            ...(maxCost === undefined ? {} : { courses: { some: courses } }) },
          { courses: { some: { ...courses, ...containsWords(words, ["name", "description"]) } } }
        ]
      } : maxCost === undefined ? {} : { courses: { some: courses } })
    };
    const [rows, total] = await prisma.$transaction([
      prisma.educationInstitution.findMany({
        where, orderBy, skip: (page - 1) * pageSize, take: pageSize,
        select: {
          ...publicFields,
          _count: { select: { courses: { where: { active: true } } } },
          courses: { where: courses, orderBy: { costUgx: "asc" }, take: 1, select: { costUgx: true } }
        }
      }),
      prisma.educationInstitution.count({ where })
    ]);
    return {
      items: rows.map(({ courses: prices, _count, ...item }) => ({
        ...item, courseCount: _count.courses, fromUgx: prices[0]?.costUgx ?? null
      })),
      page, pageSize, total
    };
  }

  async detail(id) {
    const record = await prisma.educationInstitution.findFirst({
      where: { id, ...published },
      select: {
        ...publicFields, info: true, lat: true, lng: true, contactPhone: true, contactEmail: true,
        courses: { where: { active: true }, orderBy, select: courseFields }
      }
    });
    if (!record) throw missing();
    const { contactPhone, contactEmail, ...profile } = record;
    return { ...profile, hasContact: Boolean(contactPhone || contactEmail) };
  }

  async quote(userId, id) {
    const institution = await contactFor(prisma, id);
    const [settings, unlocked] = await Promise.all([
      coinSettings(prisma), prisma.educationContact.findUnique({ where: unlockKey(userId, id) })
    ]);
    const wallet = await ensureWallet(prisma, userId, settings.starterCoins);
    return { cost: unlocked || institution.provider.userId === userId ? 0 : contactCost, balance: wallet.balance };
  }

  async reveal(userId, id, expectedCost) {
    const { starterCoins } = await coinSettings(prisma);
    await ensureWallet(prisma, userId, starterCoins);
    return prisma.$transaction(async (tx) => {
      const institution = await contactFor(tx, id);
      const unlocked = await tx.educationContact.findUnique({ where: unlockKey(userId, id) });
      const spent = unlocked || institution.provider.userId === userId ? 0 : contactCost;
      if (spent > expectedCost) throw fail(409, "COIN_PRICE_CHANGED", "Check the current cost before revealing these contacts.");
      if (spent) {
        await debitPreviewCoins(tx, userId, spent, "You need one coin to reveal this institution's contacts.");
        await tx.educationContact.create({ data: { userId, institutionId: id, coins: spent } });
      }
      return { phone: institution.contactPhone, email: institution.contactEmail, spent };
    });
  }

  async managed(userId) {
    return prisma.educationInstitution.findMany({
      where: { providerId: await providerIdFor(userId) }, orderBy,
      select: { ...publicFields, active: true, _count: { select: { courses: true } } }
    });
  }

  async managedDetail(userId, id) {
    const record = await prisma.educationInstitution.findFirst({
      where: { id, providerId: await providerIdFor(userId) },
      include: { courses: { orderBy } }
    });
    if (!record) throw missing();
    return record;
  }

  async saveInstitution(userId, id, data) {
    const providerId = await providerIdFor(userId);
    if (!id) return prisma.educationInstitution.create({ data: { ...data, providerId } });
    const { count } = await prisma.educationInstitution.updateMany({ where: { id, providerId }, data });
    if (!count) throw missing();
    return { id };
  }

  async saveCourse(userId, institutionId, courseId, data) {
    const providerId = await providerIdFor(userId);
    if (!courseId) {
      const institution = await prisma.educationInstitution.findFirst({
        where: { id: institutionId, providerId }, select: { id: true }
      });
      if (!institution) throw missing();
      return prisma.educationCourse.create({ data: { ...data, institutionId } });
    }
    const { count } = await prisma.educationCourse.updateMany({
      where: { id: courseId, institutionId, institution: { providerId } }, data
    });
    if (!count) throw missing();
    return { id: courseId };
  }
}
