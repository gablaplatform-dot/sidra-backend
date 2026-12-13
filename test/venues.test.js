import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

test("venues support customizable requests and exclusive availability per space", async (t) => {
  const directory = await mkdtemp(join(tmpdir(), "gabla-venues-"));
  process.env.DATABASE_URL = "file:" + join(directory, "test.db");
  process.env.JWT_SECRET = "isolated-venues-tests";
  const { prisma } = await import("../src/config/db.js");
  t.after(async () => {
    await prisma.$disconnect();
    await rm(directory, { recursive: true, force: true });
  });
  execFileSync(process.execPath, [fileURLToPath(new URL("../scripts/sqlite-push.js", import.meta.url))]);
  const { buildApp } = await import("../src/app.js");
  const { env } = await import("../src/config/env.js");
  const { signAccessToken } = await import("../src/utils/jwt.js");
  const createUser = (name, role) => prisma.user.create({ data: { name, role } });
  const [owner, other, unapproved, guest, empty] = await Promise.all([
    createUser("Owner", "provider"), createUser("Other", "provider"), createUser("Unapproved", "provider"),
    createUser("Guest", "user"), createUser("Empty wallet", "user")
  ]);
  for (const account of [owner, other, unapproved]) {
    await prisma.provider.create({
      data: {
        userId: account.id, businessName: account.name, isApproved: account !== unapproved,
        moderationStatus: account === unapproved ? "pending" : "approved"
      }
    });
  }
  const server = buildApp().listen(0, "127.0.0.1");
  t.after(() => new Promise((resolve, reject) => server.close((error) => error ? reject(error) : resolve())));
  await once(server, "listening");

  const root = `http://127.0.0.1:${server.address().port}/api/v1`;
  async function request(path, { user, body, status = 200, method = body ? "POST" : "GET" } = {}) {
    const token = user && signAccessToken({
      payload: { sub: user.id, role: user.role }, secret: env.jwtSecret, issuer: env.jwtIssuer, ttlSeconds: 300
    });
    const response = await fetch(root + path, {
      method,
      headers: {
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        ...(body ? { "Content-Type": "application/json" } : {})
      },
      ...(body ? { body: JSON.stringify(body) } : {})
    });
    const json = await response.json();
    assert.ok([status].flat().includes(response.status), `HTTP ${response.status}: ${JSON.stringify(json)}`);
    return json.data ?? json.error;
  }

  const hostPath = "/venues/host";
  const venueBody = {
    name: "Garden Pavilion", address: "Kololo, Kampala", lat: 0.331, lng: 32.599,
    info: "Garden and reception hall", photos: ["https://example.test/venue.jpg"]
  };
  await request(hostPath + "/sites", { user: unapproved, body: venueBody, status: 403 });
  const venue = await request(hostPath + "/sites", { user: owner, body: venueBody, status: 201 });
  const spaceInput = {
    name: "Garden", capacity: 100, weekdays: [0, 1, 2, 3, 4, 5, 6],
    opensMinute: 480, closesMinute: 1320, amenities: ["Chairs", "Tables"]
  };
  const spaces = `${hostPath}/sites/${venue.id}/spaces`;
  const garden = await request(spaces, { user: owner, body: spaceInput, status: 201 });
  const hall = await request(spaces, { user: owner, body: { ...spaceInput, name: "Hall" }, status: 201 });
  await request(`${spaces}/${garden.id}`, { user: other, body: spaceInput, method: "PUT", status: 404 });
  const food = { id: randomUUID(), label: "Catering", priceUgx: 10000, perGuest: true };
  const music = { id: randomUUID(), label: "Music", priceUgx: 150000, perGuest: false };
  const planBody = { name: "Reception package", baseUgx: 500000, extras: [food, music] };
  const packagePath = `${hostPath}/spaces/${garden.id}/packages`;
  const plan = await request(packagePath, { user: owner, body: planBody, status: 201 });
  await request(`${hostPath}/spaces/${hall.id}/packages`, {
    user: owner, body: { name: "Venue only", baseUgx: 900000 }, status: 201
  });
  await request(`${packagePath}/${plan.id}`, { user: other, body: planBody, method: "PUT", status: 404 });

  const detailsPath = `/venues/sites/${venue.id}`;
  const contactPath = detailsPath + "/contact";
  assert.equal((await request(detailsPath)).hasContact, false);
  assert.equal((await request(contactPath, { user: guest, status: 404 })).code, "VENUE_CONTACT_UNAVAILABLE");
  const phone = "+1 202-555-0142";
  await request(`${hostPath}/sites/${venue.id}`, {
    user: owner, method: "PUT", body: { ...venueBody, contactPhone: phone }
  });
  const publicDetail = await request(detailsPath);
  assert.equal(publicDetail.hasContact, true);
  assert.equal("contactPhone" in publicDetail, false);
  assert.ok(!JSON.stringify(publicDetail).includes(phone));
  await request(contactPath, { status: 401 });
  await request(contactPath, { body: { expectedCost: 1 }, status: 401 });
  const quote = await request(contactPath, { user: guest });
  assert.equal(quote.cost, 1);
  assert.equal((await request(contactPath, { user: guest, body: { expectedCost: 0 }, status: 409 })).code, "COIN_PRICE_CHANGED");
  const reveal = () => request(contactPath, { user: guest, body: { expectedCost: 1 } });
  const reveals = await Promise.all([reveal(), reveal()]);
  assert.deepEqual(reveals.map(({ spent }) => spent).sort(), [0, 1]);
  assert.ok(reveals.every((item) => item.phone === phone));
  assert.deepEqual(await request(contactPath, { user: guest }), { cost: 0, balance: quote.balance - 1 });
  assert.deepEqual(await request(contactPath, { user: owner, body: { expectedCost: 0 } }), { phone, spent: 0 });
  await request(contactPath, { user: empty });
  await prisma.coinWallet.update({ where: { userId: empty.id }, data: { balance: 0 } });
  assert.equal((await request(contactPath, { user: empty, body: { expectedCost: 1 }, status: 409 })).code, "INSUFFICIENT_COINS");

  const tomorrow = new Date();
  const start = new Date(Date.UTC(tomorrow.getUTCFullYear(), tomorrow.getUTCMonth(), tomorrow.getUTCDate() + 2, 11));
  const end = new Date(+start + 4 * 3_600_000);
  const times = { startsAt: start.toISOString(), endsAt: end.toISOString() };
  const filter = new URLSearchParams({ ...times, q: "Kololo", maxPrice: "500000", guests: "30", lat: "0.331", lng: "32.599" });
  const search = () => request("/venues/sites?" + filter);
  const fixtures = await search();
  assert.equal(fixtures.total, 1);
  assert.equal(fixtures.items[0].spaceCount, 1);
  assert.equal(fixtures.items[0].fromUgx, 500000);
  assert.equal((await request("/venues/sites?lat=0&lng=0&radiusKm=1")).total, 0);
  assert.equal((await request("/venues/sites?minPrice=800000")).items[0].fromUgx, 900000);
  assert.equal((await request("/venues/sites?minPrice=100&maxPrice=50", { status: 400 })).code, "VALIDATION_ERROR");
  assert.equal((await request("/venues/sites?guests=101")).total, 0);

  const url = `/venues/spaces/${garden.id}/bookings`;
  const booking = {
    ...times, packageId: plan.id, packageVersion: plan.updatedAt,
    guests: 30, extraIds: [food.id], expectedTotalUgx: 800000, requestId: randomUUID()
  };
  await request(url, { user: guest, body: { ...booking, expectedTotalUgx: 650000 }, status: 409 });
  await request(url, { user: guest, body: {
    ...booking, packageVersion: new Date(Date.parse(plan.updatedAt) - 1000).toISOString()
  }, status: 409 });
  await request(url, { user: guest, body: { ...booking, guests: 101 }, status: 409 });
  const first = await request(url, { user: guest, body: booking, status: 201 });
  assert.equal(first.totalUgx, 800000);
  assert.deepEqual(first.details.extras, [food]);
  assert.equal((await request(url, { user: guest, body: booking, status: 201 })).id, first.id);
  assert.equal((await search()).total, 1, "pending requests do not block search");

  const otherRequest = await request(url, { user: empty, body: {
    ...booking, requestId: randomUUID(), extraIds: [], expectedTotalUgx: 500000
  }, status: 201 });
  const decision = (row) => `${hostPath}/bookings/${row.id}/decision`;
  const blockPath = `${hostPath}/spaces/${garden.id}/blocks`;
  await request(decision(first), { user: other, body: { action: "approve" }, status: 404 });
  const block = await request(blockPath, { user: owner, body: { ...times, note: "Private external booking" }, status: 201 });
  assert.equal(block.status, "blocked");
  assert.equal((await search()).total, 0);
  const detail = await request(`/venues/sites/${venue.id}?` + new URLSearchParams(times));
  assert.equal(detail.spaces.find((item) => item.id === garden.id).available, false);
  assert.equal(detail.spaces.find((item) => item.id === hall.id).available, true);
  assert.ok(!JSON.stringify(detail).includes("Private external booking"));
  await request(decision(first), { user: owner, body: { action: "approve" }, status: 409 });
  await request(decision(block), { user: owner, body: { action: "unblock" } });
  const confirmed = await request(decision(first), { user: owner, body: { action: "approve" } });
  assert.equal(confirmed.status, "confirmed");
  await request(decision(otherRequest), { user: owner, body: { action: "approve" }, status: 409 });
  await request(blockPath, { user: owner, body: times, status: 409 });
  const adjacentEnd = new Date(+end + 60 * 60_000).toISOString();
  const adjacent = await request(blockPath, { user: owner, body: { startsAt: times.endsAt, endsAt: adjacentEnd }, status: 201 });
  await request(decision(adjacent), { user: owner, body: { action: "unblock" } });
  const customer = await request("/venues/bookings?status=confirmed", { user: guest });
  assert.deepEqual(customer.items.map(({ id }) => id), [first.id]);
  assert.equal((await request(hostPath + "/bookings?status=pending", { user: owner })).items[0].id, otherRequest.id);

  const later = {
    startsAt: new Date(+start + 86_400_000).toISOString(),
    endsAt: new Date(+end + 86_400_000).toISOString()
  };
  const pending = await request(url, { user: guest, body: {
    ...booking, ...later, requestId: randomUUID()
  }, status: 201 });
  const [review, external] = await Promise.all([
    request(decision(pending), { user: owner, body: { action: "approve" }, status: [200, 409] }),
    request(blockPath, { user: owner, body: later, status: [201, 409] })
  ]);
  assert.equal([review, external].filter((row) => ["confirmed", "blocked"].includes(row.status)).length, 1);
  assert.equal([review, external].filter((row) => row.code === "VENUE_UNAVAILABLE").length, 1);

  const { withinVenueHours } = await import("../src/services/venue.service.js");
  const overnight = { weekdays: [6], opensMinute: 1080, closesMinute: 120 };
  assert.equal(withinVenueHours(overnight, new Date("2027-01-02T21:30:00Z"), new Date("2027-01-02T22:30:00Z")), true);
  assert.equal(withinVenueHours(overnight, new Date("2027-01-02T22:30:00Z"), new Date("2027-01-02T23:30:00Z")), false);
  const alwaysOpen = { weekdays: [6, 0], opensMinute: 0, closesMinute: 0 };
  assert.equal(withinVenueHours(alwaysOpen, new Date("2027-01-02T19:30:00Z"), new Date("2027-01-03T05:30:00Z")), true);
  assert.equal(withinVenueHours({ ...alwaysOpen, weekdays: [6] },
    new Date("2027-01-02T19:30:00Z"), new Date("2027-01-03T05:30:00Z")), false);
});
