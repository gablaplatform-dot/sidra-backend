import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

test("education supports provider publishing, course search and private coin unlocks", async (t) => {
  const directory = await mkdtemp(join(tmpdir(), "gabla-education-"));
  process.env.DATABASE_URL = "file:" + join(directory, "test.db");
  process.env.JWT_SECRET = "isolated-education-tests";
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

  const manage = "/education/manage";
  const browse = "/education/institutions";
  const { id: institutionId } = await request(manage, {
    user: owner, status: 201, body: {
      name: "Sunrise Training College", type: "college", address: "Ntinda, Kampala",
      info: "Practical vocational courses and apprenticeship preparation.",
      photos: ["https://example.test/campus.webp"], contactEmail: "college@example.test",
      lat: 0.35, lng: 32.61
    }
  });
  const institution = { name: "Garden School", type: "school", address: "Makindye, Kampala", info: "Primary school." };
  await request(manage, { user: unapproved, body: institution, status: 403 });
  await request(manage, { user: owner, body: { ...institution, lat: 0.2 }, status: 400 });
  const { id: noContactId } = await request(manage, { user: owner, body: institution, status: 201 });
  const site = browse + "/" + institutionId;
  const edit = manage + "/" + institutionId;
  const course = {
    name: "Solar panel installation", description: "Fit photovoltaic panels and check battery storage.",
    costUgx: 250000
  };
  await request(edit + "/courses", { user: other, body: course, status: 404 });
  const { id: courseId } = await request(edit + "/courses", { user: owner, body: course, status: 201 });
  await request(edit + "/courses", { user: owner, body: {
    name: "Draft course", description: "An unpublished course.", costUgx: 0, active: false
  }, status: 201 });
  await request(edit + "/courses/" + courseId, { user: other, method: "PUT", body: course, status: 404 });
  await request(edit, { user: other, status: 404 });
  assert.equal((await request(edit, { user: owner })).courses.length, 2);

  const search = (params) => request(browse + "?" + new URLSearchParams(params));
  const results = await search({ q: "solar installation", type: "college", location: "ntinda", maxCost: 250000 });
  assert.equal(results.total, 1);
  assert.equal(results.items[0].id, institutionId);
  assert.equal(results.items[0].courseCount, 1);
  assert.equal(results.items[0].fromUgx, 250000);
  assert.equal((await search({ q: "battery storage" })).total, 1);
  assert.equal((await search({ q: "sunrise", maxCost: 100000 })).total, 0);
  assert.equal((await search({ q: "draft" })).total, 0);
  assert.equal((await search({ type: "school" })).items[0].id, noContactId);

  const detail = await request(site);
  assert.equal(detail.hasContact, true);
  assert.equal(detail.courses[0].duration, null);
  assert.equal(detail.courses.length, 1);
  assert.equal(detail.photos.length, 1);
  assert.ok(!("contactPhone" in detail) && !("contactEmail" in detail));
  assert.equal((await request(browse + "/" + noContactId + "/contact", {
    user: guest, body: { expectedCost: 1 }, status: 404
  })).code, "EDUCATION_CONTACT_UNAVAILABLE");

  const contact = site + "/contact";
  await request(contact, { status: 401 });
  await request(contact, { body: { expectedCost: 1 }, status: 401 });
  const quote = await request(contact, { user: guest });
  assert.equal(quote.cost, 1);
  await request(contact, { user: guest, body: { expectedCost: 0 }, status: 409 });
  const reveal = () => request(contact, { user: guest, body: { expectedCost: 1 } });
  const replies = await Promise.all([reveal(), reveal()]);
  assert.deepEqual(replies.map(({ spent }) => spent).sort(), [0, 1]);
  assert.ok(replies.every(({ email, phone }) => email === "college@example.test" && phone === null));
  assert.deepEqual(await request(contact, { user: guest }), { cost: 0, balance: quote.balance - 1 });
  assert.equal((await request(contact, { user: owner, body: { expectedCost: 0 } })).spent, 0);
  await request(contact, { user: empty });
  await prisma.coinWallet.update({ where: { userId: empty.id }, data: { balance: 0 } });
  assert.equal((await request(contact, { user: empty, body: { expectedCost: 1 }, status: 409 })).code, "INSUFFICIENT_COINS");

  await request(edit + "/courses/" + courseId, {
    user: owner, method: "PUT", body: { ...course, duration: "12 weeks" }
  });
  assert.equal((await request(site)).courses[0].duration, "12 weeks");
  await request(edit, {
    user: owner, method: "PUT", body: { ...institution, active: false }
  });
  await request(site, { status: 404 });
  await request(contact, { user: guest, body: { expectedCost: 0 }, status: 404 });
});
