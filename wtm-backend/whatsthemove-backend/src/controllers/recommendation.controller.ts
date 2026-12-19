// GET /api/recommendations and GET /api/meta.
//
// Location is used only to rank this response. It is never stored or logged
// (docs/DECISIONS.md D-012). Without location, the app passes an area slug.

import { Request, Response } from 'express';
import { fail, handler, queryNumber, queryString, requireUserId } from '../utils/http.util';
import { isInServiceArea, isValidLatLng, LatLng } from '../utils/geo.util';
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
  const areaSlug = queryString(req, 'area');
  const lat = queryNumber(req, 'lat');
  const lng = queryNumber(req, 'lng');
  if (areaSlug) {
    const area = (await findArea(areaSlug)) ?? fail(400, 'UNKNOWN_AREA', 'Unknown area');
    anchor = { lat: area.latitude, lng: area.longitude };
    anchorLabel = area.name;
    anchorKind = 'area';
  } else if (lat !== null && lng !== null) {
    if (!isValidLatLng(lat, lng)) fail(400, 'INVALID_LOCATION', 'lat/lng out of range');
    anchor = { lat, lng };
    anchorLabel = 'Near you';
    anchorKind = 'location';
    // Traveling: say so plainly instead of returning bars 300 miles away.
    if (!isInServiceArea(anchor)) {
      return res.json({ requestId: null, anchor: { kind: anchorKind, label: anchorLabel, outsideServiceArea: true }, items: [] });
    }
  } else {
    return fail(400, 'ANCHOR_REQUIRED', 'Send lat/lng or an area');
  }

  const result = await recommend({ userId, mode, anchor, vibe, limit, at: new Date() });
  res.json({
    requestId: result.requestId,
    anchor: { kind: anchorKind, label: anchorLabel, latitude: anchor.lat, longitude: anchor.lng, outsideServiceArea: false },
    generatedAt: new Date().toISOString(),
    items: result.items,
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
