import { isDateString, isTimeString } from "../utils/busTime.js";

// A listing's own booking configuration - whether (and how) it can be reserved. The customer-
// facing booking/appointment flow itself has been retired, but a service listing can still carry
// this config (Renting always normalizes to bookingMode "none"), so the shape stays shared here.
export const BOOKING_MODES = ["none", "request", "instant"];
export const BOOKING_UNITS = ["night", "day", "hour", "appointment"];
export const POLICIES = {
  flexible: "Free cancellation up to 24 hours before the start.",
  moderate: "Free cancellation up to 5 days before the start; after that the provider may keep the deposit.",
  strict: "Deposits are non-refundable once the booking is confirmed."
};

const int = (v, fallback, min, max) => {
  const n = Math.round(Number(v));
  return Number.isFinite(n) ? Math.min(max, Math.max(min, n)) : fallback;
};

// What a provider sets when they mark a service as a booking service. Anything missing or out of range falls
// back to a sensible value so a half-filled form can never produce an unbookable listing.
export const normalizeBookingConfig = (input = {}) => {
  const unit = BOOKING_UNITS.includes(input.unit) ? input.unit : "night";
  const maxDefault = unit === "night" ? 30 : unit === "day" ? 14 : 12;
  const time = (v, fallback) => (isTimeString(v) ? v : fallback);
  const blocked = (Array.isArray(input.blockedDates) ? input.blockedDates : []).filter(isDateString);
  const days = (Array.isArray(input.daysOfWeek) ? input.daysOfWeek : [0, 1, 2, 3, 4, 5, 6])
    .map((d) => Math.round(Number(d)))
    .filter((d) => Number.isInteger(d) && d >= 0 && d <= 6);
  return {
    unit,
    inventory: int(input.inventory, 1, 1, 500),
    capacity: int(input.capacity, 2, 1, 5000),
    minUnits: int(input.minUnits, 1, 1, maxDefault),
    maxUnits: int(input.maxUnits, maxDefault, 1, 365),
    leadTimeHours: int(input.leadTimeHours, 0, 0, 24 * 30),
    advanceDays: int(input.advanceDays, 365, 1, 730),
    responseHours: int(input.responseHours, 24, 2, 72),
    checkIn: time(input.checkIn, "14:00"),
    checkOut: time(input.checkOut, "11:00"),
    openFrom: time(input.openFrom, "08:00"),
    openTo: time(input.openTo, "22:00"),
    // Appointment-only: which weekdays (0 = Sunday) the provider takes appointments on, and how
    // long each slot is. Unused for the night/day/hour reservation units.
    daysOfWeek: [...new Set(days.length ? days : [0, 1, 2, 3, 4, 5, 6])].sort((a, b) => a - b),
    slotMinutes: int(input.slotMinutes, 30, 5, 240),
    cancellation: Object.keys(POLICIES).includes(input.cancellation) ? input.cancellation : "flexible",
    // Share of the total the guest pays online once the provider has confirmed (0 = no online payment).
    depositPercent: [0, 20, 30, 50, 100].includes(Number(input.depositPercent)) ? Number(input.depositPercent) : 0,
    payWithinHours: int(input.payWithinHours, 24, 1, 72),
    depositNote: String(input.depositNote ?? "").trim().slice(0, 200),
    instructions: String(input.instructions ?? "").trim().slice(0, 600),
    blockedDates: [...new Set(blocked)].sort().slice(0, 500)
  };
};

// What a provider sets per priced/optional add-on, e.g. a venue's "Tents" or "Catering". `price:
// null` means it's included rather than priceable. Anything malformed is dropped rather than
// rejected, same tolerance as normalizeBookingConfig.
export const normalizeServiceItems = (input) => {
  if (!Array.isArray(input)) return [];
  return input
    .slice(0, 20)
    .map((it) => ({
      name: String(it?.name ?? "").trim().slice(0, 80),
      price: it?.price === null || it?.price === undefined || it?.price === "" ? null : Math.max(0, Math.min(10000000, Number(it.price) || 0)),
      required: Boolean(it?.required)
    }))
    .filter((it) => it.name.length > 0);
};
