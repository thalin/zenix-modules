// Claude and Antigravity subscription usage for the status bar: one small bar
// per limit (5-hour session, weekly, per-model weekly), coloured by how full
// it is.
//
// Claude: reads the OAuth token Claude Code keeps in ~/.claude/.credentials.json
// and calls the same undocumented endpoint as Claude Code's /usage. It never
// refreshes the token: when it has expired it says so until Claude Code runs
// again.
// Antigravity: runs `agy -p /usage --output-format json` and shows the Gemini
// 5h, Gemini weekly, and Argon weekly buckets as % used.
// Click to refresh now.
import { View, div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { theme, home, readTextFile, exec } from "herdr";

const CLAUDE_URL = "https://api.anthropic.com/api/oauth/usage";
const POLL_MS = 120_000;

const label = (l) =>
  l.name
  ?? (l.kind === "session" ? "5h"
    : l.kind === "weekly_all" ? "week"
    : l.scope?.model?.display_name ?? l.scope?.surface ?? l.kind);

const hhmm = (iso) => {
  const d = new Date(iso);
  return `${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}`;
};

export default class ClaudeUsage extends View {
  init(_props, cx) {
    this.claude = { limits: null, error: null, busy: false };
    this.agy = { limits: null, error: null, busy: false };
    cx.timer.every(POLL_MS, (cx) => this.refresh(cx));
    this.refresh(cx);
  }

  refresh(cx) {
    this.refreshOne(cx, this.claude, () => this.loadClaude());
    this.refreshOne(cx, this.agy, () => this.loadAgy());
  }

  refreshOne(cx, state, loader) {
    if (state.busy) return;
    state.busy = true;
    cx.spawn(async (cx) => {
      try {
        state.limits = await loader();
        state.error = null;
      } catch (e) {
        state.error = String(e?.message ?? e);
      }
      state.busy = false;
      cx.notify();
    });
  }

  async loadClaude() {
    const dir = globalThis.process?.env?.CLAUDE_CONFIG_DIR || `${home()}/.claude`;
    const raw = await readTextFile(`${dir}/.credentials.json`);
    if (!raw) throw new Error("no credentials");
    const oauth = JSON.parse(raw).claudeAiOauth;
    if (!oauth?.accessToken) throw new Error("not logged in");
    if (oauth.expiresAt && oauth.expiresAt < Date.now()) throw new Error("token expired");
    const res = await fetch(CLAUDE_URL, {
      headers: {
        Authorization: `Bearer ${oauth.accessToken}`,
        "anthropic-beta": "oauth-2025-04-20",
      },
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const body = await res.json();
    if (!Array.isArray(body.limits) || body.limits.length === 0) throw new Error("no limits in response");
    return body.limits;
  }

  async loadAgy() {
    const res = await exec("agy", ["-p", "/usage", "--output-format", "json"]);
    if (res.code !== 0 && !res.stdout?.trim()) {
      throw new Error(res.stderr?.trim() || `exit ${res.code}`);
    }
    const body = JSON.parse(res.stdout);
    const groups = body?.command?.data?.groups;
    if (!Array.isArray(groups)) throw new Error(body?.error || "no limits in response");
    const limits = [];
    for (const g of groups) {
      if (g.name?.includes("Claude")) continue;
      for (const b of g.buckets ?? []) {
        if (b.id?.startsWith("3p-")) continue;
        const used = Math.round((1 - (b.remaining_fraction ?? 1)) * 100);
        const percent = Math.max(0, Math.min(100, used));
        const kind =
          b.window === "5h" ? "session"
          : b.id === "gemini-weekly" ? "weekly_all"
          : b.id;
        const name =
          kind === "session" ? "5h"
          : kind === "weekly_all" ? "week"
          : b.id?.includes("argon") || g.name?.includes("Argon") ? "Argon"
          : g.name ?? b.name ?? b.id;
        limits.push({
          kind,
          name,
          percent,
          resets_at: b.reset_time,
          severity: b.disabled ? "blocked" : "normal",
        });
      }
    }
    const order = (l) => (l.kind === "session" ? 0 : l.kind === "weekly_all" ? 1 : 2);
    limits.sort((a, b) => order(a) - order(b));
    if (limits.length === 0) throw new Error("no limits in response");
    return limits;
  }

  render(cx) {
    const t = theme();
    const colour = (l) =>
      l.severity && l.severity !== "normal" ? t.blocked
      : l.percent >= 85 ? t.ansi1
      : l.percent >= 60 ? t.ansi3
      : t.ansi2;

    const meter = (l) =>
      h_flex().gap(4).items_center()
        .child(div().text_color(t.muted).child(label(l)))
        .child(div().w(36).h(6).rounded(3).bg(t.border)
          .child(div().h_full().rounded(3).bg(colour(l)).w(Math.max(2, Math.min(36, (36 * l.percent) / 100)))))
        .child(div().text_color(l.percent >= 60 ? colour(l) : t.foreground).child(`${l.percent}%`))
        .when(l.kind === "session" && Boolean(l.resets_at), (el) =>
          el.child(div().text_color(t.dim).child(`↻${hhmm(l.resets_at)}`)));

    const section = (title, state) =>
      h_flex().gap(10).items_center()
        .child(div().text_color(t.muted).font_semibold().child(title))
        .when(Boolean(state.error), (el) => el.child(div().text_color(t.blocked).child(`⚠ ${state.error}`)))
        .when(!state.error && !state.limits, (el) => el.child(div().text_color(t.dim).child("…")))
        .when(!state.error && Boolean(state.limits), (el) => el.children(state.limits.map(meter)));

    return h_flex().id("claude-usage").size_full().px(12).gap(12).items_center()
      .bg(t.chrome).border_t(1).border_color(t.border).text_size(11.8)
      .on_click((_e, cx) => this.refresh(cx))
      .child(section("Claude", this.claude))
      .child(div().w(1).h(12).bg(t.border))
      .child(section("Antigravity", this.agy));
  }
}
