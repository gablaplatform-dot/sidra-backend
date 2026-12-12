import { Router } from "express";
import Joi from "joi";
import { Roles } from "../constants/enums.js";
import { professions } from "../domain/professions.js";
import { requireAuth } from "../middlewares/auth.middleware.js";
import { validate } from "../middlewares/validate.middleware.js";
import { ProfessionalService } from "../services/professional.service.js";
import { httpUrl } from "../utils/validators.js";

const id = Joi.string().trim().min(1).max(64).required();
const text = (max) => Joi.string().trim().max(max);
const photos = Joi.array().items(httpUrl()).unique().max(12);
const profile = Joi.object({
  name: text(100).min(2).required(),
  profession: text(80).min(2).pattern(/^[\p{L}][\p{L}\p{N}\s. &'’()/+-]*$/u).required(),
  location: text(120).min(2).required(),
  bio: text(2500).min(10).required(),
  photo: httpUrl().required(),
  phone: text(24).pattern(/^\+?[0-9][0-9 ()-]{6,22}[0-9]$/).required(),
  showGallery: Joi.boolean().default(false),
  gallery: photos.default([]),
  active: Joi.boolean().default(true)
});
const offer = Joi.object({
  name: text(100).min(2).required(),
  priceUgx: Joi.number().integer().min(0).max(100_000_000).required(),
  description: text(1500).allow("").default(""),
  photos: photos.min(1).required(),
  active: Joi.boolean().default(true)
});
const send = (fn, status = 200) => async (req, res, next) => {
  try {
    res.set("Cache-Control", "private, no-store");
    res.status(status).json({ data: await fn(req) });
  } catch (error) {
    next(error);
  }
};

export function buildProfessionalRoutes({ aiSearchService } = {}) {
  const router = Router();
  const service = new ProfessionalService({ aiSearchService });
  const signedIn = requireAuth(Object.values(Roles));
  const provider = requireAuth([Roles.PROVIDER]);
  const profileId = validate(Joi.object({ id }), "params");

  router.get("/professions", send(() => professions));
  router.get("/search",
    validate(Joi.object({ q: text(120).allow("").default(""), enhance: Joi.boolean().default(false) }), "query"),
    send((req) => service.search(req.query.q, req.query.enhance)));
  router.get("/directory",
    validate(Joi.object({
      profession: text(80).min(2).required(),
      page: Joi.number().integer().min(1).max(1000).default(1),
      seed: Joi.number().integer().min(0).max(0x7fffffff),
      rotation: Joi.number().integer().min(0).max(0x7fffffff)
    }).with("rotation", "seed"), "query"),
    send((req) => service.directory(req.query.profession, req.query.page, req.query.seed, req.query.rotation)));
  router.get("/profiles/:id", profileId, send((req) => service.profile(req.params.id)));
  router.get("/profiles/:id/contact", signedIn, profileId,
    send((req) => service.contactQuote(req.params.id, req.user.id)));
  router.post("/profiles/:id/contact", signedIn, profileId,
    validate(Joi.object({ expectedCost: Joi.number().integer().valid(0, 1).required() })),
    send((req) => service.contact(req.params.id, req.user.id, req.body.expectedCost)));

  router.get("/manage", provider, send((req) => service.managed(req.user.id)));
  router.post("/manage", provider, validate(profile), send((req) => service.saveProfile(req.user.id, null, req.body), 201));
  router.put("/manage/:id", provider, profileId, validate(profile),
    send((req) => service.saveProfile(req.user.id, req.params.id, req.body)));
  router.post("/manage/:id/services", provider, profileId, validate(offer),
    send((req) => service.saveOffer(req.user.id, req.params.id, null, req.body), 201));
  router.put("/manage/:id/services/:offerId", provider, validate(Joi.object({ id, offerId: id }), "params"), validate(offer),
    send((req) => service.saveOffer(req.user.id, req.params.id, req.params.offerId, req.body)));
  return router;
}
