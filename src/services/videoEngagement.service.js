import { prisma } from "../config/db.js";
import { publicVideoConditions } from "../domain/publicVideo.js";
import { AppError } from "../utils/AppError.js";
import { scanText } from "./ai/contactGuard.service.js";

const unavailable = () => new AppError({ message: "This video is no longer available.", statusCode: 404, code: "VIDEO_UNAVAILABLE" });
const missingComment = () => new AppError({ message: "This comment is no longer available.", statusCode: 404, code: "VIDEO_COMMENT_UNAVAILABLE" });

const activeAuthor = { user: { isActive: true } };
export function videoEngagementInclude(viewerId) {
  return {
    provider: { select: { businessName: true, media: true, categoryId: true } },
    _count: { select: { videoLikes: { where: activeAuthor }, videoComments: { where: activeAuthor } } },
    ...(viewerId ? { videoLikes: { where: { userId: viewerId, ...activeAuthor }, select: { userId: true } } } : {})
  };
}

// User.name may be supplied by an identity provider. Show only a conservative
// first-name token, never an email, phone number, profile/contact or user ID.
const publicName = (value) => {
  const first = String(value ?? "").trim().split(/\s+/)[0];
  return /^[\p{L}\p{M}'’-]{1,40}$/u.test(first) ? first : "Gabla member";
};
const commentSelect = { id: true, userId: true, body: true, createdAt: true, user: { select: { name: true } } };
const publicComment = (row, viewerId, providerUserId) => ({
  id: row.id,
  body: row.body,
  authorName: publicName(row.user?.name),
  createdAt: row.createdAt,
  canDelete: Boolean(viewerId && (row.userId === viewerId || providerUserId === viewerId))
});

export class VideoEngagementService {
  constructor(db = prisma) {
    this.db = db;
  }

  async getPublicVideo(id, viewerId) {
    const row = await this.db.promotion.findFirst({ where: { id, AND: publicVideoConditions() }, include: videoEngagementInclude(viewerId) });
    if (!row) throw unavailable();
    return row;
  }

  async requireVideo(db, id) {
    const row = await db.promotion.findFirst({ where: { id, AND: publicVideoConditions() }, select: { provider: { select: { userId: true } } } });
    if (!row) throw unavailable();
    return row;
  }

  async setLike({ id, userId, liked }) {
    return this.db.$transaction(async (tx) => {
      await this.requireVideo(tx, id);
      if (liked) {
        await tx.promotionVideoLike.upsert({
          where: { promotionId_userId: { promotionId: id, userId } },
          create: { promotionId: id, userId },
          update: { userId }
        });
      } else {
        await tx.promotionVideoLike.deleteMany({ where: { promotionId: id, userId } });
      }
      const likeCount = await tx.promotionVideoLike.count({ where: { promotionId: id, ...activeAuthor } });
      return { likedByMe: liked, likeCount };
    });
  }

  async listComments({ id, viewerId, page = 1, limit = 20 }) {
    return this.db.$transaction(async (tx) => {
      const video = await this.requireVideo(tx, id);
      const where = { promotionId: id, ...activeAuthor };
      const rows = await tx.promotionVideoComment.findMany({
        where, select: commentSelect, orderBy: [{ createdAt: "desc" }, { id: "desc" }],
        skip: (page - 1) * limit, take: limit
      });
      const total = await tx.promotionVideoComment.count({ where });
      return { items: rows.map((row) => publicComment(row, viewerId, video.provider?.userId)), page, limit, total };
    });
  }

  async addComment({ id, userId, body }) {
    if (typeof body !== "string") throw new AppError({ message: "Enter a comment.", statusCode: 400, code: "COMMENT_INVALID" });
    const message = body.normalize("NFC").trim();
    if ([...message].length > 500 || !message.replace(/[\p{Cf}\s]/gu, "") || /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/u.test(message)) {
      throw new AppError({ message: "Enter a comment between 1 and 500 characters.", statusCode: 400, code: "COMMENT_INVALID" });
    }
    // This is public text on a provider ad. Apply the same lightweight contact
    // screen as provider listings (without an external AI call per comment).
    if (scanText(message.replace(/\p{Cf}/gu, "")).length) {
      throw new AppError({ message: "Keep phone numbers, contact details and links out of public comments.", statusCode: 400, code: "COMMENT_CONTACT_DETAILS" });
    }
    return this.db.$transaction(async (tx) => {
      const video = await this.requireVideo(tx, id);
      const row = await tx.promotionVideoComment.create({ data: { promotionId: id, userId, body: message }, select: commentSelect });
      return publicComment(row, userId, video.provider?.userId);
    });
  }

  async deleteComment({ id, userId, commentId, platformModerator = false }) {
    return this.db.$transaction(async (tx) => {
      // Moderator removal still works if an ad has since been hidden. Public
      // callers get the same not-found response for a missing or foreign comment.
      const video = platformModerator ? null : await this.requireVideo(tx, id);
      const canModerate = platformModerator || video?.provider?.userId === userId;
      const removed = await tx.promotionVideoComment.deleteMany({
        where: { id: commentId, promotionId: id, ...(canModerate ? {} : { userId }) }
      });
      if (!removed.count) throw missingComment();
      return { deleted: true };
    });
  }
}
