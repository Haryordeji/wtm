// End-to-end smoke test against a running local server with the demo seed:
//   npm run db:seed -- --demo && npm run dev   (in another terminal)
//   npm run smoke
// Exercises every endpoint family and, above all, the privacy rules: private
// activity, blocks, friends-only plans, anonymous circle counts, and what the
// public vote page can see. Exits non-zero on the first broken expectation.
// It changes demo data (saves, plans, a pick); re-seed to reset.

const BASE = process.env.BASE_URL ?? 'http://localhost:3000';
const PASSWORD = 'wtm-demo-pass';
// Location rides in a header, never the URL (D-012).
const HERE = { 'X-WTM-Location': '40.7265,-73.9840' };
let checks = 0;

function expect(cond: unknown, what: string): asserts cond {
  checks++;
  if (!cond) {
    console.error(`FAIL: ${what}`);
    process.exit(1);
  }
}

async function call(method: string, path: string, token?: string | null, body?: unknown, headers: Record<string, string> = {}) {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: {
      ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...headers,
    },
    body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  });
  const text = await res.text();
  let json: any = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = text;
  }
  return { status: res.status, json };
}

async function login(phone: string) {
  const r = await call('POST', '/api/v1/auth/login', null, { phoneNumber: phone, password: PASSWORD });
  expect(r.status === 200, `login ${phone} -> ${r.status}`);
  return { token: r.json.token as string, id: r.json.user.id as string };
}

const names = (items: any[]) =>
  items.flatMap((i) => [...i.social.going, ...i.social.loved, ...i.social.liked, ...i.social.saved].map((p: any) => p.firstName));

