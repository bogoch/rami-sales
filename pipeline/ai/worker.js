// Sends the jobs of full.py through claude-gateway. No public address: the cron runs it, D1 holds jobs and answers.
// A job is claimed before it is sent and is only sent again when the gateway says it was never billed.
const PER_RUN = 24;
const ACTIONS = { clean: "ניקוי מוצרים", groups: "קבוצות תחליפים" };
const NOT_BILLED = ["app_daily_cap", "monthly_cap", "rate_limited", "no_credits"];

export default {
  async scheduled(_event, env) {
    const { usd, failed } = await env.DB.prepare(
      "SELECT COALESCE(SUM(usd), 0) AS usd, COALESCE(SUM(ok = 0), 0) AS failed FROM jobs",
    ).first();
    if (usd >= Number(env.MAX_USD) || failed > 20) return;

    const { results } = await env.DB.prepare(
      `UPDATE jobs SET sent = ?1 WHERE key IN (SELECT key FROM jobs WHERE go = 1 AND sent IS NULL ORDER BY key LIMIT ?2)
       RETURNING key, kind, user`,
    ).bind(Date.now(), PER_RUN).all();
    if (results.length === 0) return;
    const prompts = (await env.DB.prepare("SELECT * FROM prompts").all()).results;

    await Promise.all(results.map(async ({ key, kind, user }) => {
      const p = prompts.find((x) => x.kind === kind);
      const answer = await env.CLAUDE.ask({
        app: "rami-sales", action: ACTIONS[kind], model: "sonnet", effort: p.effort, maxTokens: 8000,
        system: p.system, prompt: user, schema: JSON.parse(p.schema),
      }).catch((e) => ({ ok: false, error: String(e) }));
      if (NOT_BILLED.includes(answer.error)) {
        await env.DB.prepare("UPDATE jobs SET sent = NULL WHERE key = ?1").bind(key).run();
        return;
      }
      const kept = answer.ok ? JSON.stringify(answer.json) : JSON.stringify(answer);
      await env.DB.prepare("UPDATE jobs SET answer = ?2, ok = ?3, usd = ?4 WHERE key = ?1")
        .bind(key, kept, answer.ok ? 1 : 0, answer.costUsd ?? 0).run();
    }));
  },
};
