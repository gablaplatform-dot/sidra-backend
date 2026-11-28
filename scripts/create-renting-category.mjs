/* eslint-disable no-console */
// One-time, idempotent: creates the "Renting" ServiceCategory (house-rental listings), mirrored
// into the directory Category table by CategoryService itself (taxonomyKind: 'service'). Safe to
// re-run - does nothing if a category named "Renting" already exists.
import { PrismaClient } from '@prisma/client';
import { CategoryService } from '../src/services/category.service.js';

const prisma = new PrismaClient();
const service = new CategoryService();

const AMENITIES = [
  'Water supply', 'Private bathroom', 'Kitchen', 'Parking', 'Security',
  'Gated compound', 'Prepaid electricity', 'Balcony', 'Internet ready', 'Pets allowed'
];

const listingFields = [
  { key: 'propertyType', label: 'Property type', type: 'select', required: true, options: ['Apartment', 'House', 'Bedsitter', 'Single Room', 'Rooms'] },
  { key: 'bedrooms', label: 'Bedrooms', type: 'number', required: true, unit: 'bedrooms' },
  { key: 'bathrooms', label: 'Bathrooms', type: 'number', required: true, unit: 'bathrooms' },
  { key: 'furnished', label: 'Furnished', type: 'boolean' },
  { key: 'amenities', label: 'Amenities', type: 'multi_select', options: AMENITIES },
  { key: 'neighbourhood', label: 'Neighbourhood / area', type: 'text', required: true },
  { key: 'landmark', label: 'Nearest landmark', type: 'text' },
  { key: 'deposit', label: 'Security deposit (UGX)', type: 'number', unit: 'UGX' },
  { key: 'advanceMonths', label: 'Advance payment (months)', type: 'number' },
  { key: 'otherFees', label: 'Other one-time fees (UGX)', type: 'number', unit: 'UGX' },
  { key: 'feesNote', label: 'Fees note', type: 'text' },
  { key: 'availableFrom', label: 'Available from', type: 'date' }
];

async function main() {
  const existing = await prisma.category.findFirst({ where: { name: 'Renting', taxonomyKind: 'service' } });
  if (existing) {
    console.log(JSON.stringify({ alreadyExists: true, id: existing.id }, null, 2));
    return;
  }
  const created = await service.createCategory({
    name: 'Renting',
    behavior: 'general',
    viewType: 'directory',
    listingFields,
    taxonomyKind: 'service'
  });
  console.log(JSON.stringify({ created: true, id: created.id, name: created.name }, null, 2));
}

try { await main(); } catch (error) { console.error(error.message); process.exitCode = 1; }
finally { await prisma.$disconnect(); }
