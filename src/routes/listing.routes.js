import { Router } from "express";
import Joi from "joi";

import { boundedAnswers } from "../utils/validators.js";
import { validate } from "../middlewares/validate.middleware.js";
import { optionalAuth, requireAuth } from "../middlewares/auth.middleware.js";
import { Roles, ServiceProductType } from "../constants/enums.js";
import { UGANDA_DISTRICTS } from "../constants/ugandaDistricts.js";

export const buildListingRoutes = ({ listingController }) => {
  const router = Router();
  const mediaSchema = Joi.object({
    imageUrl: Joi.string().uri({ scheme: ["http", "https"] }).max(1000).allow(null).optional(),
    gallery: Joi.array().items(Joi.string().uri({ scheme: ["http", "https"] }).max(1000)).max(40).optional()
  });
  // A service's add-ons - "price: null" means included rather than priceable.
  const itemsSchema = Joi.array()
    .items(
      Joi.object({
        name: Joi.string().trim().min(1).max(80).required(),
        price: Joi.number().min(0).max(10000000).allow(null).optional(),
        required: Joi.boolean().optional()
      })
    )
    .max(20);
  const id = Joi.string().trim().min(1).max(64);
  const sortOptions = ["newest", "price_asc", "price_desc", "bestsellers", "featured", "discovery"];
  const enrichmentFields = {
    originalPrice: Joi.number().min(0).allow(null).optional(),
    discountPercent: Joi.number().integer().min(1).max(100).allow(null).optional(),
    isNew: Joi.boolean().optional(),
    sku: Joi.string().trim().max(120).allow(null).optional(),
    inventory: Joi.number().integer().min(0).allow(null).optional()
  };
  // A listing's own location (e.g. a Renting house), distinct from its provider's office/base.
  const locationFields = {
    lat: Joi.number().min(-90).max(90).allow(null).optional(),
    lng: Joi.number().min(-180).max(180).allow(null).optional(),
    address: Joi.string().trim().max(300).allow(null, "").optional()
  };

  // Shared by the result list and the sidebar facet counts so the two can never drift apart:
  // a count is only trustworthy if it was computed from exactly the filters the list used.
  const browseQuery = {
    type: Joi.string().valid(ServiceProductType.SERVICE, ServiceProductType.PRODUCT).optional(),
    q: Joi.string().trim().max(200).optional(),
    categoryId: id.optional(),
    productCategoryId: id.optional(),
    serviceCategoryId: id.optional(),
    countryId: id.optional(),
    cultureId: id.optional(),
    bookable: Joi.boolean().optional(),
    shopCategoryId: id.optional(),
    providerId: id.optional(),
    discountOnly: Joi.boolean().optional(),
    isNew: Joi.boolean().optional(),
    newArrivals: Joi.boolean().optional(),
    lat: Joi.number().min(-90).max(90).optional(),
    lng: Joi.number().min(-180).max(180).optional(),
    // Max raised from 50 to 1000: the nearby-search widening ladder (see
    // ListingService#publicList) can echo back an effective radius up to the
    // nationwide sentinel (~900km) on later pages of an already-widened search.
    radiusKm: Joi.number().min(0).max(1000).optional(),
    district: Joi.string().valid(...UGANDA_DISTRICTS).optional(),
    // Arrange results nearest-first around this district (used when the shopper's exact location is unknown).
    around: Joi.string().valid(...UGANDA_DISTRICTS).optional(),
    minPrice: Joi.number().min(0).optional(),
    maxPrice: Joi.number().min(0).optional(),
    // JSON string: {"brand":["Apple","Dell"],"condition":["Used"]}
    attrs: Joi.string().max(2000).optional()
  };

  router.get(
    "/",
    validate(
      Joi.object({
        page: Joi.number().integer().min(1).optional(),
        limit: Joi.number().integer().min(1).max(100).optional(),
        sort: Joi.string().valid(...sortOptions).optional(),
        seed: Joi.string().alphanum().min(1).max(64).optional(),
        ...browseQuery
      }).and("lat", "lng", "radiusKm"),
      "query"
    ),
    listingController.publicList
  );

  // Powers the home page's "find it nearby" map: matching products and services with approximate pins.
  router.get(
    "/nearby-map",
    validate(
      Joi.object({
        q: Joi.string().trim().min(1).max(200).required(),
        type: browseQuery.type,
        lat: browseQuery.lat,
        lng: browseQuery.lng,
        radiusKm: Joi.number().min(0).max(1000).optional(),
        district: browseQuery.district,
        around: browseQuery.around,
        limit: Joi.number().integer().min(1).max(60).optional()
      }).and("lat", "lng"),
      "query"
    ),
    listingController.nearbyMap
  );

  router.get(
    "/facets",
    validate(Joi.object(browseQuery).and("lat", "lng", "radiusKm"), "query"),
    listingController.facets
  );

  // Dedicated search for the Renting module - see ListingService#searchRentals.
  router.get(
    "/rentals/search",
    validate(
      Joi.object({
        page: Joi.number().integer().min(1).optional(),
        limit: Joi.number().integer().min(1).max(100).optional(),
        sort: Joi.string().valid("newest", "price_asc", "price_desc", "nearest").optional(),
        q: Joi.string().trim().max(200).optional(),
        lat: Joi.number().min(-90).max(90).optional(),
        lng: Joi.number().min(-180).max(180).optional(),
        radiusKm: Joi.number().min(0).max(1000).optional(),
        propertyType: Joi.string().trim().max(60).optional(),
        furnished: Joi.boolean().optional(),
        minBedrooms: Joi.number().integer().min(0).max(50).optional(),
        minBathrooms: Joi.number().integer().min(0).max(50).optional(),
        amenities: Joi.string().trim().max(500).optional(),
        minPrice: Joi.number().min(0).optional(),
        maxPrice: Joi.number().min(0).optional()
      }).and("lat", "lng", "radiusKm"),
      "query"
    ),
    listingController.searchRentals
  );
  router.get(
    "/me",
    requireAuth([Roles.PROVIDER]),
    validate(
      Joi.object({
        page: Joi.number().integer().min(1).optional(),
        limit: Joi.number().integer().min(1).max(100).optional(),
        type: Joi.string().valid(ServiceProductType.SERVICE, ServiceProductType.PRODUCT).optional(),
        status: Joi.string().valid("pending", "approved", "suspended").optional(),
        shopCategoryId: id.optional()
      }),
      "query"
    ),
    listingController.listMine
  );
  router.get("/provider/:providerId", listingController.listByProvider);
  router.get(
    "/new-arrivals",
    validate(
      Joi.object({
        limit: Joi.number().integer().min(1).max(60).optional(),
        type: Joi.string().valid(ServiceProductType.SERVICE, ServiceProductType.PRODUCT).optional()
      }),
      "query"
    ),
    listingController.listNewArrivals
  );
  router.get(
    "/best-sellers",
    validate(
      Joi.object({
        limit: Joi.number().integer().min(1).max(60).optional(),
        type: Joi.string().valid(ServiceProductType.SERVICE, ServiceProductType.PRODUCT).optional()
      }),
      "query"
    ),
    listingController.listBestSellers
  );
  router.get(
    "/featured",
    validate(
      Joi.object({
        limit: Joi.number().integer().min(1).max(60).optional(),
        type: Joi.string().valid(ServiceProductType.SERVICE, ServiceProductType.PRODUCT).optional()
      }),
      "query"
    ),
    listingController.listFeatured
  );
  router.get(
    "/:listingId/similar",
    validate(Joi.object({ listingId: id.required() }), "params"),
    validate(Joi.object({ limit: Joi.number().integer().min(1).max(24).optional() }), "query"),
    listingController.similar
  );
  router.get(
    "/:listingId",
    validate(Joi.object({ listingId: id.required() }), "params"),
    optionalAuth(),
    listingController.getPublicListing
  );

  router.post(
    "/",
    requireAuth([Roles.PROVIDER]),
    validate(
      Joi.object({
        name: Joi.string().trim().max(200).required(),
        description: Joi.string().trim().max(5000).allow("").optional(),
        price: Joi.number().min(0).optional(),
        type: Joi.string().valid(ServiceProductType.SERVICE, ServiceProductType.PRODUCT).required(),
        categoryId: id.allow(null).optional(),
        productCategoryId: id.allow(null).optional(),
        serviceCategoryId: id.allow(null).optional(),
        bookingMode: Joi.string().valid("none", "request", "instant").optional(),
        booking: Joi.object().unknown(true).optional(),
        items: itemsSchema.optional(),
        shopCategoryId: id.allow(null).optional(),
        media: mediaSchema.optional(),
        customFields: boundedAnswers().optional(),
        featured: Joi.boolean().optional(),
        onlinePaymentEnabled: Joi.boolean().optional(),
        ...enrichmentFields,
        ...locationFields
      })
    ),
    listingController.create
  );

  router.patch(
    "/:listingId",
    requireAuth([Roles.PROVIDER]),
    validate(
      Joi.object({
        name: Joi.string().trim().max(200).optional(),
        description: Joi.string().trim().max(5000).allow("").optional(),
        price: Joi.number().min(0).optional(),
        type: Joi.string().valid(ServiceProductType.SERVICE, ServiceProductType.PRODUCT).optional(),
        categoryId: id.allow(null).optional(),
        productCategoryId: id.allow(null).optional(),
        serviceCategoryId: id.allow(null).optional(),
        bookingMode: Joi.string().valid("none", "request", "instant").optional(),
        booking: Joi.object().unknown(true).optional(),
        items: itemsSchema.optional(),
        shopCategoryId: id.allow(null).optional(),
        media: mediaSchema.optional(),
        customFields: boundedAnswers().optional(),
        featured: Joi.boolean().optional(),
        onlinePaymentEnabled: Joi.boolean().optional(),
        ...enrichmentFields,
        ...locationFields
      }).min(1)
    ),
    listingController.update
  );

  router.delete("/:listingId", requireAuth([Roles.PROVIDER]), listingController.remove);

  return router;
};
