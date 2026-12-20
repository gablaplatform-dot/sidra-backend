import { PromotionType } from "../constants/enums.js";

export const publicVideoConditions = (now = new Date()) => [
  { type: PromotionType.PROVIDER_AD },
  { isActive: true },
  { videoUrl: { not: null } },
  // The provider-ad workflow intentionally publishes pending review ads. Removed
  // ads and ads attached to unavailable providers must not be served via detail/share.
  { moderationStatus: { in: ["approved", "pending"] } },
  { OR: [{ providerId: null }, { provider: { isApproved: true, moderationStatus: "approved", user: { isActive: true } } }] },
  { OR: [{ startsAt: null }, { startsAt: { lte: now } }] },
  { OR: [{ endsAt: null }, { endsAt: { gte: now } }] }
];

export const publicVideoShareUrl = (id) => `https://gogabla.com/share/video/${encodeURIComponent(id)}`;
