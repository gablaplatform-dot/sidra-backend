import { Router } from "express";
import Joi from "joi";
import { Roles } from "../constants/enums.js";
import { requireAuth } from "../middlewares/auth.middleware.js";
import { validate } from "../middlewares/validate.middleware.js";
import { EducationService } from "../services/education.service.js";
import { httpUrl } from "../utils/validators.js";

const text = (max) => Joi.string().trim().max(max);
const id = text(64).required();
const type = Joi.string().valid("school", "college", "university", "training", "other");
const ugx = Joi.number().integer().min(0).max(1_000_000_000);
const active = Joi.boolean().default(true);
const institution = Joi.object({
  name: text(120).min(2).required(),
  type: type.required(),
  address: text(240).min(2).required(),
  lat: Joi.number().min(-90).max(90).allow(null),
  lng: Joi.number().min(-180).max(180).allow(null),
  info: text(3000).min(5).required(),
  photos: Joi.array().items(httpUrl()).unique().max(12).default([]),
  contactPhone: text(24).pattern(/^\+?[0-9][0-9 ().-]{6,21}[0-9]$/).allow(null).default(null),
  contactEmail: text(254).email({ tlds: { allow: false } }).allow(null).default(null),
  active
}).and("lat", "lng").custom((value, helpers) =>
  (value.lat == null) === (value.lng == null) ? value : helpers.error("any.invalid"));
const course = Joi.object({
  name: text(120).min(2).required(),
  description: text(2500).min(5).required(),
  costUgx: ugx.required(),
  duration: text(80).allow(null).default(null),
  active
});
const params = validate(Joi.object({ id }), "params");
const courseParams = validate(Joi.object({ id, courseId: id }), "params");
const search = validate(Joi.object({
  q: text(120).allow("").default(""),
  location: text(120).allow("").default(""),
  type,
  maxCost: ugx,
  page: Joi.number().integer().min(1).max(1000).default(1)
}), "query");

const send = (handler, status = 200) => async (req, res, next) => {
  try {
    res.set("Cache-Control", "private, no-store");
    res.status(status).json({ data: await handler(req) });
  } catch (error) {
    next(error);
  }
};

export function buildEducationRoutes() {
  const router = Router();
  const service = new EducationService();
  const signedIn = requireAuth(Object.values(Roles));
  const host = requireAuth([Roles.PROVIDER]);
  router.get("/institutions", search, send((req) => service.search(req.query)));
  router.get("/institutions/:id", params, send((req) => service.detail(req.params.id)));
  router.get("/institutions/:id/contact", signedIn, params,
    send((req) => service.quote(req.user.id, req.params.id)));
  router.post("/institutions/:id/contact", signedIn, params,
    validate(Joi.object({ expectedCost: Joi.number().integer().valid(0, 1).required() })),
    send((req) => service.reveal(req.user.id, req.params.id, req.body.expectedCost)));

  router.get("/manage", host, send((req) => service.managed(req.user.id)));
  router.post("/manage", host, validate(institution),
    send((req) => service.saveInstitution(req.user.id, null, req.body), 201));
  router.get("/manage/:id", host, params,
    send((req) => service.managedDetail(req.user.id, req.params.id)));
  router.put("/manage/:id", host, params, validate(institution),
    send((req) => service.saveInstitution(req.user.id, req.params.id, req.body)));
  router.post("/manage/:id/courses", host, params, validate(course),
    send((req) => service.saveCourse(req.user.id, req.params.id, null, req.body), 201));
  router.put("/manage/:id/courses/:courseId", host, courseParams, validate(course),
    send((req) => service.saveCourse(req.user.id, req.params.id, req.params.courseId, req.body)));
  return router;
}