async function main() {
  // --- Auth basics -----------------------------------------------------------
  expect((await call('GET', '/api/v1/recommendations?area=east-village')).status === 401, 'no token -> 401');
  const badJson = await call('POST', '/api/v1/auth/login', null, '{bad json');
  expect(badJson.status === 400 && badJson.json.error.code === 'INVALID_JSON', 'malformed JSON -> 400 INVALID_JSON');
  const huge = await call('POST', '/api/v1/auth/login', null, { phoneNumber: 'x'.repeat(200_000) });
  expect(huge.status === 413 && huge.json.error.code === 'PAYLOAD_TOO_LARGE', 'oversized body -> 413');
  const bad = await call('POST', '/api/v1/auth/login', null, { phoneNumber: '+15550000000', password: 'nope-nope' });
  expect(bad.status === 401 && bad.json.error.code === 'INVALID_CREDENTIALS', 'wrong password -> 401');

  const you = await login('+15550000000');
  const me = await call('GET', '/api/v1/users/me', you.token);
  expect(me.status === 200 && me.json.user.handle === 'demo_you', 'GET /users/me');
  expect(!('phoneNumber' in me.json.user) && !('birthDate' in me.json.user), 'me hides phone and birth date');

  const meta = await call('GET', '/api/v1/meta', you.token);
  expect(meta.json.vibes.length >= 12 && meta.json.areas.length >= 30, 'meta lists vibes and areas');
  const slugs = meta.json.areas.map((a: any) => a.slug);
  expect(new Set(slugs).size === slugs.length, 'area slugs are unique');
  const nul = await call('PATCH', '/api/v1/users/me', you.token, { firstName: 'A\u0000B' });
  expect(nul.status === 400 && nul.json.error.code === 'INVALID_INPUT', 'NUL in a body field -> 400');

  // --- Who's who ------------------------------------------------------------
  const ids: Record<string, string> = {};
  for (const k of ['maya', 'sam', 'leo', 'zoe', 'ivy', 'ava', 'noah']) {
    const r = await call('GET', `/api/v1/users/search?q=demo_${k}`, you.token);
    const hit = r.json.users.find((u: any) => u.handle === `demo_${k}`);
    if (hit) ids[k] = hit.id;
  }
  expect(!ids.ivy, 'blocked user (Ivy) is hidden from search');
  const ivy = await login('+15550000012');
  expect(!(await call('GET', '/api/v1/users/search?q=demo_you', ivy.token)).json.users.length, 'blocker is hidden from the blocked user');
  expect((await call('GET', `/api/v1/users/${you.id}`, ivy.token)).status === 404, 'blocked user cannot open the blocker profile');
  expect((await call('GET', `/api/v1/users/${ivy.id}`, you.token)).status === 404, 'blocker cannot open blocked profile either');

  const friends = await call('GET', '/api/v1/friends', you.token);
  const friendNames = friends.json.friends.map((f: any) => f.user.firstName).sort();
  expect(JSON.stringify(friendNames) === JSON.stringify(['Jordan', 'Leo', 'Maya', 'Priya', 'Sam']), `friends: ${friendNames}`);
  expect(friends.json.incoming.length === 1 && friends.json.incoming[0].user.firstName === 'Ava', 'incoming request from Ava');
  expect(friends.json.outgoing.length === 1 && friends.json.outgoing[0].user.firstName === 'Noah', 'outgoing request to Noah');

  const leo = await call('GET', `/api/v1/users/${ids.leo}`, you.token);
  expect(leo.json.relationship === 'friends' && leo.json.activity === null && leo.json.activityPrivate === true, 'private friend shows no activity');
  const maya = await call('GET', `/api/v1/users/${ids.maya}`, you.token);
  expect(maya.json.activity && maya.json.activity.loved.length > 0, "friend's loved places are visible");
  const zoe = await call('GET', `/api/v1/users/${ids.zoe}`, you.token);
  expect(zoe.json.relationship === 'none' && zoe.json.activity === null, "non-friend's activity is hidden");
  expect(zoe.json.mutualCount >= 1 && zoe.json.mutualFriends.some((p: any) => p.firstName === 'Maya'), 'mutual friend shown (Maya)');

  // --- Recommendations ----------------------------------------------------------
  const recs = await call('GET', '/api/v1/recommendations?limit=20', you.token, undefined, HERE);
  expect(recs.status === 200 && recs.json.items.length > 0, 'tonight returns picks');
  // How many picks can say why depends on the hour (after 4am little is
  // open), so coverage is measured by npm run eval at fixed times. Here: the
  // reasons are well formed, and friends' places explain themselves.
  expect(
    recs.json.items.every((i: any) => i.reasons.every((r: any) => typeof r.kind === 'string' && typeof r.text === 'string' && r.text.length > 0)),
    'reasons are well formed'
  );
  expect(recs.json.items.some((i: any) => i.reasons.some((r: any) => r.kind.startsWith('friends_'))), "a friend's place says so");
  expect(!names(recs.json.items).includes('Leo'), 'private friend never appears in picks');
  expect(!names(recs.json.items).includes('Ivy'), 'blocked user never appears in picks');
  expect(!names(recs.json.items).some((n: string) => ['Zoe', 'Eli', 'Nina', 'Theo'].includes(n)), 'friends of friends are never named');
  expect(recs.json.items.every((i: any) => i.social.circleCount === null || i.social.circleCount >= 3), 'circle counts only at 3+');
  expect(recs.json.items.every((i: any) => i.hours.state !== 'closed'), 'tonight never shows a closed place');
  expect(['live', 'ahead'].includes(recs.json.phase), 'tonight says whether the night is under way');
  expect((recs.json.phase === 'ahead') === (typeof recs.json.notice === 'string'), 'a list for later in the evening says so');
  // Picks the phone says it kept showing with nothing done rotate out (D-035):
  // the first ten lose up to 20%, so the next ones move up among them.
  const shownIds: string[] = recs.json.items.slice(0, 10).map((i: any) => i.venue.id);
  const seen = await call('GET', '/api/v1/recommendations?limit=20', you.token, undefined, { ...HERE, 'X-WTM-Seen': shownIds.map((id) => `${id}:50`).join(',') });
  const order = (r: any) => r.json.items.map((i: any) => i.venue.id).join();
  expect(seen.status === 200 && order(seen) !== order(recs), 'skipped picks the phone reports rotate out');
  const junk = await call('GET', '/api/v1/recommendations?limit=20', you.token, undefined, { ...HERE, 'X-WTM-Seen': 'nope,1:2,:' });
  expect(junk.status === 200 && order(junk) === order(recs), 'a malformed seen header changes nothing');
  // The most the app sends: 100 places (about 4 KB, under Node's 16 KB header limit).
  const full = Array.from({ length: 100 }, (_, i) => `${shownIds[0].slice(0, -3)}${String(i).padStart(3, '0')}:7`).join(',');
  expect((await call('GET', '/api/v1/recommendations', you.token, undefined, { ...HERE, 'X-WTM-Seen': full })).status === 200, 'a full seen header is accepted');
  const browse = await call('GET', '/api/v1/recommendations?area=williamsburg&mode=explore', you.token);
  expect(browse.json.anchor.label === 'Williamsburg' && browse.json.items.length > 0, 'browse an area without location');
  const away = await call('GET', '/api/v1/recommendations', you.token, undefined, { 'X-WTM-Location': '34.05,-118.24' });
  expect(away.json.anchor.outsideServiceArea === true && away.json.items.length === 0, 'outside NYC says so');
  expect(typeof away.json.generatedAt === 'string' && typeof away.json.anchor.latitude === 'number', 'outside NYC keeps the usual shape');
  expect(away.json.phase === null && away.json.notice === null, 'outside NYC has no night');
  const halfLocation = await call('GET', '/api/v1/recommendations', you.token, undefined, { 'X-WTM-Location': ',' });
  expect(halfLocation.status === 400 && halfLocation.json.error.code === 'INVALID_LOCATION', 'an empty location is refused, not read as 0,0');
  expect((await call('GET', '/api/v1/recommendations', you.token)).status === 400, 'no anchor -> 400');
  expect((await call('GET', '/api/v1/recommendations?lat=40.7265&lng=-73.9840', you.token)).status === 400, 'location in the URL is ignored');
  expect((await call('GET', '/api/v1/recommendations', you.token, undefined, { 'X-WTM-Location': 'nope' })).status === 400, 'bad location header -> 400');
  expect(recs.json.items.every((i: any) => !('score' in i)), 'no internal score in responses');
  const status = await call('GET', '/api/v1/status');
  expect(status.status === 200 && typeof status.json.minAppVersion === 'string', 'public status has minAppVersion');

  // --- A venue, and what you do with it ----------------------------------------------
  const pick = recs.json.items.find((i: any) => !i.viewer.saved && !i.viewer.rating) ?? recs.json.items[0];
  const vid = pick.venue.id;
  const detail = await call('GET', `/api/v1/venues/${vid}`, you.token, undefined, HERE);
  expect(detail.status === 200 && detail.json.venue.name === pick.venue.name, 'venue detail');
  expect(detail.json.attribution.includes('OpenStreetMap'), 'detail carries data attribution');
  // A double tap: both taps answer, and it's saved once.
  const saves = await Promise.all([0, 1].map(() => call('PUT', `/api/v1/venues/${vid}/save`, you.token, { surface: 'tonight', requestId: recs.json.requestId })));
  expect(saves.every((r) => r.status === 204), `save, twice at once -> ${saves.map((r) => r.status)}`);
  let lists = await call('GET', '/api/v1/users/me/lists', you.token);
  expect(lists.json.saved.some((s: any) => s.venue.id === vid), 'saved list has it');
  expect((await call('PUT', `/api/v1/venues/${vid}/rating`, you.token, { value: 'loved' })).status === 204, 'rate');
  lists = await call('GET', '/api/v1/users/me/lists', you.token);
  expect(!lists.json.saved.some((s: any) => s.venue.id === vid) && lists.json.been.some((b: any) => b.venue.id === vid), 'rating moves it from saved to been');
  expect((await call('PUT', `/api/v1/venues/${vid}/rating`, you.token, { value: 'great' })).status === 400, 'bad rating -> 400');
  expect((await call('PUT', `/api/v1/venues/${vid}/tags`, you.token, { tags: ['talkable', 'no_cover'] })).status === 204, 'tag');
  expect((await call('PUT', `/api/v1/venues/${vid}/tags`, you.token, { tags: ['free_shots'] })).status === 400, 'unknown tag -> 400');
  const tagged = await call('GET', `/api/v1/venues/${vid}`, you.token, undefined, HERE);
  expect(JSON.stringify(tagged.json.viewer.tags) === '["no_cover","talkable"]', `the venue page returns your own tags (got ${JSON.stringify(tagged.json.viewer.tags)})`);
  expect((await call('DELETE', `/api/v1/venues/${vid}/rating`, you.token)).status === 204, 'remove rating');
  const unrated = await call('GET', `/api/v1/venues/${vid}`, you.token, undefined, HERE);
  expect(unrated.json.viewer.rating === null && unrated.json.viewer.tags.length === 0, "removing a rating removes the tags said with it");
  const unratedTags = await call('PUT', `/api/v1/venues/${vid}/tags`, you.token, { tags: ['talkable'] });
  expect(unratedTags.status === 409 && unratedTags.json.error.code === 'NOT_RATED', `tags for a place with no rating -> 409 NOT_RATED (got ${unratedTags.status})`);
  expect((await call('PUT', `/api/v1/venues/${vid}/tags`, you.token, { tags: [] })).status === 204, 'clearing tags needs no rating');
  expect((await call('PUT', `/api/v1/venues/${vid}/rating`, you.token, { value: 'loved' })).status === 204, 'rate again');
  expect((await call('PUT', `/api/v1/venues/${vid}/tags`, you.token, { tags: ['talkable', 'no_cover'] })).status === 204, 'tag again');
  expect((await call('PUT', `/api/v1/venues/${vid}/dismissal`, you.token, { reason: 'too_far' })).status === 204, 'dismiss');
  const after = await call('GET', '/api/v1/recommendations?limit=50', you.token, undefined, HERE);
  expect(!after.json.items.some((i: any) => i.venue.id === vid), 'dismissed place leaves your picks');
  expect((await call('DELETE', `/api/v1/venues/${vid}/dismissal`, you.token)).status === 204, 'undismiss');
  expect((await call('POST', `/api/v1/venues/${vid}/reports`, you.token, { kind: 'wrong_hours' })).status === 204, 'report');
  expect((await call('GET', '/api/v1/venues/00000000-0000-0000-0000-000000000000', you.token)).status === 404, 'unknown venue -> 404');
  const search = await call('GET', '/api/v1/venues/search?q=bar', you.token, undefined, HERE);
  expect(search.json.venues.length > 0, 'venue search');
  const nulQuery = await call('GET', '/api/v1/venues/search?q=ba%00r', you.token, undefined, HERE);
  expect(nulQuery.status === 400 && nulQuery.json.error.code === 'INVALID_INPUT', 'NUL in a query -> 400');

  // --- Plans: friends only -------------------------------------------------------
  const plan = await call('POST', '/api/v1/plans', you.token, { venueId: vid, note: 'after dinner' });
  expect(plan.status === 201 && plan.json.plan.isMine, 'create plan');
  const mayaLogin = await login('+15550000001');
  const mayaPlans = await call('GET', '/api/v1/plans', mayaLogin.token);
  expect(mayaPlans.json.plans.some((p: any) => p.id === plan.json.plan.id), 'a friend sees my plan');
  const mayaView = await call('GET', `/api/v1/venues/${vid}`, mayaLogin.token, undefined, HERE);
  expect(mayaView.status === 200 && mayaView.json.viewer.tags.length === 0, "a friend's venue page never carries my tags as theirs");
  const zoeLogin = await login('+15550000008');
  const zoePlans = await call('GET', '/api/v1/plans', zoeLogin.token);
  expect(!zoePlans.json.plans.some((p: any) => p.id === plan.json.plan.id), 'a non-friend does not see my plan');
  expect((await call('POST', `/api/v1/plans/${plan.json.plan.id}/join`, zoeLogin.token)).status === 404, 'a non-friend cannot join');
  expect((await call('POST', `/api/v1/plans/${plan.json.plan.id}/join`, mayaLogin.token)).status === 204, 'a friend joins');
  const myPlans = await call('GET', '/api/v1/plans', you.token);
  const mine = myPlans.json.plans.find((p: any) => p.id === plan.json.plan.id);
  expect(mine.joined.some((p: any) => p.firstName === 'Maya'), 'I see who joined');
  // One commitment per night (D-026), held by the server whatever the client does.
  const commitments = async (token: string) =>
    (await call('GET', '/api/v1/plans', token)).json.plans.filter((p: any) => p.isMine || p.viewerJoined);
  const mayaIn = await commitments(mayaLogin.token);
  expect(mayaIn.length === 1 && mayaIn[0].id === plan.json.plan.id, 'joining a plan replaces your other plans tonight');
  const mayaOwn = await call('POST', '/api/v1/plans', mayaLogin.token, { venueId: vid });
  const mayaMine = await commitments(mayaLogin.token);
  expect(mayaOwn.status === 201 && mayaMine.length === 1 && mayaMine[0].isMine, 'making a plan replaces a join');
  await call('DELETE', `/api/v1/plans/${mayaOwn.json.plan.id}`, mayaLogin.token);
  expect((await call('POST', `/api/v1/plans/${plan.json.plan.id}/join`, mayaLogin.token)).status === 204, 'a friend joins again');
  const mayaRecs = await call('GET', '/api/v1/recommendations?limit=50', mayaLogin.token, undefined, HERE);
  const mine2 = mayaRecs.json.items.find((i: any) => i.venue.id === vid);
  expect(!mine2 || mine2.social.going.some((p: any) => p.firstName === 'Alex'), "a friend's plan shows as going");

  // --- Circle --------------------------------------------------------------------
  const circle = await call('GET', '/api/v1/circle', you.token, undefined, HERE);
  expect(circle.status === 200 && circle.json.plans.length >= 2, 'circle has tonight plans');
  expect(circle.json.favorites.length > 0 && circle.json.incomingRequestCount === 1, 'circle has friends favorites and a request count');
  expect(!names(circle.json.favorites).includes('Leo'), 'private friend absent from circle favorites');
  const fav = circle.json.favorites[0].venue.id;
  expect((await call('PUT', `/api/v1/venues/${fav}/dismissal`, you.token, { reason: 'too_far' })).status === 204, 'dismiss a circle favorite');
  const circleAfter = await call('GET', '/api/v1/circle', you.token, undefined, HERE);
  expect(!circleAfter.json.favorites.some((i: any) => i.venue.id === fav), 'a dismissed place leaves circle favorites');
  expect((await call('DELETE', `/api/v1/venues/${fav}/dismissal`, you.token)).status === 204, 'undismiss it');

  // --- Group pick, including the public page ---------------------------------------
  // Maya and Sam are both my friends but not each other's (D-015).
  const gp = await call('POST', '/api/v1/picks', you.token, { area: 'east-village', memberIds: [ids.maya, ids.sam, ids.zoe], title: 'Friday' });
  expect(gp.status === 201 && gp.json.pick.options.length === 3, `create pick -> ${gp.status}`);
  expect(gp.json.pick.memberCount === 3, 'non-friends are not added to a pick (Zoe dropped)');
  expect(gp.json.pick.waitingOn.includes('Maya') && gp.json.pick.waitingOn.includes('Sam'), 'the organizer sees every member by name');
  const samLogin = await login('+15550000002');
  const samView = await call('GET', `/api/v1/picks/${gp.json.pick.id}`, samLogin.token);
  expect(samView.status === 200 && !samView.json.pick.waitingOn.includes('Maya') && samView.json.pick.otherWaitingCount === 1, 'a member not friends with another sees a count, not a name');
  const token = gp.json.pick.token;
  const pub = await call('GET', `/api/v1/public/picks/${token}`);
  expect(pub.status === 200 && pub.json.pick.id === undefined, 'public view has no internal id');
  const pubText = JSON.stringify(pub.json);
  expect(!/loved it|wants to go|is going/.test(pubText), 'public view has no personal reasons');
  expect(!pubText.includes(you.id) && !pubText.includes(ids.maya), 'public view has no user ids');
  const opt = pub.json.pick.options[1].id;
  const guest = await call('POST', `/api/v1/public/picks/${token}/vote`, null, { optionId: opt, name: 'Jess' });
  expect(guest.status === 200 && guest.json.guestKey && guest.json.pick.myVoteOptionId === opt, 'guest votes');
  const again = await call('POST', `/api/v1/public/picks/${token}/vote`, null, { optionId: pub.json.pick.options[0].id, name: 'Jess' }, { 'X-Guest-Key': guest.json.guestKey });
  expect(again.json.pick.options[0].voters.includes('Jess') && !again.json.pick.options[1].voters.includes('Jess'), 'guest changes vote');
  expect((await call('POST', `/api/v1/picks/${gp.json.pick.id}/vote`, mayaLogin.token, { optionId: opt })).status === 200, 'member votes in app');
  const voted = (view: any) => view.json.pick.options.find((o: any) => o.id === opt);
  const samAfter = voted(await call('GET', `/api/v1/picks/${gp.json.pick.id}`, samLogin.token));
  expect(!samAfter.voters.includes('Maya') && samAfter.otherVoterCount === 1 && samAfter.voteCount === 1, "a friend of a friend's vote is counted, not named");
  const youAfter = voted(await call('GET', `/api/v1/picks/${gp.json.pick.id}`, you.token));
  expect(youAfter.voters.includes('Maya') && youAfter.otherVoterCount === 0, 'the organizer sees who voted');
  const pubAfter = await call('GET', `/api/v1/public/picks/${token}`);
  const pubVoters = pubAfter.json.pick.options.flatMap((o: any) => o.voters);
  expect(!pubVoters.includes('Maya') && voted(pubAfter).otherVoterCount === 1 && pubVoters.includes('Jess'), 'public page names guests only, counts members');
  expect((await call('POST', `/api/v1/picks/${gp.json.pick.id}/vote`, zoeLogin.token, { optionId: opt })).status === 404, 'outsider cannot vote in app');
  expect((await call('POST', `/api/v1/picks/${gp.json.pick.id}/lock`, mayaLogin.token, { optionId: opt })).status === 403, 'only the organizer locks');
  const lock = await call('POST', `/api/v1/picks/${gp.json.pick.id}/lock`, you.token, { optionId: opt });
  expect(lock.status === 200 && lock.json.pick.status === 'locked', 'organizer locks');
  const plansNow = await call('GET', '/api/v1/plans', you.token);
  const lockedPlan = plansNow.json.plans.find((p: any) => p.isMine);
  expect(lockedPlan && lockedPlan.joined.length === 0 && lock.json.pick.plan?.id === lockedPlan.id && lock.json.pick.plan.viewerIn, 'locking makes it my plan and signs nobody else up');
  const mayaLocked = await call('GET', `/api/v1/picks/${gp.json.pick.id}`, mayaLogin.token);
  expect(mayaLocked.json.pick.plan?.id === lockedPlan.id && mayaLocked.json.pick.plan.viewerIn === false && mayaLocked.json.pick.planEnded === false, 'a voter is offered the plan, not put on it');
  expect((await call('POST', `/api/v1/plans/${lockedPlan.id}/join`, mayaLogin.token)).status === 204, 'a voter joins from the vote');
  expect((await call('GET', `/api/v1/picks/${gp.json.pick.id}`, mayaLogin.token)).json.pick.plan?.viewerIn === true, 'the vote shows they are in');
  const pubLocked = await call('GET', `/api/v1/public/picks/${token}`);
  expect(pubLocked.json.pick.status === 'locked' && pubLocked.json.pick.planEnded === false && !('plan' in pubLocked.json.pick), 'public page shows locked, without the plan');
  expect((await call('POST', `/api/v1/public/picks/${token}/vote`, null, { optionId: opt, name: 'Late' })).status === 409, 'no votes after lock');
  const page = await fetch(`${BASE}/p/${token}`);
  expect(page.status === 200 && (await page.text()).includes('Where are we going tonight?'), 'vote page renders');

  // "Near me": the vote meets in the nearest neighborhood, and only that is kept (D-012).
  const inBody = await call('POST', '/api/v1/picks', you.token, { latitude: 40.7265, longitude: -73.9815, memberIds: [] });
  expect(inBody.status === 400 && inBody.json.error.code === 'ANCHOR_REQUIRED', 'coordinates in a body are ignored');
  const near = await call('POST', '/api/v1/picks', you.token, { memberIds: [] }, { 'X-WTM-Location': '40.7265,-73.9815' });
  expect(near.status === 201 && meta.json.areas.some((a: any) => a.name === near.json.pick.anchorLabel), `near me meets in a neighborhood -> ${near.status} ${near.json.pick?.anchorLabel}`);
  // Taps at once: two swaps bring in two different places, and one lock wins.
  const [o0, o1] = near.json.pick.options.map((o: any) => o.id);
  const swaps = await Promise.all([o0, o1].map((optionId) => call('POST', `/api/v1/picks/${near.json.pick.id}/reroll`, you.token, { optionId })));
  const swapped = await call('GET', `/api/v1/picks/${near.json.pick.id}`, you.token);
  expect(swaps.every((r) => r.status === 200) && new Set(swapped.json.pick.options.map((o: any) => o.venue.id)).size === 3, `two swaps at once bring two different places -> ${swaps.map((r) => r.status)}`);
  // Both votes are around the East Village: lock two options that aren't the
  // first vote's place, so whichever wins replaces that plan.
  const [l0, l1] = swapped.json.pick.options.filter((o: any) => o.venue.id !== lockedPlan.venue.id).map((o: any) => o.id);
  const locks = await Promise.all([l0, l1].map((optionId) => call('POST', `/api/v1/picks/${near.json.pick.id}/lock`, you.token, { optionId })));
  expect(locks.map((r) => r.status).sort().join() === '200,409', `two locks at once: one wins -> ${locks.map((r) => r.status)}`);
  // That lock replaced the plan the first vote became: its result is off, and
  // members and link voters are told, never where the organizer went instead.
  const offForMaya = (await call('GET', `/api/v1/picks/${gp.json.pick.id}`, mayaLogin.token)).json.pick;
  expect(offForMaya.status === 'locked' && offForMaya.plan === null && offForMaya.planEnded === true, 'a vote whose plan changed says so');
  const offPublic = (await call('GET', `/api/v1/public/picks/${token}`)).json.pick;
  expect(offPublic.planEnded === true && !('plan' in offPublic), 'the vote page says it is off, without the new plan');
  const nowOn = (await call('GET', `/api/v1/picks/${near.json.pick.id}`, you.token)).json.pick;
  expect(nowOn.planEnded === false && nowOn.plan?.viewerIn === true, 'the vote locked last is the plan');

  // --- Events ------------------------------------------------------------------------
  const ev = await call('POST', '/api/v1/events', you.token, { events: [{ type: 'impression', venueId: vid, surface: 'tonight', requestId: recs.json.requestId, position: 0 }, { type: 'save' }] });
  expect(ev.status === 202 && ev.json.accepted === 1, 'events accept client types only');

  // --- Sign-up rules and account deletion --------------------------------------------
  const phone = `+1555${String(Date.now()).slice(-7)}`;
  const young = await call('POST', '/api/v1/auth/register', null, { phoneNumber: phone, password: 'longenough', handle: `smoke_${Date.now() % 1e6}`, firstName: 'Kid', lastName: 'Test', birthDate: '2010-01-01' });
  expect(young.status === 403 && young.json.error.code === 'UNDERAGE', 'under 21 refused');
  for (const birthDate of ['2999-01-01', '1995-02-30']) {
    const r = await call('POST', '/api/v1/auth/register', null, { phoneNumber: phone, password: 'longenough', handle: `smoke_${Date.now() % 1e6}`, firstName: 'Odd', lastName: 'Test', birthDate });
    expect(r.status === 400 && r.json.error.code === 'INVALID_BIRTH_DATE', `birth date ${birthDate} -> 400 (got ${r.status} ${r.json?.error?.code})`);
  }
  const handle = `Smoke_${Date.now() % 1e6}`;
  const reg = await call('POST', '/api/v1/auth/register', null, { phoneNumber: phone, password: 'longenough', handle, firstName: 'Temp', lastName: 'Test', birthDate: '1995-03-03' });
  expect(reg.status === 201 && reg.json.token, 'register');
  expect(reg.json.user.handle === handle.toLowerCase(), 'handles are stored lowercase');
  // Three taps on "Add" at once: one request, and every tap gets an answer.
  const taps = await Promise.all([0, 1, 2].map(() => call('POST', '/api/v1/friends/requests', reg.json.token, { userId: ids.zoe })));
  expect(taps.every((t) => t.status === 200 || t.status === 201) && new Set(taps.map((t) => t.json.friendshipId)).size === 1, 'simultaneous friend requests make one request');
  expect((await call('GET', '/api/v1/friends', reg.json.token)).json.outgoing.length === 1, 'one outgoing request');
  expect((await call('DELETE', '/api/v1/users/me', reg.json.token, { password: 'wrongwrong' })).status === 403, 'delete needs the password');
  expect((await call('DELETE', '/api/v1/users/me', reg.json.token, { password: 'longenough' })).status === 204, 'delete account');
  expect((await call('GET', '/api/v1/users/me', reg.json.token)).status === 401, 'deleted account token stops working');

  console.log(`smoke: ${checks} checks passed`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
