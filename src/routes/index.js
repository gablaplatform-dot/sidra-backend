import { buildEventTicketRoutes } from "./eventTickets.routes.js";
import Joi from "joi";
import { buildCommunityRoutes } from "./community.routes.js";
import { Router } from "express";
import { buildAuthRoutes } from "./auth.routes.js";
import { buildProviderRoutes } from "./provider.routes.js";
import { buildCategoryRoutes } from "./category.routes.js";
import { buildProductCategoryRoutes } from "./productCategory.routes.js";
import { buildShopCategoryRoutes } from "./shopCategory.routes.js";
import { buildListingRoutes } from "./listing.routes.js";
import { buildAdminSettingsRoutes, buildPublicSettingsRoutes } from "./adminSettings.routes.js";
import { buildAdminTransactionsRoutes } from "./adminTransactions.routes.js";
import { buildPaymentRoutes } from "./payment.routes.js";
import { buildStorageRoutes } from "./storage.routes.js";
import { buildAdminDataRoutes } from "./adminData.routes.js";
import { buildAdminRoleRoutes } from "./adminRole.routes.js";
import { buildAdminInviteRoutes } from "./adminInvite.routes.js";
import { buildEngagementRoutes } from "./engagement.routes.js";
import { buildSearchRoutes } from "./search.routes.js";
import { buildRideRoutes } from "./ride.routes.js";
import { buildPromotionRoutes } from "./promotion.routes.js";
import { buildInterestRoutes } from "./interest.routes.js";
import { buildBusRoutes } from "./bus.routes.js";
import { buildDocumentRoutes } from "./document.routes.js";
import { buildAudienceRoutes } from "./audience.routes.js";
import { buildAiAdminRoutes } from "./aiAdmin.routes.js";
import { buildProfessionalRoutes } from "./professional.routes.js";
import { buildEducationRoutes } from "./education.routes.js";
import { buildVenueRoutes } from "./venue.routes.js";
import { buildGuestHouseRoutes } from "./guestHouse.routes.js";
import { buildDeviceRoutes } from "./devices.routes.js";

export const buildRoutes = ({
  authController,
  providerController,
  categoryController,
  productCategoryController,
  serviceCategoryController,
  audienceService,
  shopCategoryController,
  listingController,
  adminSettingsController,
  transactionController,
  paymentController,
  storageController,
  adminController,
  adminRoleController,
  adminInviteController,
  engagementController,
  searchController,
  rideController,
  promotionController,
  interestController,
  bus,
  documentService,
  aiSettingsService,
  aiSearchService,
  eventTicketsService,
  deviceController,
  pushService
}) => {
  const router = Router();

  router.get("/health", (_req, res) => res.status(200).json({ data: { ok: true } }));
  router.use("/professionals", buildProfessionalRoutes({ aiSearchService }));
  router.use("/guest-houses", buildGuestHouseRoutes({ pushService }));
  router.use("/education", buildEducationRoutes());
  router.use("/venues", buildVenueRoutes({ pushService }));
  router.use("/devices", buildDeviceRoutes({ deviceController }));
  router.use("/jobs", buildCommunityRoutes("job"));
  if (eventTicketsService) router.use("/events", buildEventTicketRoutes(eventTicketsService));
  router.use("/events", buildCommunityRoutes("event"));
  router.use("/auth", buildAuthRoutes({ authController }));
  router.use("/providers", buildProviderRoutes({ providerController }));
  router.use("/categories", buildCategoryRoutes({ categoryController }));
  router.use("/product-categories", buildProductCategoryRoutes({ productCategoryController, extra: {providerCategoryId:Joi.string().trim().min(1).max(64).allow(null).optional()} }));
  router.use(
    "/service-categories",
    buildProductCategoryRoutes({
      productCategoryController: serviceCategoryController,
      extra: {
        bookable: Joi.boolean().optional(),
        bookingUnit: Joi.string().valid("night", "day", "hour").allow(null, "").optional()
      }
    })
  );
  router.use("/audiences", buildAudienceRoutes({ audienceService }));
  router.use("/shop-categories", buildShopCategoryRoutes({ shopCategoryController }));
  router.use("/listings", buildListingRoutes({ listingController }));
  router.use("/payments", buildPaymentRoutes({ paymentController }));
  router.use("/storage", buildStorageRoutes({ storageController }));
  router.use("/engagement", buildEngagementRoutes({ engagementController }));
  router.use("/search", buildSearchRoutes({ searchController }));
  router.use("/rides", buildRideRoutes({ rideController }));
  router.use("/promotions", buildPromotionRoutes({ promotionController }));
  router.use("/interest", buildInterestRoutes({ interestController }));
  router.use("/bus", buildBusRoutes(bus));
  router.use("/documents", buildDocumentRoutes({ documentService }));
  router.use("/admin", buildAdminDataRoutes({ adminController }));
  router.use("/admin", buildAdminSettingsRoutes({ adminSettingsController }));
  router.use("/settings", buildPublicSettingsRoutes({ adminSettingsController }));
  router.use("/admin/ai", buildAiAdminRoutes({ aiSettingsService, aiSearchService }));
  router.use("/admin", buildAdminTransactionsRoutes({ transactionController }));
  router.use("/admin/roles", buildAdminRoleRoutes({ adminRoleController }));
  router.use("/admin-invites", buildAdminInviteRoutes({ adminInviteController }));

  return router;
};
