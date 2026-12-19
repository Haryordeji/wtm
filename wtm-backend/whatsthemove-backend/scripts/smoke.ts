// End-to-end smoke test against a running local server with the demo seed:
//   npm run db:seed -- --demo && npm run dev   (in another terminal)
//   npm run smoke
// Exercises every endpoint family and, above all, the privacy rules: private
// activity, blocks, friends-only plans, anonymous circle counts, and what the
// public vote page can see. Exits non-zero on the first broken expectation.
// It changes demo data (saves, plans, a pick); re-seed to reset.

const BASE = process.env.BASE_URL ?? 'http://localhost:3000';
const PASSWORD = 'wtm-demo-pass';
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
  const r = await call('POST', '/api/auth/login', null, { phoneNumber: phone, password: PASSWORD });
  expect(r.status === 200, `login ${phone} -> ${r.status}`);
  return { token: r.json.token as string, id: r.json.user.id as string };
}

const names = (items: any[]) =>
  items.flatMap((i) => [...i.social.going, ...i.social.loved, ...i.social.liked, ...i.social.saved].map((p: any) => p.firstName));

async function main() {
  // --- Auth basics -----------------------------------------------------------
  expect((await call('GET', '/api/recommendations?area=east-village')).status === 401, 'no token -> 401');
  expect((await call('POST', '/api/auth/login', null, '{bad json')).status === 400, 'malformed JSON -> 400');
  const bad = await call('POST', '/api/auth/login', null, { phoneNumber: '+15550000000', password: 'nope-nope' });
  expect(bad.status === 401 && bad.json.error.code === 'INVALID_CREDENTIALS', 'wrong password -> 401');

  const you = await login('+15550000000');
  const me = await call('GET', '/api/users/me', you.token);
  expect(me.status === 200 && me.json.user.handle === 'demo_you', 'GET /users/me');
  expect(!('phoneNumber' in me.json.user) && !('birthDate' in me.json.user), 'me hides phone and birth date');

  const meta = await call('GET', '/api/meta', you.token);
  expect(meta.json.vibes.length >= 12 && meta.json.areas.length >= 30, 'meta lists vibes and areas');

  // --- Who's who ------------------------------------------------------------
  const ids: Record<string, string> = {};
  for (const k of ['maya', 'sam', 'leo', 'zoe', 'ivy', 'ava', 'noah']) {
    const r = await call('GET', `/api/users/search?q=demo_${k}`, you.token);
    const hit = r.json.users.find((u: any) => u.handle === `demo_${k}`);
    if (hit) ids[k] = hit.id;
  }
  expect(!ids.ivy, 'blocked user (Ivy) is hidden from search');
  const ivy = await login('+15550000012');
  expect(!(await call('GET', '/api/users/search?q=demo_you', ivy.token)).json.users.length, 'blocker is hidden from the blocked user');
  expect((await call('GET', `/api/users/${you.id}`, ivy.token)).status === 404, 'blocked user cannot open the blocker profile');
  expect((await call('GET', `/api/users/${ivy.id}`, you.token)).status === 404, 'blocker cannot open blocked profile either');

  const friends = await call('GET', '/api/friends', you.token);
  const friendNames = friends.json.friends.map((f: any) => f.user.firstName).sort();
  expect(JSON.stringify(friendNames) === JSON.stringify(['Jordan', 'Leo', 'Maya', 'Priya', 'Sam']), `friends: ${friendNames}`);
  expect(friends.json.incoming.length === 1 && friends.json.incoming[0].user.firstName === 'Ava', 'incoming request from Ava');
  expect(friends.json.outgoing.length === 1 && friends.json.outgoing[0].user.firstName === 'Noah', 'outgoing request to Noah');

  const leo = await call('GET', `/api/users/${ids.leo}`, you.token);
  expect(leo.json.relationship === 'friends' && leo.json.activity === null && leo.json.activityPrivate === true, 'private friend shows no activity');
  const maya = await call('GET', `/api/users/${ids.maya}`, you.token);
  expect(maya.json.activity && maya.json.activity.loved.length > 0, "friend's loved places are visible");
  const zoe = await call('GET', `/api/users/${ids.zoe}`, you.token);
  expect(zoe.json.relationship === 'none' && zoe.json.activity === null, "non-friend's activity is hidden");
  expect(zoe.json.mutualCount >= 1 && zoe.json.mutualFriends.some((p: any) => p.firstName === 'Maya'), 'mutual friend shown (Maya)');

  // --- Recommendations ----------------------------------------------------------
  const recs = await call('GET', '/api/recommendations?lat=40.7265&lng=-73.9840&limit=20', you.token);
  expect(recs.status === 200 && recs.json.items.length > 0, 'tonight returns picks');
  expect(recs.json.items.every((i: any) => i.reasons.length >= 1), 'every pick has a reason');
  expect(!names(recs.json.items).includes('Leo'), 'private friend never appears in picks');
  expect(!names(recs.json.items).includes('Ivy'), 'blocked user never appears in picks');
  expect(!names(recs.json.items).some((n: string) => ['Zoe', 'Eli', 'Nina', 'Theo'].includes(n)), 'friends of friends are never named');
  expect(recs.json.items.every((i: any) => i.social.circleCount === null || i.social.circleCount >= 3), 'circle counts only at 3+');
  expect(recs.json.items.every((i: any) => i.hours.state !== 'closed'), 'tonight never shows a closed place');
  const browse = await call('GET', '/api/recommendations?area=williamsburg&mode=explore', you.token);
  expect(browse.json.anchor.label === 'Williamsburg' && browse.json.items.length > 0, 'browse an area without location');
  const away = await call('GET', '/api/recommendations?lat=34.05&lng=-118.24', you.token);
  expect(away.json.anchor.outsideServiceArea === true && away.json.items.length === 0, 'outside NYC says so');
  expect((await call('GET', '/api/recommendations', you.token)).status === 400, 'no anchor -> 400');

  // --- A venue, and what you do with it ----------------------------------------------
  const pick = recs.json.items.find((i: any) => !i.viewer.saved && !i.viewer.rating) ?? recs.json.items[0];
  const vid = pick.venue.id;
  const detail = await call('GET', `/api/venues/${vid}?lat=40.7265&lng=-73.9840`, you.token);
  expect(detail.status === 200 && detail.json.venue.name === pick.venue.name, 'venue detail');
  expect(detail.json.attribution.includes('OpenStreetMap'), 'detail carries data attribution');
  expect((await call('PUT', `/api/venues/${vid}/save`, you.token, { surface: 'tonight', requestId: recs.json.requestId })).status === 204, 'save');
  let lists = await call('GET', '/api/users/me/lists', you.token);
  expect(lists.json.saved.some((s: any) => s.venue.id === vid), 'saved list has it');
  expect((await call('PUT', `/api/venues/${vid}/rating`, you.token, { value: 'loved' })).status === 204, 'rate');
  lists = await call('GET', '/api/users/me/lists', you.token);
  expect(!lists.json.saved.some((s: any) => s.venue.id === vid) && lists.json.been.some((b: any) => b.venue.id === vid), 'rating moves it from saved to been');
  expect((await call('PUT', `/api/venues/${vid}/rating`, you.token, { value: 'great' })).status === 400, 'bad rating -> 400');
  expect((await call('PUT', `/api/venues/${vid}/tags`, you.token, { tags: ['talkable', 'no_cover'] })).status === 204, 'tag');
  expect((await call('PUT', `/api/venues/${vid}/tags`, you.token, { tags: ['free_shots'] })).status === 400, 'unknown tag -> 400');
  expect((await call('PUT', `/api/venues/${vid}/dismissal`, you.token, { reason: 'too_far' })).status === 204, 'dismiss');
  const after = await call('GET', '/api/recommendations?lat=40.7265&lng=-73.9840&limit=50', you.token);
  expect(!after.json.items.some((i: any) => i.venue.id === vid), 'dismissed place leaves your picks');
  expect((await call('DELETE', `/api/venues/${vid}/dismissal`, you.token)).status === 204, 'undismiss');
  expect((await call('POST', `/api/venues/${vid}/reports`, you.token, { kind: 'wrong_hours' })).status === 204, 'report');
  expect((await call('GET', '/api/venues/00000000-0000-0000-0000-000000000000', you.token)).status === 404, 'unknown venue -> 404');
  const search = await call('GET', '/api/venues/search?q=bar&lat=40.7265&lng=-73.9840', you.token);
  expect(search.json.venues.length > 0, 'venue search');

  // --- Plans: friends only -------------------------------------------------------
  const plan = await call('POST', '/api/plans', you.token, { venueId: vid, note: 'after dinner' });
  expect(plan.status === 201 && plan.json.plan.isMine, 'create plan');
  const mayaLogin = await login('+15550000001');
  const mayaPlans = await call('GET', '/api/plans', mayaLogin.token);
  expect(mayaPlans.json.plans.some((p: any) => p.id === plan.json.plan.id), 'a friend sees my plan');
  const zoeLogin = await login('+15550000008');
  const zoePlans = await call('GET', '/api/plans', zoeLogin.token);
  expect(!zoePlans.json.plans.some((p: any) => p.id === plan.json.plan.id), 'a non-friend does not see my plan');
  expect((await call('POST', `/api/plans/${plan.json.plan.id}/join`, zoeLogin.token)).status === 404, 'a non-friend cannot join');
  expect((await call('POST', `/api/plans/${plan.json.plan.id}/join`, mayaLogin.token)).status === 204, 'a friend joins');
  const myPlans = await call('GET', '/api/plans', you.token);
  const mine = myPlans.json.plans.find((p: any) => p.id === plan.json.plan.id);
  expect(mine.joined.some((p: any) => p.firstName === 'Maya'), 'I see who joined');
  const mayaRecs = await call('GET', '/api/recommendations?lat=40.7265&lng=-73.9840&limit=50', mayaLogin.token);
  const mine2 = mayaRecs.json.items.find((i: any) => i.venue.id === vid);
  expect(!mine2 || mine2.social.going.some((p: any) => p.firstName === 'Alex'), "a friend's plan shows as going");

  // --- Circle --------------------------------------------------------------------
  const circle = await call('GET', '/api/circle?lat=40.7265&lng=-73.9840', you.token);
  expect(circle.status === 200 && circle.json.plans.length >= 2, 'circle has tonight plans');
  expect(circle.json.favorites.length > 0 && circle.json.incomingRequestCount === 1, 'circle has friends favorites and a request count');
  expect(!names(circle.json.favorites).includes('Leo'), 'private friend absent from circle favorites');

  // --- Group pick, including the public page ---------------------------------------
  const gp = await call('POST', '/api/picks', you.token, { area: 'east-village', memberIds: [ids.maya, ids.zoe], title: 'Friday' });
  expect(gp.status === 201 && gp.json.pick.options.length === 3, `create pick -> ${gp.status}`);
  expect(gp.json.pick.memberCount === 2, 'non-friends are not added to a pick (Zoe dropped)');
  const token = gp.json.pick.token;
  const pub = await call('GET', `/api/public/picks/${token}`);
  expect(pub.status === 200 && pub.json.pick.id === undefined, 'public view has no internal id');
  const pubText = JSON.stringify(pub.json);
  expect(!/loved it|wants to go|is going/.test(pubText), 'public view has no personal reasons');
  expect(!pubText.includes(you.id) && !pubText.includes(ids.maya), 'public view has no user ids');
  const opt = pub.json.pick.options[1].id;
  const guest = await call('POST', `/api/public/picks/${token}/vote`, null, { optionId: opt, name: 'Jess' });
  expect(guest.status === 200 && guest.json.guestKey && guest.json.pick.myVoteOptionId === opt, 'guest votes');
  const again = await call('POST', `/api/public/picks/${token}/vote`, null, { optionId: pub.json.pick.options[0].id, name: 'Jess' }, { 'X-Guest-Key': guest.json.guestKey });
  expect(again.json.pick.options[0].voters.includes('Jess') && !again.json.pick.options[1].voters.includes('Jess'), 'guest changes vote');
  expect((await call('POST', `/api/picks/${gp.json.pick.id}/vote`, mayaLogin.token, { optionId: opt })).status === 200, 'member votes in app');
  expect((await call('POST', `/api/picks/${gp.json.pick.id}/vote`, zoeLogin.token, { optionId: opt })).status === 404, 'outsider cannot vote in app');
  expect((await call('POST', `/api/picks/${gp.json.pick.id}/lock`, mayaLogin.token, { optionId: opt })).status === 403, 'only the organizer locks');
  const lock = await call('POST', `/api/picks/${gp.json.pick.id}/lock`, you.token, { optionId: opt });
  expect(lock.status === 200 && lock.json.pick.status === 'locked', 'organizer locks');
  const plansNow = await call('GET', '/api/plans', you.token);
  const lockedPlan = plansNow.json.plans.find((p: any) => p.isMine);
  expect(lockedPlan && lockedPlan.joined.some((p: any) => p.firstName === 'Maya'), 'locking creates my plan with voters in');
  const pubLocked = await call('GET', `/api/public/picks/${token}`);
  expect(pubLocked.json.pick.status === 'locked', 'public page shows locked');
  expect((await call('POST', `/api/public/picks/${token}/vote`, null, { optionId: opt, name: 'Late' })).status === 409, 'no votes after lock');
  const page = await fetch(`${BASE}/p/${token}`);
  expect(page.status === 200 && (await page.text()).includes('Where are we going tonight?'), 'vote page renders');

  // --- Events ------------------------------------------------------------------------
  const ev = await call('POST', '/api/events', you.token, { events: [{ type: 'impression', venueId: vid, surface: 'tonight', requestId: recs.json.requestId, position: 0 }, { type: 'save' }] });
  expect(ev.status === 202 && ev.json.accepted === 1, 'events accept client types only');

  // --- Sign-up rules and account deletion --------------------------------------------
  const phone = `+1555${String(Date.now()).slice(-7)}`;
  const young = await call('POST', '/api/auth/register', null, { phoneNumber: phone, password: 'longenough', handle: `smoke_${Date.now() % 1e6}`, firstName: 'Kid', lastName: 'Test', birthDate: '2010-01-01' });
  expect(young.status === 403 && young.json.error.code === 'UNDERAGE', 'under 21 refused');
  const reg = await call('POST', '/api/auth/register', null, { phoneNumber: phone, password: 'longenough', handle: `smoke_${Date.now() % 1e6}`, firstName: 'Temp', lastName: 'Test', birthDate: '1995-03-03' });
  expect(reg.status === 201 && reg.json.token, 'register');
  expect((await call('DELETE', '/api/users/me', reg.json.token, { password: 'wrongwrong' })).status === 403, 'delete needs the password');
  expect((await call('DELETE', '/api/users/me', reg.json.token, { password: 'longenough' })).status === 204, 'delete account');
  expect((await call('GET', '/api/users/me', reg.json.token)).status === 401, 'deleted account token stops working');

  console.log(`smoke: ${checks} checks passed`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
