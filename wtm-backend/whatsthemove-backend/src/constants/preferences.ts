// ============================================================================
// PREFERENCE QUESTION SCHEMA (Phase 2 — recommendation engine)
// ============================================================================
// Source of truth for the 10 bar preference questions (Q1–Q10 in
// RECOMMENDATION_SPEC.md §2.1). Each question id maps to its allowed answer
// option ids. UserPreference.responses must be a complete object keyed by
// these question ids with values drawn from the matching answer set.

export const PREFERENCE_QUESTIONS = {
  q1:  ['dive_bar', 'cocktail_lounge', 'sports_bar', 'rooftop', 'wine_bar'],
  q2:  ['quiet', 'moderate_buzz', 'loud'],
  q3:  ['very', 'somewhat', 'not_at_all'],
  q4:  ['beer', 'cocktails', 'wine', 'shots', 'non_alcoholic'],
  q5:  ['happy_hour', '8_to_10pm', 'late_night'],
  q6:  ['intimate', 'medium', 'packed'],
  q7:  ['dj_electronic', 'live_band', 'jukebox_playlist', 'no_music'],
  q8:  ['must_have', 'nice_to_have', 'dont_care'],
  q9:  ['walking_distance', 'short_ride', 'anywhere'],
  q10: ['essential', 'nice_to_have', 'prefer_none'],
} as const;

export type PreferenceQuestionId = keyof typeof PREFERENCE_QUESTIONS;

export const PREFERENCE_QUESTION_IDS = Object.keys(PREFERENCE_QUESTIONS) as PreferenceQuestionId[];

export interface PreferenceValidationResult {
  valid: boolean;
  errors: string[];
}

/**
 * Validates a `responses` payload from the client. Requires:
 *  - object shape (not array, not null)
 *  - exactly the 10 question ids q1..q10 (no missing, no extras)
 *  - each value is a string in the allowed answer set for that question
 */
export function validatePreferenceResponses(responses: unknown): PreferenceValidationResult {
  const errors: string[] = [];

  if (!responses || typeof responses !== 'object' || Array.isArray(responses)) {
    return { valid: false, errors: ['responses must be an object'] };
  }

  const obj = responses as Record<string, unknown>;

  for (const qid of PREFERENCE_QUESTION_IDS) {
    if (!(qid in obj)) {
      errors.push(`missing answer for ${qid}`);
    }
  }

  for (const key of Object.keys(obj)) {
    if (!(key in PREFERENCE_QUESTIONS)) {
      errors.push(`unknown question id: ${key}`);
    }
  }

  for (const qid of PREFERENCE_QUESTION_IDS) {
    if (!(qid in obj)) continue;
    const answer = obj[qid];
    const validAnswers = PREFERENCE_QUESTIONS[qid] as readonly string[];
    if (typeof answer !== 'string' || !validAnswers.includes(answer)) {
      errors.push(`invalid answer for ${qid}: expected one of ${validAnswers.join(', ')}`);
    }
  }

  return { valid: errors.length === 0, errors };
}
