import { Router } from "express";
import Joi from "joi";
import { Roles } from "../constants/enums.js";
import { optionalAuth, requireAuth } from "../middlewares/auth.middleware.js";
import { validate } from "../middlewares/validate.middleware.js";
import { httpUrl } from "../utils/validators.js";
import { GuestHouseService } from "../services/guestHouse.service.js";

const id = Joi.string().trim().min(1).max(64).required();
const page = Joi.number().integer().min(1).max(1000).default(1);
const text = (max) => Joi.string().trim().max(max);
const lat = Joi.number().min(-90).max(90);
const lng = Joi.number().min(-180).max(180);
const date = Joi.date().iso();
const price = Joi.number().integer().min(1).max(10_000_000).allow(null).default(null);
const siteBody = Joi.object({
  name: text(100).min(2).required(), address: text(240).min(2).required(),
  lat: lat.required(), lng: lng.required(),
  description: text(2500).allow("").default(""), rules: text(2500).allow("").default("")
});
const roomBody = Joi.object({
  name: text(100).min(2).required(),
  roomType: Joi.string().valid("Single", "Double", "Twin", "Family", "Suite", "Dormitory").required(),
  capacity: Joi.number().integer().min(1).max(30).required(),
  description: text(1500).allow("").default(""),
  amenities: Joi.array().items(text(48).min(1)).unique().max(24).default([]),
  photos: Joi.array().items(httpUrl()).unique().min(1).max(12).required(),
  hourlyRate: price, dailyRate: price,
  availableFrom: date.allow(null).default(null), availableUntil: date.allow(null).default(null),
  active: Joi.boolean().default(true)
});
const bookingBody = Joi.object({
  roomIds: Joi.array().items(id).min(1).max(12).unique().required(),
  startsAt: date.required(), endsAt: date.required(),
  guests: Joi.number().integer().min(1).max(240).required(),
  unit: Joi.string().valid("hour", "day").required(),
  expectedRules: text(2500).allow("").required(),
  expectedTotalUgx: Joi.number().integer().min(1).max(2147483647).required(),
  note: text(600).allow("").default(""),
  requestId: Joi.string().guid({ version: "uuidv4" }).required()
});

export function buildGuestHouseRoutes({ pushService } = {}) {
  const router = Router();
  const service = new GuestHouseService({ pushService });
  const signedIn = requireAuth(Object.values(Roles));
  const host = requireAuth([Roles.PROVIDER]);
  const siteId = validate(Joi.object({ siteId: id }), "params");
  const bookingId = validate(Joi.object({ bookingId: id }), "params");
  const paging = validate(Joi.object({ page }), "query");
  const send = (fn, status = 200) => async (req, res, next) => {
    try {
      res.set("Cache-Control", "private, no-store");
      res.status(status).json({ data: await fn(req) });
    } catch (error) {
      next(error);
    }
  };

  router.get("/sites",
    validate(Joi.object({
      q: text(120).allow(""), lat, lng, radiusKm: Joi.number().min(1).max(100),
      page, limit: Joi.number().integer().min(1).max(50).default(20)
    }).and("lat", "lng").with("radiusKm", "lat"), "query"),
    send((req) => service.search(req.query))
  );
  router.get("/sites/:siteId", siteId, optionalAuth(),
    send((req) => service.details(req.params.siteId, req.user?.id)));
  router.post("/sites/:siteId/open", signedIn, siteId,
    validate(Joi.object({ expectedCost: Joi.number().integer().min(0).max(1000).required() })),
    send((req) => service.open(req.params.siteId, req.user.id, req.body.expectedCost)));
  router.post("/sites/:siteId/bookings", signedIn, siteId, validate(bookingBody),
    send((req) => service.book(req.params.siteId, req.user.id, req.body), 201));

  router.get("/bookings", signedIn, paging, send((req) => service.bookings(req.user.id, false, req.query.page)));
  router.post("/bookings/:bookingId/cancel", signedIn, bookingId,
    send((req) => service.respond(req.user.id, req.params.bookingId, "cancel", false)));
  router.get("/host/sites", host, send((req) => service.hostSites(req.user.id)));
  router.post("/host/sites", host, validate(siteBody), send((req) => service.saveSite(req.user.id, null, req.body), 201));
  router.put("/host/sites/:siteId", host, siteId, validate(siteBody),
    send((req) => service.saveSite(req.user.id, req.params.siteId, req.body)));
  router.post("/host/sites/:siteId/rooms", host, siteId, validate(roomBody),
    send((req) => service.saveRoom(req.user.id, req.params.siteId, null, req.body), 201));
  router.put("/host/sites/:siteId/rooms/:roomId", host,
    validate(Joi.object({ siteId: id, roomId: id }), "params"), validate(roomBody),
    send((req) => service.saveRoom(req.user.id, req.params.siteId, req.params.roomId, req.body)));
  router.get("/host/bookings", host, paging, send((req) => service.bookings(req.user.id, true, req.query.page)));
  router.post("/host/bookings/:bookingId/decision", host, bookingId,
    validate(Joi.object({ action: Joi.string().valid("approve", "reject", "cancel").required() })),
    send((req) => service.respond(req.user.id, req.params.bookingId, req.body.action, true)));
  return router;
}
