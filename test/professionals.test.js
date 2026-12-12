import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

test("professional listings, search and paid contact share the existing account and wallet", async (t) => {
  const directory = await mkdtemp(join(tmpdir(), "gabla-professionals-"));
  process.env.DATABASE_URL = "file:" + join(directory, "test.db");
  process.env.JWT_SECRET = "isolated-professionals-tests";
  const { prisma } = await import("../src/config/db.js");
  t.after(async () => {
    await prisma.$disconnect();
    await rm(directory, { recursive: true, force: true });
  });
  execFileSync(process.execPath, [fileURLToPath(new URL("../scripts/sqlite-push.js", import.meta.url))]);
  const { buildApp } = await import("../src/app.js");
  const { env } = await import("../src/config/env.js");
  const { signAccessToken } = await import("../src/utils/jwt.js");
  const { AiSearchService } = await import("../src/services/ai/aiSearch.service.js");
  const intent = t.mock.method(AiSearchService.prototype, "professionalIntent", async () => ({
    kind: "services", terms: ["consultation"]
  }));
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
    assert.equal(response.status, status, JSON.stringify(json));
    return json.data ?? json.error;
  }

  const manage = "/professionals/manage";
  const options = await request("/professionals/professions");
  assert.ok(options.includes("Doctor"));
  const body = {
    name: "Amani Practice", profession: "doctor", location: "Ntinda, Kampala",
    bio: "We provide general medical care.", photo: "https://example.test/profile.webp",
    phone: "+256 700 000 001", showGallery: true, gallery: ["https://example.test/gallery.webp"]
  };
  await request(manage, { user: unapproved, body, status: 403 });
  await request(manage, { user: owner, body: { ...body, photo: undefined }, status: 400 });
  await request(manage, { user: owner, body: { ...body, bio: "" }, status: 400 });
  await request(manage, { user: owner, body: { ...body, bio: "We provide medical care. Call +256 700 000 001." }, status: 422 });
  const profile = await request(manage, { user: owner, body, status: 201 });
  const edit = `${manage}/${profile.id}`;
  const view = `/professionals/profiles/${profile.id}`;
  const contact = view + "/contact";
  assert.equal(profile.profession, "Doctor");
  await request(edit, { user: other, body, status: 404, method: "PUT" });
  assert.deepEqual(await request(manage, { user: other }), []);
  const custom = await request(manage, {
    user: owner, body: { ...body, name: "Nalu Studio", profession: "Barkcloth restorer" }, status: 201
  });
  assert.equal(custom.profession, "Barkcloth restorer");

  const serviceInput = { name: "General consultation", priceUgx: 50000, photos: ["https://example.test/service.webp"] };
  await request(edit + "/services", { user: owner, body: { ...serviceInput, photos: [] }, status: 400 });
  await request(edit + "/services", { user: other, body: serviceInput, status: 404 });
  const offer = await request(edit + "/services", { user: owner, body: serviceInput, status: 201 });
  await request(`${manage}/${custom.id}/services/${offer.id}`, {
    user: owner, body: serviceInput, status: 404, method: "PUT"
  });

  const categories = await request("/professionals/search?q=doctors");
  assert.equal(categories.categories[0].name, "Doctor");
  assert.equal(categories.professionals[0].id, profile.id);
  assert.equal(categories.professionals[0].phone, undefined);
  assert.equal((await request("/professionals/search?q=Amani")).professionals[0].id, profile.id);
  await request(`${manage}/${custom.id}/services`, {
    user: owner, body: { ...serviceInput, name: "Studio consultation" }, status: 201
  });
  for (const q of ["am sick", "I’m feeling unwell", "I feel ill"]) {
    const medical = await request(`/professionals/search?q=${encodeURIComponent(q)}&enhance=true`);
    assert.equal(medical.order[0], "categories");
    assert.deepEqual(medical.categories.map(({ name }) => name), ["Doctor"]);
    assert.deepEqual(medical.professionals.map(({ id }) => id), [profile.id]);
    assert.deepEqual(medical.services.map(({ id }) => id), [offer.id]);
  }
  assert.equal(intent.mock.callCount(), 0);
  assert.deepEqual((await request("/professionals/search?q=am%20sick%20of%20my%20phone")).categories, []);

  const fromAi = await request("/professionals/search?q=I%20need%20help&enhance=true");
  assert.equal(intent.mock.callCount(), 1);
  assert.equal(fromAi.order[0], "services");
  assert.equal(fromAi.services[0].id, offer.id);
  assert.equal(fromAi.services[0].profile.phone, undefined);
  assert.equal((await request("/professionals/directory?profession=doctor")).items[0].id, profile.id);

  const doctorDirectory = "/professionals/directory?profession=doctor&seed=31";
  await prisma.professionalProfile.createMany({
    data: Array.from({ length: 24 }, (_, index) => ({
      providerId: profile.providerId,
      name: `Test clinic ${index}`,
      profession: "Doctor",
      professionKey: "doctor",
      location: "Kampala",
      bio: body.bio,
      phone: body.phone,
      photo: body.photo
    }))
  });
  const first = await request(doctorDirectory);
  assert.equal(first.items.length, 24);
  assert.equal(first.more, true);
  assert.deepEqual(await request(doctorDirectory), first);

  const second = await request(doctorDirectory + "&page=2");
  assert.equal(second.items.length, 1);
  assert.equal(second.more, false);
  const ids = [...first.items, ...second.items].map(({ id }) => id);
  assert.equal(new Set(ids).size, 25);

  const rotated = await request(doctorDirectory + "&rotation=1");
  const rotatedEnd = await request(doctorDirectory + "&rotation=1&page=2");
  assert.deepEqual(
    [...rotated.items, ...rotatedEnd.items].map(({ id }) => id),
    [...ids.slice(1), ids[0]]
  );
  const reshuffled = await request(doctorDirectory.replace("seed=31", "seed=81"));
  assert.notDeepEqual(reshuffled.items.map(({ id }) => id), first.items.map(({ id }) => id));
  await request("/professionals/directory?profession=doctor&rotation=1", { status: 400 });

  const preview = await request(view);
  assert.equal(preview.phone, undefined);
  assert.deepEqual(preview.gallery, body.gallery);
  assert.equal(preview.services[0].priceUgx, 50000);
  await request(contact, { status: 401 });
  assert.deepEqual(await request(contact, { user: guest }), { balance: 20, cost: 1 });
  await request(contact, { user: guest, body: { expectedCost: 0 }, status: 409 });
  assert.deepEqual(await request(contact, { user: owner, body: { expectedCost: 0 } }), { phone: body.phone, spent: 0 });
  const reveals = await Promise.all([0, 1].map(() => request(contact, { user: guest, body: { expectedCost: 1 } })));
  assert.deepEqual(reveals.map((result) => result.spent).sort(), [0, 1]);
  assert.ok(reveals.every((result) => result.phone === body.phone));
  assert.equal((await request("/payments/coins", { user: guest })).balance, 19);
  await prisma.coinWallet.create({ data: { userId: empty.id, balance: 0 } });
  assert.equal((await request(contact, {
    user: empty, body: { expectedCost: 1 }, status: 409
  })).code, "INSUFFICIENT_COINS");
  assert.equal(await prisma.professionalContact.count(), 1);

  await request(edit, { user: owner, body: { ...body, showGallery: false }, method: "PUT" });
  assert.deepEqual((await request(view)).gallery, []);
  await request(edit + "/services/" + offer.id, {
    user: owner, body: { ...serviceInput, active: false }, method: "PUT"
  });
  assert.deepEqual((await request(view)).services, []);
  await request(edit, { user: owner, body: { ...body, active: false }, method: "PUT" });
  await request(view, { status: 404 });
  await request(contact, { user: guest, body: { expectedCost: 0 }, status: 404 });
});
