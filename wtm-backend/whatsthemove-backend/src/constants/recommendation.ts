// Top-level component weights for the final score:
//   Score(U, B) = W_SOCIAL·S_social + W_CROWD·S_crowd + W_BARFIT·S_barfit
// Must sum to 1.0. Spec §1.
export const W_SOCIAL = 0.60;
export const W_CROWD = 0.30;
export const W_BARFIT = 0.10;

// Social saturation rate. S_social = 1 - exp(-raw_social / TAU).
// Higher TAU flattens the curve; lower TAU rewards the first friend more.
// Spec §3.4.
export const TAU = 3.0;

// Friendship-graph degree weights for raw_social. Index 0 → 1st degree,
// index 1 → 2nd, index 2 → 3rd. Spec §3.2.
export const DEGREE_WEIGHTS: readonly [number, number, number] = [1.0, 0.4, 0.15];

// Minimum friendship edges a demographic value needs before we trust its
// affinity row. Below this, the row is served as a uniform prior so tiny
// sample sizes don't dominate the score. Spec §4.5.
export const MIN_EDGES_THRESHOLD = 10;

// Demographic fields used by the crowd-affinity matrices. Order matters only
// for debug output — lookups are by name. `university` maps to User.college
// in the current schema; `ageBucket` is derived from User.age at read time.
export const DEMO_FIELDS = [
  'ageBucket',
  'university',
  'highSchool',
  'employer',
  'neighborhood',
] as const;

export type DemoField = (typeof DEMO_FIELDS)[number];
