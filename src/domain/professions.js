export const professions = [
  "Accountant", "Architect", "Barber", "Business Consultant", "Caterer",
  "Civil Engineer", "Counsellor", "Dental Technician", "Dentist", "Doctor",
  "Electrician", "Event Planner", "Financial Advisor", "Fitness Trainer",
  "Graphic Designer", "Hair Stylist", "Interior Designer", "IT Technician",
  "Land Surveyor", "Lawyer", "Makeup Artist", "Mechanic", "Midwife",
  "Nurse", "Nutritionist", "Optometrist", "Painter", "Pharmacist",
  "Photographer", "Physiotherapist", "Plumber", "Real Estate Agent",
  "Software Developer", "Tailor", "Teacher", "Translator", "Tutor",
  "Veterinarian", "Video Editor", "Videographer", "Welder"
];

export const professionKey = (value) =>
  value.normalize("NFKC").toLowerCase().trim().replace(/\s+/g, " ");

export const searchKinds = ["categories", "professionals", "services"];

export const generalMedicalSearch = (query) =>
  /^(?:(?:i am|i'm|im|am)(?: feeling)?|i feel|feel(?:ing)?)?\s*(?:sick|ill|unwell)[.!?]*$/u
    .test(query.replaceAll("’", "'"));

const aliases = [
  [/\b(?:physicians?|doctors?|medical consultations?|checkups?)\b/, "doctor"],
  [/\b(?:dentists?|teeth|tooth|dental)\b/, "dentist"],
  [/\b(?:attorneys?|advocates?|lawyers?|legal advice)\b/, "lawyer"],
  [/\b(?:photos?|photographers?|photo shoots?)\b/, "photographer"],
  [/\b(?:architects?|building plans)\b/, "architect"],
  [/\b(?:plumbers?|leaking pipes?)\b/, "plumber"],
  [/\b(?:electricians?|rewiring)\b/, "electrician"],
  [/\b(?:accountants?|bookkeeping|tax returns?)\b/, "accountant"]
];

export function professionalTerms(query) {
  const key = professionKey(query).replace(/[%_]/g, " ").replace(/\s+/g, " ").trim();
  const words = key.match(/[\p{L}\p{N}]+/gu) ?? [];
  const ignored = new Set(["a", "an", "for", "i", "in", "me", "my", "near", "need", "the", "to", "want"]);
  const terms = words.filter((word) => word.length > 1 && !ignored.has(word));
  return [...new Set([key, ...aliases.filter(([pattern]) => pattern.test(key)).map(([, term]) => term), ...terms])].slice(0, 8);
}
