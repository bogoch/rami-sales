// Worker "rami-tidy": once a day sends the requests that the site asks for (pipeline/tidy_new.py writes them) through
// claude-gateway, and serves the answers to the next build. Names every day, groups on Sundays.
// Bindings: DB (D1, table answers), CLAUDE (service claude-gateway, entrypoint Claude), REQUESTS (address of
// tidy-requests.json), GROUPS_DAY (0 = Sunday), MAX_USD_MONTH.
// A request is claimed before it is sent, and is only sent again when the gateway says it was never billed.
const PER_RUN = 20;
const MONTH = 30 * 24 * 3600 * 1000;
const ACTIONS = { clean: "ניקוי מוצרים חדשים", groups: "תחליפים למוצרים חדשים" };
const NOT_BILLED = ["app_daily_cap", "monthly_cap", "rate_limited", "no_credits"];

export default {
  async fetch(request, env) {
    if (request.method !== "GET" || new URL(request.url).pathname !== "/answers") return new Response("not found", { status: 404 });
    const { results } = await env.DB.prepare(
      "SELECT kind, codes, fresh, answer FROM answers WHERE ok = 1 ORDER BY sent, key").all();
    return Response.json({
      answers: results.map((r) => ({
        kind: r.kind, codes: JSON.parse(r.codes), fresh: JSON.parse(r.fresh), answer: JSON.parse(r.answer),
      })),
    });
  },

  async scheduled(event, env) {
    const now = Date.now();
    const { usd } = await env.DB.prepare("SELECT COALESCE(SUM(usd), 0) AS usd FROM answers WHERE sent > ?1")
      .bind(now - MONTH).first();
    if (usd >= Number(env.MAX_USD_MONTH)) return console.warn("monthly limit reached", usd);

    const response = await fetch(`${env.REQUESTS}?t=${now}`);
    if (!response.ok) throw new Error(`requests: HTTP ${response.status}`);
    const groupsToday = new Date(event.scheduledTime).getUTCDay() === Number(env.GROUPS_DAY);
    const wanted = (await response.json()).requests.filter((r) => r.kind === "clean" || (r.kind === "groups" && groupsToday));

    let sent = 0;
    for (const r of wanted) {
      if (sent >= PER_RUN) break;
      const claim = await env.DB.prepare(
        "INSERT OR IGNORE INTO answers (key, kind, codes, fresh, sent) VALUES (?1, ?2, ?3, ?4, ?5)",
      ).bind(r.key, r.kind, JSON.stringify(r.codes), JSON.stringify(r.fresh), now).run();
      if (claim.meta.changes === 0) continue;
      sent++;
      const answer = await env.CLAUDE.ask({
        app: "rami-sales", action: ACTIONS[r.kind], model: "sonnet", effort: r.effort, maxTokens: 8000,
        system: r.system, prompt: r.user, schema: r.schema,
      }).catch((e) => ({ ok: false, error: String(e) }));
      if (NOT_BILLED.includes(answer.error)) {
        await env.DB.prepare("DELETE FROM answers WHERE key = ?1").bind(r.key).run();
        return console.warn("gateway refused", answer.error);
      }
      await env.DB.prepare("UPDATE answers SET answer = ?2, ok = ?3, usd = ?4 WHERE key = ?1")
        .bind(r.key, JSON.stringify(answer.ok ? answer.json : answer), answer.ok ? 1 : 0, answer.costUsd ?? 0).run();
    }
    console.log("sent", sent, "of", wanted.length);
  },
};
