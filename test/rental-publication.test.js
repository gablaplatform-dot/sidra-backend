import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

test("a provider outside Renting can publish a complete rental and find it again", async () => {
  const directory = await mkdtemp(join(tmpdir(), "gabla-rental-publication-"));
  const databaseUrl = "file:" + join(directory, "test.db");
  const previousDatabase = process.env.DATABASE_URL;
  process.env.DATABASE_URL = databaseUrl;
  const { prisma } = await import("../src/config/db.js");
  try {
    for (const script of ["sqlite-push.js", "create-renting-category.mjs"]) {
      execFileSync(process.execPath, [fileURLToPath(new URL("../scripts/" + script, import.meta.url))]);
    }
    const { ListingService } = await import("../src/services/listing.service.js");
    const rental = await prisma.serviceCategory.findFirstOrThrow({ where: { name: "Renting" } });
    const trade = await prisma.category.create({
      data: { name: "Fixture business category", taxonomyKind: "service" },
    });
    const user = await prisma.user.create({ data: { name: "Fixture owner", role: "provider" } });
    await prisma.provider.create({
      data: {
        userId: user.id,
        categoryId: trade.id,
        businessName: "Fixture business",
        isApproved: true,
        moderationStatus: "approved",
      },
    });

    const listings = new ListingService();
    const payload = {
      actorUserId: user.id,
      name: "House in Ntinda",
      type: "service",
      serviceCategoryId: rental.id,
      categoryId: trade.id,
      bookingMode: "none",
      price: 500000,
      lat: 0.344,
      lng: 32.6,
      address: "Ntinda",
      media: { imageUrl: "https://example.test/cover.jpg", gallery: [] },
      customFields: {
        propertyType: "House",
        bedrooms: 2,
        bathrooms: 1,
        neighbourhood: "Ntinda",
        furnished: true,
      },
    };

    await assert.rejects(
      () => listings.createListing({ ...payload, lat: null }),
      (error) => error.code === "RENTAL_LOCATION_REQUIRED",
    );
    await assert.rejects(
      () => listings.createListing({ ...payload, media: {} }),
      (error) => error.code === "RENTAL_PHOTO_REQUIRED",
    );
    await assert.rejects(
      () => listings.createListing({ ...payload, price: 0 }),
      (error) => error.code === "RENTAL_PRICE_REQUIRED",
    );
    const created = await listings.createListing(payload);
    assert.equal(created.status, "approved");
    const mine = await listings.listMine({ actorUserId: user.id, type: "service" });
    assert.deepEqual(mine.items.map((item) => item.id), [created.id]);
    const nearby = { lat: payload.lat, lng: payload.lng, radiusKm: 2 };
    const search = await listings.searchRentals({ ...nearby, furnished: true });
    assert.deepEqual(search.items.map((item) => item.id), [created.id]);
    assert.equal((await listings.searchRentals({ ...nearby, furnished: false })).total, 0);
    const updated = await listings.updateListing({
      actorUserId: user.id,
      listingId: created.id,
      updates: { price: 550000, serviceCategoryId: rental.id },
    });
    assert.equal(Number(updated.price), 550000);
    const publicListing = await listings.getPublicListing({ listingId: created.id });
    assert.equal(publicListing.media.imageUrl, payload.media.imageUrl);
    assert.equal(publicListing.lat, payload.lat);
  } finally {
    await prisma.$disconnect();
    await rm(directory, { recursive: true });
    if (previousDatabase === undefined) delete process.env.DATABASE_URL;
    else process.env.DATABASE_URL = previousDatabase;
  }
});
