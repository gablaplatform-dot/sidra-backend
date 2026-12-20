import { after, before, test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { spawnSync } from "node:child_process";
import express from "express";

const folder = mkdtempSync(join(tmpdir(), "gabla-video-test-"));
process.env.DATABASE_URL = `file:${join(folder, "video.db")}`;
process.env.JWT_SECRET = "local-synthetic-video-engagement-fixture";
process.env.JWT_ISSUER = "video-engagement-test";

const { prisma } = await import("../src/config/db.js");
const { signAccessToken } = await import("../src/utils/jwt.js");
const { buildPromotionRoutes } = await import("../src/routes/promotion.routes.js");
const { PromotionService } = await import("../src/services/promotion.service.js");
const { PromotionController } = await import("../src/controllers/promotion.controller.js");
const { buildShareRoutes } = await import("../src/sharing/sharePreview.js");
const { errorMiddleware } = await import("../src/middlewares/error.middleware.js");

let server;
let base;
const tokenFor = (sub, role = "user") => signAccessToken({
  payload: { sub, role }, secret: process.env.JWT_SECRET, issuer: process.env.JWT_ISSUER, ttlSeconds: 120
});
const api = (path, { method = "GET", actor, role, json } = {}) => fetch(`${base}/promotions/ads/videos${path}`, {
  method,
  headers: {
    ...(actor ? { Authorization: `Bearer ${tokenFor(actor, role)}` } : {}),
    ...(json !== undefined ? { "content-type": "application/json" } : {})
  },
  ...(json !== undefined ? { body: JSON.stringify(json) } : {})
});

before(async () => {
  const setup = spawnSync(process.execPath, ["scripts/sqlite-push.js"], {
    env: process.env, encoding: "utf8"
  });
  assert.equal(setup.status, 0, setup.stderr || setup.stdout);
  await prisma.user.createMany({ data: [
    { id: "writer", role: "user", name: "Amina M.", email: "writer-hidden@example.test", phone: "0700000001" },
    { id: "other", role: "user", name: "fallback@example.test" },
    { id: "inactive", role: "user", name: "Inactive", isActive: false },
    { id: "publisher", role: "provider", name: "Publisher" },
    { id: "hiddenOwner", role: "provider", name: "Hidden", isActive: false },
    { id: "spammer", role: "user", name: "Spammer" }
  ] });
  await prisma.provider.createMany({ data: [
    { id: "public-provider", userId: "publisher", businessName: "Local shop", isApproved: true, moderationStatus: "approved" },
    { id: "hidden-provider", userId: "hiddenOwner", businessName: "Hidden shop", isApproved: true, moderationStatus: "approved" }
  ] });
  await prisma.adminRole.create({ data: { id: "mod-role", key: "video-moderator", name: "Video moderator", permissions: ["promotions"] } });
  await prisma.user.create({ data: { id: "mod", role: "admin", name: "Fixture moderator", adminRoleId: "mod-role" } });
  const clip = { type: "provider_ad", videoUrl: "https://media.example.test/video.mp4", imageUrl: "https://media.example.test/poster.jpg" };
  await prisma.promotion.createMany({ data: [
    { ...clip, id: "clip", title: "Local clip & friends", providerId: "public-provider", metadata: { private: "UNEXPOSED_METADATA" } },
    { ...clip, id: "another", title: "Another clip", providerId: "public-provider", moderationStatus: "pending" },
    { ...clip, id: "hidden", title: "HIDDEN_VIDEO", isActive: false },
    { ...clip, id: "expired", title: "EXPIRED_VIDEO", endsAt: new Date("2000-01-01") },
    { ...clip, id: "future", title: "FUTURE_VIDEO", startsAt: new Date("2090-01-01") },
    { ...clip, id: "rejected", title: "REJECTED_VIDEO", moderationStatus: "rejected" },
    { ...clip, id: "hidden-owner", title: "HIDDEN_OWNER_VIDEO", providerId: "hidden-provider" },
    { ...clip, id: "banner", title: "This is not a video ad", type: "banner" },
    { ...clip, id: "static", title: "This has no video", videoUrl: null }
  ] });
  const app = express();
  app.use(express.json());
  app.use("/promotions", buildPromotionRoutes({ promotionController: new PromotionController({ promotionService: new PromotionService() }) }));
  app.use(buildShareRoutes({ db: prisma }));
  app.use(errorMiddleware);
  server = await new Promise((resolve) => {
    const instance = app.listen(0, "127.0.0.1", () => resolve(instance));
  });
  base = `http://127.0.0.1:${server.address().port}`;
});
after(async () => {
  if (server) await new Promise((resolve) => server.close(resolve));
  await prisma.$disconnect();
  rmSync(folder, { recursive: true, force: true });
});

test("public list, detail, comments and link share one visibility policy", async () => {
  const result = await api("");
  assert.equal(result.status, 200);
  assert.match(result.headers.get("cache-control"), /no-store/);
  const { data } = await result.json();
  assert.deepEqual(data.items.map((row) => row.id).sort(), ["another", "clip"]);
  const clip = data.items.find((row) => row.id === "clip");
  assert.deepEqual([clip.likeCount, clip.commentCount, clip.likedByMe], [0, 0, false]);
  assert.equal(clip.shareUrl, "https://gogabla.com/share/video/clip");
  assert(!JSON.stringify(clip).includes("UNEXPOSED_METADATA"));
  assert.equal((await api("/clip")).status, 200);
  const share = await fetch(base + "/share/video/clip");
  assert.equal(share.status, 200);
  const html = await share.text();
  assert.match(html, /<video controls playsinline/);
  assert.match(html, /gabla:\/\/\/share\/video\/clip/);
  assert.match(html, /Local clip &amp; friends/);
  assert.match(share.headers.get("content-security-policy"), /media-src https:/);
  for (const id of ["hidden", "expired", "future", "rejected", "hidden-owner", "banner", "static"]) {
    assert.equal((await api(`/${id}`)).status, 404);
    assert.equal((await api(`/${id}/comments`)).status, 404);
    assert.equal((await api(`/${id}/like`, { actor: "writer", method: "PUT", json: { liked: true } })).status, 404);
    assert.equal((await fetch(`${base}/share/video/${id}`)).status, 404);
  }
});

test("heart state is per-account and repeated likes and unlikes are idempotent", async () => {
  const like = (actor, liked) => api("/clip/like", { actor, method: "PUT", json: { liked } });
  assert.equal((await like(undefined, true)).status, 401);
  assert.equal((await like("inactive", true)).status, 403);
  for (let iteration = 0; iteration < 2; iteration++) {
    const response = await like("writer", true);
    assert.equal(response.status, 200);
    assert.deepEqual((await response.json()).data, { likedByMe: true, likeCount: 1 });
  }
  const simultaneous = await Promise.all(Array.from({ length: 4 }, () => like("writer", true)));
  assert(simultaneous.every((response) => response.status === 200));
  assert.equal(await prisma.promotionVideoLike.count({ where: { promotionId: "clip" } }), 1);
  const mine = (await (await api("/clip", { actor: "writer" })).json()).data;
  const others = (await (await api("/clip", { actor: "other" })).json()).data;
  assert.deepEqual([mine.likedByMe, others.likedByMe, others.likeCount], [true, false, 1]);
  for (let iteration = 0; iteration < 2; iteration++) {
    const response = await like("writer", false);
    assert.deepEqual((await response.json()).data, { likedByMe: false, likeCount: 0 });
  }
});

test("comments are real, paginated, private by default and removable by author or video owner", async () => {
  const add = (actor, body) => api("/clip/comments", { method: "POST", actor, json: { body } });
  assert.equal((await add(undefined, "Nice!")).status, 401);
  for (const body of [" \u200d ", "x".repeat(501), "Call me on 0700 123456", "https://example.test"]) {
    assert.equal((await add("writer", body)).status, 400, body);
  }
  const first = await add("writer", "Nice clip!");
  assert.equal(first.status, 201);
  const { data: comment } = await first.json();
  assert.equal(comment.authorName, "Amina");
  assert.equal(comment.canDelete, true);
  assert.deepEqual(Object.keys(comment).sort(), ["authorName", "body", "canDelete", "createdAt", "id"]);
  const second = (await (await add("other", "This looks good.")).json()).data;
  assert.equal(second.authorName, "Gabla member");
  const page = (await (await api("/clip/comments?page=2&limit=1")).json()).data;
  assert.equal(page.total, 2);
  assert.equal(page.items[0].id, comment.id);
  assert.equal(page.items[0].canDelete, false);
  assert.equal((await (await api("/clip")).json()).data.commentCount, 2);
  assert.equal((await api(`/clip/comments/${comment.id}`, { method: "DELETE", actor: "other" })).status, 404);
  assert.equal((await api(`/another/comments/${comment.id}`, { method: "DELETE", actor: "writer" })).status, 404);
  const ownerView = (await (await api("/clip/comments", { actor: "publisher", role: "provider" })).json()).data;
  assert(ownerView.items.every((entry) => entry.canDelete));
  assert.equal((await api(`/clip/comments/${second.id}`, { method: "DELETE", actor: "publisher", role: "provider" })).status, 200);
  assert.equal((await api(`/clip/comments/${comment.id}`, { method: "DELETE", actor: "writer" })).status, 200);
  assert.equal((await (await api("/clip")).json()).data.commentCount, 0);
});


test("posting is throttled and platform moderation still works after a video goes dark", async () => {
  let first;
  for (let i = 0; i < 8; i++) {
    const response = await api("/another/comments", { method: "POST", actor: "spammer", json: { body: "Great work." } });
    assert.equal(response.status, 201);
    if (i === 0) first = (await response.json()).data.id;
  }
  assert.equal((await api("/another/comments", { method: "POST", actor: "spammer", json: { body: "Great work." } })).status, 429);
  await prisma.promotion.update({ where: { id: "another" }, data: { isActive: false } });
  const modPath = base + `/promotions/admin/ads/videos/another/comments/${first}`;
  const remove = (actor, role) => fetch(modPath, { method: "DELETE", headers: { Authorization: `Bearer ${tokenFor(actor, role)}` } });
  assert.equal((await remove("writer", "user")).status, 403);
  assert.equal((await remove("mod", "admin")).status, 200);
  assert.equal(await prisma.promotionVideoComment.count({ where: { id: first } }), 0);
});
