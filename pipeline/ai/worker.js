// Temporary Worker for the trial in trial.py. No public address: the cron runs it, the answers are read from D1.
// A task is claimed before it is sent and never sent twice, so a crash can lose an answer but can't pay again.
const PER_RUN = 12;
const ACTIONS = { clean: "ניסיון: ניקוי מוצרים", groups: "ניסיון: קבוצות תחליפים" };

export default {
  async scheduled(_event, env) {
    const { n } = await env.DB.prepare("SELECT COUNT(*) AS n FROM tasks").first();
    if (n === 0) await load(env);

    const { usd, failed } = await env.DB.prepare(
      "SELECT COALESCE(SUM(usd), 0) AS usd, COALESCE(SUM(ok = 0), 0) AS failed FROM tasks",
    ).first();
    if (usd >= Number(env.MAX_USD) || failed > 8) return;

    // Haiku first: it is 20 times cheaper, so a mistake shows up there.
    const { results } = await env.DB.prepare(
      `UPDATE tasks SET sent = ?1 WHERE key IN (SELECT key FROM tasks WHERE sent IS NULL ORDER BY key LIMIT ?2)
       RETURNING key, request`,
    ).bind(Date.now(), PER_RUN).all();
    await Promise.all(results.map(async ({ key, request }) => {
      const answer = await env.CLAUDE.ask(JSON.parse(request)).catch((e) => ({ ok: false, error: String(e) }));
      await env.DB.prepare("UPDATE tasks SET answer = ?2, ok = ?3, usd = ?4 WHERE key = ?1")
        .bind(key, JSON.stringify(answer), answer.ok ? 1 : 0, answer.costUsd ?? 0).run();
    }));
  },
};

async function load(env) {
  const response = await fetch(env.TASKS_URL);
  if (!response.ok) throw new Error(`tasks: ${response.status}`);
  const tasks = await response.json();
  const insert = env.DB.prepare("INSERT OR IGNORE INTO tasks (key, request) VALUES (?1, ?2)");
  await env.DB.batch(["haiku", "sonnet"].flatMap((model) => tasks.map((t) => insert.bind(
    `${model}/${t.key}`,
    JSON.stringify({
      app: "rami-sales", action: ACTIONS[t.kind], model, effort: t.effort, maxTokens: 8000,
      system: t.system, prompt: t.user, schema: t.schema,
    }),
  ))));
}
