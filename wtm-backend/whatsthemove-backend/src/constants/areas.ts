// Short names for neighborhoods, the ones New Yorkers use, and the subway's
// "Hts" and "Gdns" (Jackson Hts-Roosevelt Av).
//
// The app shows one in the map's area row only where the whole name won't
// fit: "Lower East…" and "Bedford-St…" made you work out where you were from
// the map (UX nineteenth pass, an iPhone SE at AX1). Keyed by an area's name
// as `buildAreas` gives it, with its borough where one was added ("Ridgewood,
// Brooklyn"). About 13 characters fit beside "Show all" there, 15 at the 85%
// the row shrinks a name to before it's cut. Adding one is safe, renaming a
// key loses it.
export const AREA_SHORT_NAMES: Record<string, string> = {
  'Bedford-Stuyvesant': 'Bed-Stuy',
  'Carroll Gardens': 'Carroll Gdns',
  'Crown Heights': 'Crown Hts',
  'East Williamsburg': 'E Williamsburg',
  'Financial District': 'FiDi',
  'Flatiron District': 'Flatiron',
  'Greenwich Village': 'The Village',
  'Greenwood Heights': 'Greenwood Hts',
  'Hudson Square': 'Hudson Sq',
  'Jackson Heights': 'Jackson Hts',
  'Long Island City': 'LIC',
  'Lower East Side': 'LES',
  'Meatpacking District': 'Meatpacking',
  'Morningside Heights': 'Morningside',
  'Prospect Heights': 'Prospect Hts',
  'Ridgewood, Brooklyn': 'Ridgewood BK',
  'South Richmond Hill': 'S Richmond Hill',
  'Upper East Side': 'UES',
  'Upper West Side': 'UWS',
  'Washington Heights': 'Wash Heights',
};
