// One-time, idempotent: the Services tab now shows only "Renting" - every other service-taxonomy
// category is deactivated (isActive: false) so it stops being customer-discoverable (the public
// /service-categories list, the provider's /mine category picker, and general browse/search/nearby
// all read this flag - see ListingService#_activeServiceCategoryIds). Nothing is deleted: the
// categories, their listings and any bookings stay in the database, untouched and reversible.
// Safe to re-run - only flips rows that are currently active and not "Renting".
import { PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

async function main() {
  const toHide = await prisma.category.findMany({
    where: { taxonomyKind: 'service', isActive: true, name: { not: 'Renting' } },
    select: { id: true, name: true }
  });

  if (!toHide.length) {
    console.log(JSON.stringify({ alreadyHidden: true }, null, 2));
    return;
  }

  const result = await prisma.category.updateMany({
    where: { id: { in: toHide.map((c) => c.id) } },
    data: { isActive: false }
  });

  console.log(JSON.stringify({ hidden: result.count, categories: toHide.map((c) => c.name) }, null, 2));
}

main().catch((error) => { console.error(error.message); process.exitCode = 1; }).finally(() => prisma.$disconnect());
