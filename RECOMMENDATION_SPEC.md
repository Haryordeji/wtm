# BarFinder — Recommendation Algorithm Specification

## 1. Overview

BarFinder recommends bars to users based on three weighted signals:

| Component | Weight | Description |
|---|---|---|
| **Social Signal** | 60% | How many of your friends (and friends-of-friends) are currently at the bar |
| **Crowd Affinity** | 30% | How demographically similar you are to the people currently at the bar |
| **Bar Profile Match** | 10% | How well the bar's "taste profile" (derived from its fans) matches yours |

The final recommendation score for user **U** at bar **B** is:

```
Score(U, B) = 0.60 × S_social(U, B)
            + 0.30 × S_crowd(U, B)
            + 0.10 × S_barfit(U, B)
```

Each component is normalized to [0, 1]. Bars are ranked by descending score.

---

## 2. Data Model

### 2.1 User Profile

Each user has the following stored data:

**Demographics (categorical):**
- `age_bucket` — derived from birthdate, bucketed: `21-24`, `25-29`, `30-34`, `35-39`, `40+`
- `university` — e.g., "Princeton", "Duke", "None"
- `high_school` — e.g., "Phillips Exeter", "Local Public HS #42"
- `employer` — current job/company, e.g., "Goldman Sachs", "Google"
- `neighborhood` — where they live, e.g., "East Village", "Williamsburg"

**Bar Preference Questions (10 multiple-choice questions):**
Each question has 3–5 answer options. The user picks exactly one per question. Examples:

| # | Question | Options |
|---|----------|---------|
| Q1 | What vibe do you prefer? | Dive bar · Cocktail lounge · Sports bar · Rooftop · Wine bar |
| Q2 | Ideal noise level? | Quiet enough to talk · Moderate buzz · Loud and energetic |
| Q3 | How important is the food menu? | Very · Somewhat · Not at all |
| Q4 | Preferred drink type? | Beer · Cocktails · Wine · Shots · Non-alcoholic |
| Q5 | When do you usually go out? | Happy hour · 8–10pm · Late night (10pm+) |
| Q6 | Preferred crowd size? | Intimate (<30) · Medium (30–80) · Packed (80+) |
| Q7 | Music preference at a bar? | DJ/Electronic · Live band · Jukebox/Curated playlist · No music |
| Q8 | Do you prefer outdoor seating? | Must have · Nice to have · Don't care |
| Q9 | How far will you travel for a bar? | Walking distance · Short ride · Anywhere in the city |
| Q10 | How important are TVs/sports screens? | Essential · Nice to have · Prefer none |

Stored as: `preferences: dict[str, str]` — maps question ID → chosen answer.

**Top 5 Favorite Bars (ranked):**
`favorite_bars: list[BarID]` — ordered from #1 (most favorite) to #5.

**Friend Connections:**
Bidirectional (undirected graph). If A friends B, both see each other as friends.

### 2.2 Bar Entity

- `bar_id` — unique identifier
- `name`, `location` (lat/lng), `address`
- `fans` — derived: set of users who listed this bar in their top 5
- `fan_profiles` — precomputed aggregate profile of fans (see §5)

### 2.3 Presence / Check-In

Determined by GPS. A user is "at" a bar if their device location is within a geofence radius (e.g., 50 meters) of the bar's coordinates. Presence is ephemeral — it expires after the user leaves the geofence (with a configurable grace period, e.g., 15 minutes).

```
active_presence: { user_id, bar_id, entered_at, last_seen_at }
```

---

## 3. Component 1 — Social Signal (60%)

### 3.1 Goal

Answer: "How many people I know are at this bar right now?"

### 3.2 Connection Degree Weights

| Degree | Relationship | Weight |
|--------|-------------|--------|
| 1st | Direct friend | 1.00 |
| 2nd | Friend of friend | 0.40 |
| 3rd | Friend of friend of friend | 0.15 |

### 3.3 Computation

Let `P(B)` = set of users currently present at bar B.

For each person `p ∈ P(B)`, determine the shortest-path distance `d(U, p)` in the friendship graph:

- If `d = 1` → weight `w = 1.00`
- If `d = 2` → weight `w = 0.40`
- If `d = 3` → weight `w = 0.15`
- If `d > 3` or no path → weight `w = 0`

Compute the raw social score:

```
raw_social(U, B) = Σ w(d(U, p))  for all p ∈ P(B), p ≠ U
```

### 3.4 Normalization

We use a saturating function so that the score approaches 1.0 asymptotically. This provides diminishing returns — having 3 close friends at a bar is a strong signal, but 30 shouldn't be 10× stronger.

