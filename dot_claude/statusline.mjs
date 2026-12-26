// Claude Code status line: plan limits left, context used, model and effort.
// Claude Code sends the limits only after a session's first response.
let raw = "";
for await (const chunk of process.stdin) raw += chunk;
const { rate_limits: limits, context_window: context, model, effort } = JSON.parse(raw);

const paint = (code, text) => `\x1b[${code}m${text}\x1b[0m`;
const level = (left) => (left <= 10 ? 31 : left <= 25 ? 33 : 32);

function countdown(resetsAt) {
  const minutes = Math.max(0, Math.ceil(resetsAt - Date.now() / 1000) / 60);
  const hours = Math.floor(minutes / 60);
  if (hours >= 24) return `${Math.floor(hours / 24)}d ${hours % 24}h`;
  return hours ? `${hours}h ${Math.floor(minutes % 60)}m` : `${Math.ceil(minutes)}m`;
}

const parts = [];
for (const [label, window] of [["5h", limits?.five_hour], ["7d", limits?.seven_day]]) {
  if (!Number.isFinite(window?.used_percentage) || !Number.isFinite(window.resets_at)) continue;
  const left = Math.max(0, Math.round(100 - window.used_percentage));
  parts.push(`${label} ${paint(level(left), `${left}% left`)} ${paint(2, `(${countdown(window.resets_at)})`)}`);
}
if (context?.used_percentage != null) parts.push(`ctx ${Math.round(context.used_percentage)}%`);
parts.push([model?.display_name, effort?.level].filter(Boolean).join(" "));

console.log(parts.filter(Boolean).join(paint(2, " · ")));
