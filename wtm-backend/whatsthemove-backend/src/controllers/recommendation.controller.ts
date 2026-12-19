// GET /api/recommendations and GET /api/meta.
//
// Location is used only to rank this response. It is never stored or logged
// (docs/DECISIONS.md D-012). Without location, the app passes an area slug.

import { Request, Response } from 'express';
import { fail, handler, queryNumber, queryString, requestLocation, requireUserId } from '../utils/http.util';
import { isInServiceArea, LatLng } from '../utils/geo.util';
import { RECOMMENDATION_MODES, RecommendationMode, SEARCH } from '../constants/recommendation';
import { isValidVibe, VENUE_CATEGORIES, VENUE_TAGS, VIBES } from '../constants/taste';
import { recommend } from '../services/recommendation/engine';
import { findArea, getAreas } from '../services/venue-view.service';

export const getRecommendations = handler('Get recommendations', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const mode = (queryString(req, 'mode') ?? 'tonight') as RecommendationMode;
  if (!RECOMMENDATION_MODES.includes(mode)) fail(400, 'INVALID_MODE', `mode must be ${RECOMMENDATION_MODES.join(' or ')}`);

  const vibe = queryString(req, 'vibe');
  if (vibe && !isValidVibe(vibe)) fail(400, 'INVALID_VIBE', 'Unknown vibe');

  const limitRaw = queryNumber(req, 'limit');
  const limit = limitRaw === null ? SEARCH.DEFAULT_LIMIT : Math.max(1, Math.min(SEARCH.MAX_LIMIT, Math.floor(limitRaw)));

  // Anchor: an explicit area wins (browsing somewhere else), then location.
  let anchor: LatLng;
  let anchorLabel: string;
  let anchorKind: 'location' | 'area';
  let area: { borough: string | null } | null = null;
  const areaSlug = queryString(req, 'area');
  const location = requestLocation(req);
  if (areaSlug) {
    const found = (await findArea(areaSlug)) ?? fail(400, 'UNKNOWN_AREA', 'Unknown area');
    anchor = { lat: found.latitude, lng: found.longitude };
    anchorLabel = found.name;
    anchorKind = 'area';
    area = { borough: found.borough || null };
  } else if (location) {
    anchor = location;
    anchorLabel = 'Near you';
    anchorKind = 'location';
  } else {
    return fail(400, 'ANCHOR_REQUIRED', 'Send an area, or your location in X-WTM-Location');
  }

  // Traveling: say so plainly instead of returning bars 300 miles away, in
  // the same response shape as a normal list.
  const outsideServiceArea = !isInServiceArea(anchor);
  const result = outsideServiceArea ? null : await recommend({ userId, mode, anchor, vibe, limit, area, at: new Date() });
  res.json({
    requestId: result?.requestId ?? null,
    anchor: { kind: anchorKind, label: anchorLabel, latitude: anchor.lat, longitude: anchor.lng, outsideServiceArea },
    generatedAt: new Date().toISOString(),
    items: result?.items ?? [],
    // Vibe chips worth showing here (each has a few places nearby). Null
    // when a vibe is already applied: the app keeps the chips it had.
    availableVibes: result?.availableVibes ?? null,
  });
});

// Everything the app needs to render pickers: vibes, categories, tags, areas.
export const getMeta = handler('Get meta', async (_req: Request, res: Response) => {
  res.json({
    vibes: VIBES,
    categories: VENUE_CATEGORIES.map(({ key, label }) => ({ key, label })),
    venueTags: VENUE_TAGS,
    areas: await getAreas(),
    serviceArea: 'New York City',
  });
});