```
S_social(U, B) = 1 − exp(−raw_social / τ)
```

Where `τ` (tau) is a tuning parameter controlling the saturation rate. Recommended starting value: **τ = 3.0**.

Behavior at τ = 3.0:
- 1 direct friend → raw = 1.0 → S = 0.28
- 2 direct friends → raw = 2.0 → S = 0.49
- 3 direct friends → raw = 3.0 → S = 0.63
- 5 direct friends → raw = 5.0 → S = 0.81
- 1 direct + 3 second-degree → raw = 2.2 → S = 0.52

### 3.5 Graph Traversal

For efficiency, we don't run full BFS for every (user, bar) pair. Instead:

1. Precompute `friends_1(U)` = direct friends of U.
2. `friends_2(U)` = ∪ friends_1(f) for f ∈ friends_1(U), minus U and friends_1(U).
3. `friends_3(U)` = ∪ friends_1(f) for f ∈ friends_2(U), minus U, friends_1, friends_2.
4. For each bar B, intersect `P(B)` with each friend tier.

Caching strategy: recompute friend tiers when the friend graph changes (add/remove), not per request.

---

## 4. Component 2 — Crowd Affinity (30%)

### 4.1 Goal

Answer: "How likely am I to get along with the people at this bar, based on demographic similarity?"

### 4.2 Global Affinity Matrices

For each demographic field `f` ∈ {`age_bucket`, `university`, `high_school`, `employer`, `neighborhood`}, we build a global affinity matrix `M_f`.

**Construction:**

1. Take every friendship edge (A, B) in the entire app.
2. For each edge, record two observations: `(A.f, B.f)` and `(B.f, A.f)`.
3. Build a co-occurrence count matrix `C_f[x][y]` = number of times a user with value `x` is friends with a user with value `y`.
4. Row-normalize to get probabilities:

```
M_f[x][y] = C_f[x][y] / Σ_z C_f[x][z]
```

This gives: **"Given that I have value x for field f, what proportion of my friends have value y?"**

**Example — University Affinity Matrix:**

|  | Princeton | Duke | NYU | Other |
|---|---|---|---|---|
| **Princeton** | 0.45 | 0.15 | 0.12 | 0.28 |
| **Duke** | 0.12 | 0.40 | 0.10 | 0.38 |
| **NYU** | 0.08 | 0.07 | 0.50 | 0.35 |

Reading: "45% of Princeton users' friends also went to Princeton."

### 4.3 Pairwise Affinity Between Two Users

For users U and V:

```
affinity(U, V) = (1/|F|) × Σ M_f[U.f][V.f]   for each demographic field f ∈ F
```

Where `|F|` = number of demographic fields (5).

This is the average probability that a person like U would be friends with a person like V across all demographic dimensions.

### 4.4 Crowd Score

Let `P(B)` = set of users at bar B (excluding U).

```
S_crowd(U, B) = (1 / |P(B)|) × Σ affinity(U, p)   for all p ∈ P(B)
```

If `|P(B)| = 0` (no one at the bar), `S_crowd = 0`.

### 4.5 Handling Sparse Data

- If a demographic value has fewer than `MIN_EDGES` (e.g., 10) friendship edges, we fall back to a uniform prior (all values equally likely). This avoids noisy estimates from tiny sample sizes.
- Affinity matrices are recomputed on a batch schedule (e.g., nightly) since the friendship graph changes slowly.

---

## 5. Component 3 — Bar Profile Match (10%)

### 5.1 Goal

Answer: "Is this bar the *kind* of bar I tend to like?"

This component is entirely independent of who is currently at the bar. It compares the user's profile against the aggregate profile of the bar's biggest fans.

### 5.2 Who Are a Bar's "Fans"?

A bar's fans are all users who ranked it in their top 5 favorite bars. Optionally, we weight by rank:

| Rank | Weight |
|------|--------|
| #1 favorite | 1.00 |
| #2 | 0.80 |
| #3 | 0.60 |
| #4 | 0.40 |
| #5 | 0.20 |

### 5.3 Bar Taste Profile — Preference Distribution

For each of the 10 preference questions, compute the **weighted distribution** of answers among the bar's fans.

Example for Tommy's Bar, Q1 ("What vibe do you prefer?"):

| Answer | Weighted Count | Distribution |
|--------|---------------|--------------|
| Dive bar | 12.4 | 0.52 |
| Cocktail lounge | 4.8 | 0.20 |
| Sports bar | 3.6 | 0.15 |
| Rooftop | 2.0 | 0.08 |
| Wine bar | 1.2 | 0.05 |

### 5.4 Preference Similarity

