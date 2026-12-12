import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

test("guest house requests share the coin wallet and reserve each room without overlap", async () => {
  const directory = await mkdtemp(join(tmpdir(), "gabla-guest-houses-"));
  const database = process.env.DATABASE_URL;
  const secret = process.env.JWT_SECRET;
  process.env.DATABASE_URL = "file:" + join(directory, "test.db");
  process.env.JWT_SECRET = "isolated-guest-house-tests";
  const { prisma } = await import("../src/config/db.js");
  let server;
  try {
    execFileSync(process.execPath, [fileURLToPath(new URL("../scripts/sqlite-push.js", import.meta.url))]);
    const { buildApp } = await import("../src/app.js");
    const { env } = await import("../src/config/env.js");
    const { signAccessToken } = await import("../src/utils/jwt.js");
    const users = await Promise.all(["Host", "Guest", "Other guest", "Other host"].map((name) => prisma.user.create({
      data: { name, role: name.toLowerCase().includes("host") ? "provider" : "user" }
    })));
    const [host, guest, other, otherHost] = users;
    for (const account of [host, otherHost]) {
      await prisma.provider.create({
        data: { userId: account.id, businessName: account.name, isApproved: true, moderationStatus: "approved" }
      });
    }
    const tokens = new Map(users.map((user) => [user.id, signAccessToken({
      payload: { sub: user.id, role: user.role }, secret: env.jwtSecret, issuer: env.jwtIssuer, ttlSeconds: 300
    })]));
    server = buildApp().listen(0, "127.0.0.1");
    await once(server, "listening");
    const base = `http://127.0.0.1:${server.address().port}/api/v1`;

    async function request(path, user, body, status = 200, method = body === undefined ? "GET" : "POST") {
      const response = await fetch(base + path, {
        method, headers: {
          ...(user ? { Authorization: `Bearer ${tokens.get(user.id)}` } : {}),
          ...(body === undefined ? {} : { "Content-Type": "application/json" })
        },
        ...(body === undefined ? {} : { body: JSON.stringify(body) })
      });
      const value = await response.json();
      if (status !== null) assert.equal(response.status, status, JSON.stringify(value));
      return value.data ?? value.error;
    }

    const address = "Ntinda, Kampala";
    const siteInput = { name: "Garden Court Guest House", address, lat: 0.3531, lng: 32.6112, rules: "Quiet after 10 pm" };
    const site = await request("/guest-houses/host/sites", host, siteInput, 201);
    assert.equal((await request("/guest-houses/sites")).total, 0);
    await request(`/guest-houses/host/sites/${site.id}`, otherHost, siteInput, 404, "PUT");

    const now = new Date();
    const start = new Date(now.getTime() + 3 * 86_400_000);
    const end = new Date(+start + 3 * 3_600_000);
    const until = new Date(+start + 5 * 86_400_000);
    const roomInput = {
      name: "Garden double", roomType: "Double", capacity: 2, amenities: ["Wi-Fi"],
      photos: ["https://example.test/room.jpg"], hourlyRate: 10000, dailyRate: 90000,
      availableFrom: now.toISOString(), availableUntil: until.toISOString()
    };
    const one = await request(`/guest-houses/host/sites/${site.id}/rooms`, host, roomInput, 201);
    const two = await request(`/guest-houses/host/sites/${site.id}/rooms`, host, { ...roomInput, name: "Courtyard twin", roomType: "Twin" }, 201);
    assert.equal((await request("/guest-houses/host/sites", host))[0].rooms.length, 2);

    const results = await request("/guest-houses/sites?q=Ntinda&lat=0.35&lng=32.61");
    assert.equal(results.total, 1);
    assert.equal(results.items[0].hourlyFrom, 10000);
    assert.equal(results.items[0].dailyFrom, 90000);
    const endpoint = `/guest-houses/sites/${site.id}`;
    const locked = await request(endpoint, guest);
    assert.equal(locked.cost, 1);
    assert.equal(locked.site.rooms, undefined);
    const body = {
      roomIds: [one.id, two.id], startsAt: start.toISOString(), endsAt: end.toISOString(),
      guests: 3, unit: "hour", note: "Late arrival", requestId: randomUUID(), expectedTotalUgx: 60000, expectedRules: siteInput.rules
    };
    assert.equal((await request(endpoint + "/bookings", guest, body, 403)).code, "GUEST_HOUSE_PREVIEW_REQUIRED");
    assert.deepEqual(await request(endpoint + "/open", guest, { expectedCost: 1 }), { spent: 1 });
    assert.deepEqual(await request(endpoint + "/open", guest, { expectedCost: 1 }), { spent: 0 });
    assert.equal((await request("/payments/coins", guest)).balance, 19);
    const opened = await request(endpoint, guest);
    assert.equal(opened.site.rules, siteInput.rules);
    assert.deepEqual(opened.site.rooms[0].amenities, ["Wi-Fi"]);
    assert.equal(opened.site.rooms[0].photos[0], roomInput.photos[0]);
    await request(endpoint + "/open", other, { expectedCost: 1 });

    assert.equal((await request(endpoint + "/bookings", guest, { ...body, guests: 6 }, 400)).code, "STAY_CAPACITY");
    assert.equal((await request(endpoint + "/bookings", guest, { ...body, expectedTotalUgx: 50000 }, 409)).code, "STAY_RATE_CHANGED");
    assert.equal((await request(endpoint + "/bookings", guest, { ...body, expectedRules: "Old rules" }, 409)).code, "STAY_RULES_CHANGED");
    const first = await request(endpoint + "/bookings", guest, body, 201);
    assert.equal((await request(endpoint + "/bookings", guest, body, 201)).id, first.id);
    assert.equal(first.totalUgx, 60000);
    assert.equal(first.rules, siteInput.rules);
    const second = await request(endpoint + "/bookings", other, { ...body, requestId: randomUUID() }, 201);
    const decision = (id) => `/guest-houses/host/bookings/${id}/decision`;
    await request(decision(first.id), otherHost, { action: "approve" }, 404);
    const decisions = await Promise.all([first, second].map(({ id }) => request(decision(id), host, { action: "approve" }, null)));
    assert.deepEqual(decisions.map((result) => result.status ?? result.code).sort(), ["ROOMS_UNAVAILABLE", "confirmed"]);
    const confirmed = decisions.find((result) => result.status === "confirmed");
    const available = await request(endpoint, guest);
    for (const room of available.site.rooms) assert.deepEqual(room.booked, [{ startsAt: start.toISOString(), endsAt: end.toISOString() }]);

    const adjacent = await request(endpoint + "/bookings", guest, {
      ...body, startsAt: end.toISOString(), endsAt: new Date(+end + 24 * 3_600_000).toISOString(),
      requestId: randomUUID(), unit: "day", expectedTotalUgx: 180000
    }, 201);
    assert.equal((await request(decision(adjacent.id), host, { action: "approve" })).status, "confirmed");
    const winner = confirmed.id === first.id ? guest : other;
    assert.equal((await request(`/guest-houses/bookings/${confirmed.id}/cancel`, winner, {}, 200)).status, "cancelled");
    assert.equal((await request(decision(confirmed.id === first.id ? second.id : first.id), host, { action: "approve" })).status, "confirmed");
    const hostBookings = await request("/guest-houses/host/bookings", host);
    assert.equal(hostBookings.total, 3);
    assert.ok(hostBookings.items.some((booking) => booking.guestName === guest.name));
  } finally {
    if (server) await new Promise((resolve) => server.close(resolve));
    await prisma.$disconnect();
    await rm(directory, { recursive: true });
    if (database === undefined) delete process.env.DATABASE_URL; else process.env.DATABASE_URL = database;
    if (secret === undefined) delete process.env.JWT_SECRET; else process.env.JWT_SECRET = secret;
  }
});
