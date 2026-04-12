import prisma from '../utils/prisma.util';
import {
  DEMO_FIELDS,
  DemoField,
  MIN_EDGES_THRESHOLD,
} from '../constants/recommendation';
import { invalidateAffinityCache } from '../services/crowd-affinity.service';

// ============================================================================
// Affinity Matrix Builder (spec §4.2, §4.5)
//
// For each demographic field f ∈ DEMO_FIELDS, walks every accepted friendship
// edge and builds a row-normalized co-occurrence matrix
//
//   M_f[x][y] = P(friend has y | I have x) = C_f[x][y] / Σ_z C_f[x][z]
//
// Rows whose total observed edges < MIN_EDGES_THRESHOLD are rewritten as a
// uniform distribution over all observed values in that field, so a user
// with a rare value gets a neutral signal instead of a noisy one.
//
// Each field is upserted into `AffinityMatrix` as a single JSON row.
// ============================================================================

export interface AffinityMatrixData {
  field: string;
  // All distinct values observed for this field across the edge set.
  values: string[];
  // Row-normalized probabilities. rows[x][y] = M_f[x][y].
  // Sparse rows (rowTotal < MIN_EDGES_THRESHOLD) have been rewritten as
  // uniform 1/|values| across all observed values.
  rows: Record<string, Record<string, number>>;
  // Debug metadata — not used at query time.
  rowTotals: Record<string, number>;
  sparseRows: string[];
  edgeCount: number;
}

// Spec bucketing: 21-24, 25-29, 30-34, 35-39, 40+.
// Registration gates users to 18+, so pre-21 ages get folded into the
// youngest bucket rather than dropped — keeps the matrix dense.
export function ageBucket(age: number): string {
  if (age < 25) return '21-24';
  if (age < 30) return '25-29';
  if (age < 35) return '30-34';
  if (age < 40) return '35-39';
  return '40+';
}

type UserDemo = {
  ageBucket: string | null;
  university: string | null;
  highSchool: string | null;
  employer: string | null;
  neighborhood: string | null;
};

function userDemo(u: {
  age: number;
  college: string | null;
  highSchool: string | null;
  employer: string | null;
  neighborhood: string | null;
}): UserDemo {
  return {
    ageBucket: ageBucket(u.age),
    university: u.college || null,
    highSchool: u.highSchool || null,
    employer: u.employer || null,
    neighborhood: u.neighborhood || null,
  };
}

export async function buildAffinityMatrices(): Promise<AffinityMatrixData[]> {
  // Pull every accepted edge plus enough of each endpoint to derive demographics.
  const edges = await prisma.friendship.findMany({
    where: { status: 'accepted' },
    include: {
      requester: {
        select: {
          id: true, age: true, college: true,
          highSchool: true, employer: true, neighborhood: true,
        },
      },
      addressee: {
        select: {
          id: true, age: true, college: true,
          highSchool: true, employer: true, neighborhood: true,
        },
      },
    },
  });

  console.log(`[affinity] loaded ${edges.length} accepted friendship edges`);

  // Per-field co-occurrence counts. `counts[field][x][y]` is the number of
  // ordered observations where the "from" user has value x and their friend
  // has value y. Each undirected edge contributes two observations: (A,B)
  // and (B,A), so the resulting matrix is symmetric in expectation but not
  // exactly (the row normalization later relies on this).
  const counts: Record<DemoField, Record<string, Record<string, number>>> = {
    ageBucket: {},
    university: {},
    highSchool: {},
    employer: {},
    neighborhood: {},
  };
  const valueSets: Record<DemoField, Set<string>> = {
    ageBucket: new Set(),
    university: new Set(),
    highSchool: new Set(),
    employer: new Set(),
    neighborhood: new Set(),
  };
  const fieldEdgeCounts: Record<DemoField, number> = {
    ageBucket: 0,
    university: 0,
    highSchool: 0,
    employer: 0,
    neighborhood: 0,
  };

  const bump = (field: DemoField, x: string, y: string) => {
    valueSets[field].add(x);
    valueSets[field].add(y);
    if (!counts[field][x]) counts[field][x] = {};
    counts[field][x][y] = (counts[field][x][y] || 0) + 1;
    fieldEdgeCounts[field] += 1;
  };

  for (const edge of edges) {
    const a = userDemo(edge.requester);
    const b = userDemo(edge.addressee);
    for (const field of DEMO_FIELDS) {
      const av = a[field];
      const bv = b[field];
      // Skip field for this edge when either side is missing the value —
      // prevents `null → null` dominating the sparse fields.
      if (!av || !bv) continue;
      bump(field, av, bv);
      bump(field, bv, av);
    }
  }

  // Row-normalize and apply sparse fallback.
  const results: AffinityMatrixData[] = [];
  for (const field of DEMO_FIELDS) {
    const rawRows = counts[field];
    const values = Array.from(valueSets[field]).sort();
    const normalizedRows: Record<string, Record<string, number>> = {};
    const rowTotals: Record<string, number> = {};
    const sparseRows: string[] = [];

    const uniformValue = values.length > 0 ? 1 / values.length : 0;

    for (const x of values) {
      const row = rawRows[x] || {};
      const total = Object.values(row).reduce((s, n) => s + n, 0);
      rowTotals[x] = total;

      if (total < MIN_EDGES_THRESHOLD) {
        // Sparse — serve a uniform distribution over all observed values.
        sparseRows.push(x);
        const uniform: Record<string, number> = {};
        for (const y of values) uniform[y] = uniformValue;
        normalizedRows[x] = uniform;
      } else {
        const normalized: Record<string, number> = {};
        for (const [y, c] of Object.entries(row)) {
          normalized[y] = c / total;
        }
        normalizedRows[x] = normalized;
      }
    }

    const matrix: AffinityMatrixData = {
      field,
      values,
      rows: normalizedRows,
      rowTotals,
      sparseRows,
      edgeCount: fieldEdgeCounts[field],
    };

    console.log(
      `[affinity] ${field}: values=${values.length} edges=${fieldEdgeCounts[field]} sparseRows=${sparseRows.length}`
    );

    await prisma.affinityMatrix.upsert({
      where: { field },
      create: { field, data: matrix as unknown as object },
      update: { data: matrix as unknown as object, computedAt: new Date() },
    });

    results.push(matrix);
  }

  // In-memory matrices in the crowd-affinity service are now stale; force
  // a reload on next request.
  invalidateAffinityCache();

  console.log('[affinity] build complete');
  return results;
}

// ============================================================================
// Scheduler — called from server.ts. Runs once on boot (so new deploys have
// matrices immediately) then every 24h. Nightly is plenty for a graph that
// changes on the order of one friendship per user per day.
// ============================================================================
const DAILY_MS = 24 * 60 * 60 * 1000;

export function startAffinityMatrixJob(intervalMs: number = DAILY_MS): NodeJS.Timeout {
  // Fire-and-forget initial run — don't block server startup on it.
  buildAffinityMatrices().catch((err) => {
    console.error('[affinity] initial build failed:', err);
  });
  return setInterval(() => {
    buildAffinityMatrices().catch((err) => {
      console.error('[affinity] scheduled build failed:', err);
    });
  }, intervalMs);
}

// ============================================================================
// CLI entrypoint: `npm run compute:affinity`
// ============================================================================
if (require.main === module) {
  buildAffinityMatrices()
    .then(() => process.exit(0))
    .catch((err) => {
      console.error('[affinity] CLI build failed:', err);
      process.exit(1);
    });
}