For each question `q`, the user chose answer `a_U`. The bar's fan distribution gives a probability `D_B(q, a_U)` — the proportion of fans who chose the same answer.

```
pref_sim(U, B) = (1/10) × Σ D_B(q, a_U)   for q = 1..10
```

Intuition: if 52% of Tommy's Bar fans said "Dive bar" and so did you, your Q1 match is 0.52. If only 5% said your answer, your match is 0.05.

### 5.5 Bar Demographic Profile

Similarly, compute the demographic distribution of bar B's fans and use the affinity matrices:

For each demographic field `f`, build the weighted distribution of fan values. Then:

```
demo_sim(U, B) = (1/|F|) × Σ_f  Σ_y  D_B(f, y) × M_f[U.f][y]
```

This asks: "Given my demographic profile, how likely am I to be friends with a randomly drawn fan of this bar?"

### 5.6 Combined Bar Fit Score

```
S_barfit(U, B) = 0.50 × pref_sim(U, B) + 0.50 × demo_sim(U, B)
```

The 50/50 split within this component gives equal weight to taste preferences and demographic similarity to fans. This sub-weighting is tunable.

### 5.7 Cold Bar Problem

If a bar has very few fans (< 5 users ranked it in their top 5), the profile is unreliable. In this case:
- Fall back to `S_barfit = 0.5` (neutral score).
- Or, if geo-tagged preference data exists, use nearby bars' profiles as a proxy.

---

## 6. Final Score Assembly

```
Score(U, B) = 0.60 × S_social(U, B)
            + 0.30 × S_crowd(U, B)
            + 0.10 × S_barfit(U, B)
```

### 6.1 Output

Return a ranked list of bars sorted by `Score` descending. For the user-facing UI, we might show:
- The score (or a 1–5 star mapping)
- "3 friends here" / "12 people from your network here"
- "Popular with people like you"
- "Matches your vibe"

### 6.2 Edge Cases

| Scenario | Handling |
|---|---|
| No one at any bar | S_social = 0, S_crowd = 0 everywhere; ranking falls back to S_barfit only |
| User has no friends | S_social = 0 everywhere; ranking driven by S_crowd + S_barfit |
| New user (no preferences filled) | Prompt to complete profile; use only S_social in the interim |
| New bar (no fans) | S_barfit = 0.5 (neutral); rely on S_social + S_crowd |
| User is already at a bar | Exclude that bar from recommendations (or flag it differently) |

---

## 7. Computational Considerations

### 7.1 What Can Be Precomputed

| Data | Frequency | Trigger |
|---|---|---|
| Affinity matrices `M_f` | Nightly batch | Friendship graph changes |
| Friend tiers (1st/2nd/3rd) per user | On friend add/remove | Graph mutation |
| Bar fan profiles (preference + demographic distributions) | Nightly batch | User changes favorites |

### 7.2 What Must Be Real-Time

| Data | Reason |
|---|---|
| `P(B)` — who is at bar B right now | GPS presence is ephemeral |
| `S_social(U, B)` | Depends on current presence |
| `S_crowd(U, B)` | Depends on current presence |

### 7.3 Scaling Notes

- Friend-tier intersection with bar presence is O(|friends| × |bars|) — manageable with caching.
- Affinity matrix lookup is O(1) per field per pair.
- Crowd score is O(|P(B)| × |fields|) per bar — scales linearly with bar occupancy.
- For a city with ~500 bars and ~50k users, this is very tractable.

---

## 8. Tunable Parameters Summary

| Parameter | Default | Description |
|---|---|---|
| `W_SOCIAL` | 0.60 | Weight for social signal |
| `W_CROWD` | 0.30 | Weight for crowd affinity |
| `W_BARFIT` | 0.10 | Weight for bar profile match |
| `TAU` | 3.0 | Saturation rate for social signal |
| `DEGREE_WEIGHTS` | [1.0, 0.4, 0.15] | Weights for 1st/2nd/3rd degree connections |
| `RANK_WEIGHTS` | [1.0, 0.8, 0.6, 0.4, 0.2] | Weights for favorite bar rank #1–#5 |
| `BARFIT_PREF_WEIGHT` | 0.50 | Within barfit: weight for preference similarity |
| `BARFIT_DEMO_WEIGHT` | 0.50 | Within barfit: weight for demographic similarity |
| `MIN_EDGES_THRESHOLD` | 10 | Min friendship edges before trusting affinity data |
| `MIN_FANS_THRESHOLD` | 5 | Min fans before trusting bar profile |
| `GEOFENCE_RADIUS_M` | 50 | Meters for GPS presence detection |
| `PRESENCE_GRACE_MIN` | 15 | Minutes after leaving geofence before check-out |
