export class ListingController {
  constructor({ listingService }) {
    this.listingService = listingService;
  }

  create = async (req, res, next) => {
    try {
      const result = await this.listingService.createListing({ actorUserId: req.user.id, ...req.body });
      res.status(201).json({ data: result });
    } catch (e) {
      next(e);
    }
  };

  update = async (req, res, next) => {
    try {
      const result = await this.listingService.updateListing({
        actorUserId: req.user.id,
        listingId: req.params.listingId,
        updates: req.body
      });
      res.status(200).json({ data: result });
    } catch (e) {
      next(e);
    }
  };

  remove = async (req, res, next) => {
    try {
      const result = await this.listingService.deleteListing({
        actorUserId: req.user.id,
        listingId: req.params.listingId
      });
      res.status(200).json({ data: result });
    } catch (e) {
      next(e);
    }
  };

  listMine = async (req, res, next) => {
    try {
      const result = await this.listingService.listMine({
        actorUserId: req.user.id,
        ...req.query
      });
      res.status(200).json({ data: result });
    } catch (e) {
      next(e);
    }
  };

  listByProvider = async (req, res, next) => {
    try {
      const result = await this.listingService.listByProvider({
        providerId: req.params.providerId,
        ...req.query
      });
      res.status(200).json({ data: await this.listingService.publicCoinPreviews(result) });
    } catch (e) {
      next(e);
    }
  };

  publicList = async (req, res, next) => {
    try {
      const result = await this.listingService.publicList(req.query);
      res.status(200).json({ data: await this.listingService.publicCoinPreviews(result) });
    } catch (e) {
      next(e);
    }
  };

  nearbyMap = async (req, res, next) => {
    try {
      res.status(200).json({ data: await this.listingService.publicCoinPreviews(await this.listingService.nearbyMap(req.query)) });
    } catch (e) {
      next(e);
    }
  };

  facets = async (req, res, next) => {
    try {
      const result = await this.listingService.facets(req.query);
      res.status(200).json({ data: result });
    } catch (e) {
      next(e);
    }
  };

  searchRentals = async (req, res, next) => {
    try {
      const { amenities, ...rest } = req.query;
      const result = await this.listingService.searchRentals({
        ...rest,
        amenities: amenities === undefined ? undefined : String(amenities).split(",").map((s) => s.trim()).filter(Boolean)
      });
      res.status(200).json({ data: await this.listingService.publicCoinPreviews(result) });
    } catch (e) {
      next(e);
    }
  };

  similar = async (req, res, next) => {
    try {
      const result = await this.listingService.similar({ listingId: req.params.listingId, limit: req.query.limit });
      res.status(200).json({ data: await this.listingService.publicCoinPreviews(result) });
    } catch (e) {
      next(e);
    }
  };

  getPublicListing = async (req, res, next) => {
    try {
      const result = await this.listingService.getPublicListing({ listingId: req.params.listingId, viewerId: req.user?.id });
      if (result.isRental) res.set("Cache-Control", "private, no-store");
      res.status(200).json({ data: result });
    } catch (e) {
      next(e);
    }
  };

  listNewArrivals = async (req, res, next) => {
    try {
      const result = await this.listingService.listNewArrivals(req.query);
      res.status(200).json({ data: await this.listingService.publicCoinPreviews(result) });
    } catch (e) {
      next(e);
    }
  };

  listBestSellers = async (req, res, next) => {
    try {
      const result = await this.listingService.listBestSellers(req.query);
      res.status(200).json({ data: await this.listingService.publicCoinPreviews(result) });
    } catch (e) {
      next(e);
    }
  };

  listFeatured = async (req, res, next) => {
    try {
      const result = await this.listingService.listFeatured(req.query);
      res.status(200).json({ data: await this.listingService.publicCoinPreviews(result) });
    } catch (e) {
      next(e);
    }
  };
}
