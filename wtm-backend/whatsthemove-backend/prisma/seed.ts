import { PrismaClient } from '@prisma/client';
import fs from 'fs';
import path from 'path';
import { parse } from 'csv-parse/sync';
import 'dotenv/config';

const prisma = new PrismaClient();

// ============================================================================
// TYPES
// ============================================================================

interface VenueRow {
  name: string;
  place_id: string;
  latitude: string;
  longitude: string;
  address: string;
  rating: string;
  total_ratings: string;
  price_level: string;
  types: string;
  business_status: string;
  phone: string;
  website: string;
  opening_hours: string;
  description: string;   // present in CSV, intentionally ignored
  neighborhood: string;
}

// ============================================================================
// HELPERS
// ============================================================================

// "Financial District (40.700, -74.020)" → "Financial District"
function cleanNeighborhood(raw: string): string | null {
  if (!raw || raw.trim() === '') return null;
  return raw.replace(/\s*\(\-?\d+\.\d+,\s*\-?\d+\.\d+\)\s*$/, '').trim();
}

// "bar, restaurant, food, point_of_interest, establishment" → ["bar", "restaurant", ...]
function parseTypes(raw: string): string[] {
  return raw.split(',').map(t => t.trim()).filter(Boolean);
}

// "Monday: 10:30 AM – 12:00 AM; Tuesday: ..." → ["Monday: 10:30 AM – 12:00 AM", ...]
function parseHours(raw: string): string[] | null {
  if (!raw || raw.trim() === '') return null;
  return raw.split(';').map(s => s.trim()).filter(Boolean);
}

function parseFloat_(val: string): number | null {
  const n = parseFloat(val);
  return isNaN(n) ? null : n;
}

function parseInt_(val: string): number | null {
  const n = parseInt(val, 10);
  return isNaN(n) ? null : n;
}

// ============================================================================
// SEED
// ============================================================================

async function main() {
  const csvPath = path.resolve(__dirname, '../bars.csv');

  if (!fs.existsSync(csvPath)) {
    console.error(`❌ CSV file not found at: ${csvPath}`);
    console.error('   Place your bars.csv file in the whatsthemove-backend/ directory.');
    process.exit(1);
  }

  const raw = fs.readFileSync(csvPath, 'utf-8');

  const rows: VenueRow[] = parse(raw, {
    columns: true,          // use first row as header keys
    skip_empty_lines: true,
    trim: true,
  });

  console.log(`🌱 Seeding ${rows.length} venues from bars.csv...`);

  let created = 0;
  let updated = 0;
  let skipped = 0;

  for (const row of rows) {
    // Skip rows missing the fields we can't operate without
    if (!row.place_id || !row.name || !row.latitude || !row.longitude) {
      console.warn(`  ⚠️  Skipping row with missing required fields: "${row.name}"`);
      skipped++;
      continue;
    }

    const data = {
      placeId:       row.place_id,
      name:          row.name,
      address:       row.address,
      neighborhood:  cleanNeighborhood(row.neighborhood),
      latitude:      parseFloat(row.latitude),
      longitude:     parseFloat(row.longitude),
      rating:        parseFloat_(row.rating),
      totalRatings:  parseInt_(row.total_ratings),
      // price_level comes in as "2.0" — parse as float then floor to int
      priceLevel:    row.price_level ? Math.floor(parseFloat(row.price_level)) : null,
      types:         parseTypes(row.types),
      businessStatus: row.business_status || 'OPERATIONAL',
      phoneNumber:   row.phone || null,
      website:       row.website || null,
      openingHours:  parseHours(row.opening_hours) || undefined,
    };

    const existing = await prisma.venue.findUnique({
      where: { placeId: data.placeId },
    });

    await prisma.venue.upsert({
      where:  { placeId: data.placeId },
      create: data,
      update: data,
    });

    existing ? updated++ : created++;
  }

  console.log(`✅ Done: ${created} created, ${updated} updated, ${skipped} skipped`);
}

main()
  .catch((e) => {
    console.error('❌ Seed error:', e);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });