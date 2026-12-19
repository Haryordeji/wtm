// GET /p/:token: the group vote page for people without the app.
//
// One self-contained page: no framework, no tracking, no cookies. A guest key
// in localStorage lets someone change their vote. All dynamic text is set
// with textContent, never innerHTML, so names and venue data can't inject.

import { Request, Response } from 'express';

const page = (token: string) => `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="robots" content="noindex">
<meta name="color-scheme" content="dark light">
<title>Where are we going tonight? · WTM</title>
<meta property="og:title" content="Where are we going tonight?">
<meta property="og:description" content="Three options, one tap to vote. No app needed.">
<meta property="og:site_name" content="WTM">
<style>
  :root {
    --bg: #0f0e0d; --card: #1b1917; --line: #2c2926; --text: #f6f1ea; --muted: #a59d93;
    --accent: #f29940; --on-accent: #1a1008; --good: #7bd88f;
    --serif: ui-serif, "New York", Georgia, serif;
    --sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif;
  }
  @media (prefers-color-scheme: light) {
    :root { --bg: #f7f3ee; --card: #ffffff; --line: #e8e1d8; --text: #1a1715; --muted: #6b635b; --accent: #f29940; --on-accent: #1a1008; --good: #2e7d3c; }
  }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--bg); color: var(--text); font: 17px/1.4 var(--sans); -webkit-font-smoothing: antialiased; }
  main { max-width: 520px; margin: 0 auto; padding: max(28px, env(safe-area-inset-top)) 20px 48px; }
  .brand { font: 700 13px/1 var(--sans); letter-spacing: .14em; color: var(--accent); }
  h1 { font: 600 32px/1.1 var(--serif); margin: 14px 0 6px; letter-spacing: -.01em; }
  .sub { color: var(--muted); margin: 0 0 24px; }
  .opt { display: block; width: 100%; text-align: left; background: var(--card); border: 1.5px solid var(--line); border-radius: 18px;
         padding: 18px; margin: 0 0 12px; color: inherit; font: inherit; cursor: pointer; transition: border-color .15s, transform .1s; }
  .opt:active { transform: scale(.99); }
  .opt.mine { border-color: var(--accent); }
  .opt.locked { border-color: var(--good); }
  .picked { font: 700 13px/1 var(--sans); letter-spacing: .06em; text-transform: uppercase; color: var(--good); margin: 0 0 10px; }
  .opt[disabled] { cursor: default; }
  .name { font: 600 22px/1.2 var(--serif); margin: 0 0 4px; }
  .meta { color: var(--muted); font-size: 15px; margin: 0 0 10px; }
  .reasons { margin: 0; padding: 0; list-style: none; font-size: 15px; }
  .reasons li::before { content: "•"; color: var(--accent); margin-right: 8px; }
  .votes { margin-top: 12px; font-size: 14px; color: var(--muted); display: flex; align-items: center; gap: 10px; }
  .bar { flex: 1; height: 6px; background: var(--line); border-radius: 3px; overflow: hidden; }
  .bar i { display: block; height: 100%; background: var(--accent); width: 0; transition: width .3s; }
  .who { margin-top: 6px; font-size: 14px; color: var(--muted); }
  .namebox { background: var(--card); border: 1.5px solid var(--line); border-radius: 14px; padding: 14px 16px; margin: 0 0 20px; }
  .namebox label { display: block; font-size: 13px; color: var(--muted); margin-bottom: 6px; }
  .namebox input { width: 100%; border: 0; background: transparent; color: var(--text); font: 600 18px var(--sans); outline: none; }
  .note { color: var(--muted); font-size: 14px; text-align: center; margin-top: 18px; }
  .banner { background: var(--card); border: 1.5px solid var(--good); border-radius: 18px; padding: 18px; margin-bottom: 18px; }
  .banner.off { border-color: var(--line); }
  .banner a { display: inline-block; margin-top: 12px; background: var(--accent); color: var(--on-accent); text-decoration: none;
              font-weight: 600; padding: 12px 18px; border-radius: 12px; }
  .err { color: #ff8a7a; text-align: center; margin: 12px 0; min-height: 1.2em; }
  footer { margin-top: 32px; color: var(--muted); font-size: 12px; text-align: center; }
</style>
</head>
<body>
<main>
  <div class="brand">WTM</div>
  <h1 id="title">Where are we going tonight?</h1>
  <p class="sub" id="sub">Loading…</p>
  <div id="locked"></div>
  <div class="namebox" id="namebox">
    <label for="name">Your name</label>
    <input id="name" maxlength="30" autocomplete="given-name" placeholder="So the group knows who voted">
  </div>
  <div id="options"></div>
  <p class="err" id="err" role="alert"></p>
  <p class="note" id="note">Tap a place to vote. You can change it until it's locked in.</p>
  <footer>Place data © OpenStreetMap contributors. Categories in part © Foursquare Labs, Inc.</footer>
</main>
<script>
(() => {
  const token = ${JSON.stringify(token)};
  const api = "/api/v1/public/picks/" + encodeURIComponent(token);
  const store = (k, v) => { try { v === undefined ? null : localStorage.setItem(k, v); return localStorage.getItem(k); } catch { return null; } };
  const keyName = "wtm-guest-" + token;
  const $ = (id) => document.getElementById(id);
  const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
  const nameInput = $("name");
  nameInput.value = store("wtm-guest-name") || "";

  // "Jess", "Jess and Sam", "Jess, Sam and 2 others"
  function joinNames(list) {
    return list.length < 2 ? list.join("") : list.slice(0, -1).join(", ") + " and " + list[list.length - 1];
  }

  function render(p) {
    const total = p.options.reduce((s, o) => s + o.voteCount, 0);
    const status = p.status;
    const over = status === "expired" || status === "cancelled";
    $("title").textContent = p.title || (over ? p.creator.firstName + "'s group vote" : "Where are we going tonight?");
    $("sub").textContent = status === "locked" ? (p.planEnded ? p.creator.firstName + " changed plans, so this one's off." : p.creator.firstName + " locked it in.") :
      status === "expired" ? "This vote has ended." :
      p.creator.firstName + " is picking a spot near " + p.anchorLabel + ". " + total + (total === 1 ? " vote" : " votes") + " so far.";
    const locked = $("locked"); locked.textContent = "";
    if (status === "locked") {
      const o = p.options.find((x) => x.venue.id === p.lockedVenueId);
      if (o && p.planEnded) {
        // The organizer isn't going there now: no directions to it.
        const b = el("div", "banner off");
        b.append(el("div", "meta", "Plans changed"), el("div", "name", o.venue.name), el("div", "meta", p.creator.firstName + " isn't going here now. Check with them before you head out."));
        locked.append(b);
      } else if (o) {
        const b = el("div", "banner");
        b.append(el("div", "meta", "Tonight's spot"), el("div", "name", o.venue.name), el("div", "meta", [o.venue.categoryLabel, o.venue.neighborhood, o.venue.address].filter(Boolean).join(" · ")));
        const a = el("a", null, "Open in Maps");
        a.href = "https://maps.apple.com/?q=" + encodeURIComponent(o.venue.name) + "&ll=" + o.venue.latitude + "," + o.venue.longitude;
        b.append(a); locked.append(b);
      }
    }
    $("namebox").style.display = status === "voting" ? "" : "none";
    $("note").style.display = status === "voting" ? "" : "none";
    const list = $("options"); list.textContent = "";
    for (const o of p.options) {
      const isPick = p.lockedVenueId === o.venue.id && !p.planEnded;
      const btn = el("button", "opt" + (p.myVoteOptionId === o.id ? " mine" : "") + (isPick ? " locked" : ""));
      btn.disabled = status !== "voting";
      btn.setAttribute("aria-pressed", String(p.myVoteOptionId === o.id));
      // In words, not only the green edge.
      if (isPick) btn.append(el("div", "picked", "The pick"));
      btn.append(el("div", "name", o.venue.name));
      btn.append(el("div", "meta", [o.venue.categoryLabel, o.venue.neighborhood].filter(Boolean).join(" · ")));
      const ul = el("ul", "reasons");
      for (const r of o.reasons) ul.append(el("li", null, r.text));
      btn.append(ul);
      const v = el("div", "votes"); const bar = el("div", "bar"); const fill = el("i"); bar.append(fill);
      fill.style.width = total ? Math.round(100 * o.voteCount / total) + "%" : "0";
      v.append(bar, el("span", null, o.voteCount + (o.voteCount === 1 ? " vote" : " votes")));
      btn.append(v);
      // Guests and the organizer by name; other WTM members only as a count,
      // after a name ("Jess and 1 other", as in the app). With no names the
      // vote count says it.
      const others = o.otherVoterCount || 0;
      if (o.voters.length) btn.append(el("div", "who", joinNames(o.voters.concat(others ? [others + (others === 1 ? " other" : " others")] : []))));
      btn.addEventListener("click", () => vote(o.id));
      list.append(btn);
    }
  }

  async function load() {
    const res = await fetch(api, { headers: { "X-Guest-Key": store(keyName) || "" } });
    if (!res.ok) { $("sub").textContent = "This vote was cancelled or the link is wrong."; $("namebox").style.display = "none"; $("note").style.display = "none"; return; }
    render((await res.json()).pick);
  }

  async function vote(optionId) {
    $("err").textContent = "";
    const name = nameInput.value.trim();
    if (!name) { $("err").textContent = "Add your name first."; nameInput.focus(); return; }
    store("wtm-guest-name", name);
    const res = await fetch(api + "/vote", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Guest-Key": store(keyName) || "" },
      body: JSON.stringify({ optionId, name }),
    });
    const body = await res.json().catch(() => ({}));
    if (!res.ok) { $("err").textContent = (body.error && body.error.message) || "Couldn't save your vote."; return; }
    if (body.guestKey) store(keyName, body.guestKey);
    render(body.pick);
  }

  load();
  setInterval(() => { if (document.visibilityState === "visible") load(); }, 10000);
})();
</script>
</body>
</html>`;

export function pickPage(req: Request, res: Response) {
  const token = req.params.token ?? '';
  if (!/^[A-Za-z0-9_-]{8,32}$/.test(token)) return res.status(404).type('text/plain').send('Not found');
  res
    .set({
      'Content-Security-Policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src 'self'",
      'Referrer-Policy': 'no-referrer',
      'X-Content-Type-Options': 'nosniff',
    })
    .type('html')
    .send(page(token));
}
