// Canonical dropdown sets for user demographics. Ids are the on-wire / DB
// values and must stay stable — the affinity matrix keys by them. Labels are
// display-only and can be edited without touching data.

export interface DemographicOption {
  id: string;
  label: string;
}

export const INDUSTRIES: readonly DemographicOption[] = [
  { id: 'finance', label: 'Finance' },
  { id: 'tech', label: 'Tech' },
  { id: 'law', label: 'Law' },
  { id: 'consulting', label: 'Consulting' },
  { id: 'healthcare', label: 'Healthcare' },
  { id: 'media', label: 'Media' },
  { id: 'marketing_pr', label: 'Marketing / PR' },
  { id: 'real_estate', label: 'Real Estate' },
  { id: 'education', label: 'Education' },
  { id: 'nonprofit', label: 'Nonprofit' },
  { id: 'government', label: 'Government' },
  { id: 'arts_entertainment', label: 'Arts & Entertainment' },
  { id: 'hospitality', label: 'Hospitality' },
  { id: 'grad_school', label: 'Grad school' },
  { id: 'student', label: 'Student' },
  { id: 'other', label: 'Other' },
] as const;

export const NYC_NEIGHBORHOODS: readonly DemographicOption[] = [
  { id: 'west_village', label: 'West Village' },
  { id: 'east_village', label: 'East Village' },
  { id: 'greenwich_village', label: 'Greenwich Village' },
  { id: 'lower_east_side', label: 'Lower East Side' },
  { id: 'soho', label: 'SoHo' },
  { id: 'tribeca', label: 'Tribeca' },
  { id: 'chelsea', label: 'Chelsea' },
  { id: 'flatiron', label: 'Flatiron' },
  { id: 'gramercy', label: 'Gramercy' },
  { id: 'midtown', label: 'Midtown' },
  { id: 'upper_east_side', label: 'Upper East Side' },
  { id: 'upper_west_side', label: 'Upper West Side' },
  { id: 'harlem', label: 'Harlem' },
  { id: 'financial_district', label: 'Financial District' },
  { id: 'williamsburg', label: 'Williamsburg' },
  { id: 'greenpoint', label: 'Greenpoint' },
  { id: 'bushwick', label: 'Bushwick' },
  { id: 'park_slope', label: 'Park Slope' },
  { id: 'dumbo', label: 'DUMBO' },
  { id: 'bed_stuy', label: 'Bed-Stuy' },
  { id: 'long_island_city', label: 'Long Island City' },
  { id: 'astoria', label: 'Astoria' },
  { id: 'other', label: 'Other' },
] as const;

const INDUSTRY_IDS = new Set(INDUSTRIES.map((o) => o.id));
const NEIGHBORHOOD_IDS = new Set(NYC_NEIGHBORHOODS.map((o) => o.id));

export function isValidIndustry(value: unknown): value is string {
  return typeof value === 'string' && INDUSTRY_IDS.has(value);
}

export function isValidNeighborhood(value: unknown): value is string {
  return typeof value === 'string' && NEIGHBORHOOD_IDS.has(value);
}
