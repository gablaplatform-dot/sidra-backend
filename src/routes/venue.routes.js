import { Router } from "express";
import Joi from "joi";
import { Roles } from "../constants/enums.js";
import { requireAuth } from "../middlewares/auth.middleware.js";
import { validate } from "../middlewares/validate.middleware.js";
import { VenueService } from "../services/venue.service.js";
import { httpUrl } from "../utils/validators.js";

const id = Joi.string().trim().min(1).max(64).required();
const text = (max) => Joi.string().trim().max(max);
const page = Joi.number().integer().min(1).max(1000).default(1);
const ugx = Joi.number().integer().min(0).max(1_000_000_000);
const guests = Joi.number().integer().min(1).max(5000);
const date = Joi.date().iso();
const lat = Joi.number().min(-90).max(90);
const lng = Joi.number().min(-180).max(180);
const photos = Joi.array().items(httpUrl()).unique().max(12);
const uuid = Joi.string().guid({ version: "uuidv4" });
const active = Joi.boolean().default(true);
const note = text(600).allow("").default("");
const minute = Joi.number().integer().min(0).max(1439);
const venue = Joi.object({
  name: text(100).min(2).required(), address: text(240).min(2).required(),
  lat: lat.required(), lng: lng.required(), info: text(3000).min(5).required(),
  photos: photos.min(1).required(),
  contactPhone: text(24).pattern(/^\+?[0-9][0-9 ().-]{6,21}[0-9]$/).allow(null), active
});
const space = Joi.object({
  name: text(100).min(2).required(), info: text(2500).allow("").default(""),
  capacity: guests.required(), amenities: Joi.array().items(text(64)).unique().max(20).default([]),
  photos: photos.default([]),
  weekdays: Joi.array().items(Joi.number().integer().min(0).max(6)).unique().min(1).max(7).required(),
  opensMinute: minute.required(), closesMinute: minute.required(), active
});
const plan = Joi.object({
  name: text(100).min(2).required(), info: text(2500).allow("").default(""),
  baseUgx: ugx.min(1).required(),
  extras: Joi.array().items(Joi.object({
    id: uuid.required(), label: text(80).min(2).required(),
    priceUgx: ugx.max(1_000_000_000).required(), perGuest: Joi.boolean().default(false)
  })).unique("id").max(20).default([]), active
});
const booking = Joi.object({
  startsAt: date.required(), endsAt: date.required(), guests: guests.required(),
  packageId: id, packageVersion: date.required(), expectedTotalUgx: Joi.number().integer().min(1).max(2147483647).required(),
  extraIds: Joi.array().items(uuid).unique().max(20).default([]), requestId: uuid.required(), note
});
const window = { startsAt: date, endsAt: date };
const browse = Joi.object({
  ...window, q: text(120).allow(""), lat, lng,
  radiusKm: Joi.number().min(1).max(100).default(20), guests,
  minPrice: ugx, maxPrice: Joi.when("minPrice", { is: Joi.exist(), then: ugx.min(Joi.ref("minPrice")), otherwise: ugx }),
  page, limit: Joi.number().integer().min(1).max(40).default(16)
}).and("startsAt", "endsAt").and("lat", "lng");
const params = (...keys) => validate(Joi.object(Object.fromEntries(keys.map((key) => [key, id]))), "params");
const paging = validate(Joi.object({ page, status: Joi.string().valid("pending", "confirmed", "blocked", "cancelled", "declined") }), "query");
const send = (fn, status = 200) => async (req, res, next) => {
  try {
    res.set("Cache-Control", "private, no-store");
    res.status(status).json({ data: await fn(req) });
  } catch (error) {
    next(error);
  }
};

export function buildVenueRoutes({ pushService } = {}) {
  const router = Router();
  const service = new VenueService({ pushService });
  const signedIn = requireAuth(Object.values(Roles));
  const host = requireAuth([Roles.PROVIDER]);

  router.get("/sites", validate(browse, "query"), send((req) => service.search(req.query)));
  router.get("/sites/:venueId", params("venueId"), validate(Joi.object(window).and("startsAt", "endsAt"), "query"),
    send((req) => service.details(req.params.venueId, req.query)));
  router.get("/sites/:venueId/contact", signedIn, params("venueId"),
    send((req) => service.contactQuote(req.user.id, req.params.venueId)));
  router.post("/sites/:venueId/contact", signedIn, params("venueId"),
    validate(Joi.object({ expectedCost: Joi.number().integer().valid(0, 1).required() })),
    send((req) => service.revealContact(req.user.id, req.params.venueId, req.body.expectedCost)));
  router.post("/spaces/:spaceId/bookings", signedIn, params("spaceId"), validate(booking),
    send((req) => service.request(req.user.id, req.params.spaceId, req.body), 201));
  router.get("/bookings", signedIn, paging, send((req) => service.listBookings(req.user.id, false, req.query.page, req.query.status)));
  router.post("/bookings/:id/cancel", signedIn, params("id"),
    send((req) => service.decide(req.user.id, req.params.id, "cancel", false)));

  router.get("/host/sites", host, send((req) => service.hostSites(req.user.id)));
  router.post("/host/sites", host, validate(venue), send((req) => service.saveVenue(req.user.id, null, req.body), 201));
  router.put("/host/sites/:venueId", host, params("venueId"), validate(venue),
    send((req) => service.saveVenue(req.user.id, req.params.venueId, req.body)));
  router.post("/host/sites/:venueId/spaces", host, params("venueId"), validate(space),
    send((req) => service.saveSpace(req.user.id, req.params.venueId, null, req.body), 201));
  router.put("/host/sites/:venueId/spaces/:spaceId", host, params("venueId", "spaceId"), validate(space),
    send((req) => service.saveSpace(req.user.id, req.params.venueId, req.params.spaceId, req.body)));
  router.post("/host/spaces/:spaceId/packages", host, params("spaceId"), validate(plan),
    send((req) => service.savePackage(req.user.id, req.params.spaceId, null, req.body), 201));
  router.put("/host/spaces/:spaceId/packages/:id", host, params("spaceId", "id"), validate(plan),
    send((req) => service.savePackage(req.user.id, req.params.spaceId, req.params.id, req.body)));
  router.post("/host/spaces/:spaceId/blocks", host, params("spaceId"),
    validate(Joi.object({ startsAt: date.required(), endsAt: date.required(), note })),
    send((req) => service.block(req.user.id, req.params.spaceId, req.body), 201));
  router.get("/host/bookings", host, paging, send((req) => service.listBookings(req.user.id, true, req.query.page, req.query.status)));
  router.post("/host/bookings/:id/decision", host, params("id"),
    validate(Joi.object({ action: Joi.string().valid("approve", "decline", "cancel", "unblock").required() })),
    send((req) => service.decide(req.user.id, req.params.id, req.body.action, true)));
  return router;
}
