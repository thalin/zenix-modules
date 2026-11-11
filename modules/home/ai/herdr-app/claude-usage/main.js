// Claude subscription usage for the status bar: one small bar per limit
// (5-hour session, weekly, per-model weekly), coloured by how full it is.
//
// Reads the OAuth token Claude Code keeps in ~/.claude/.credentials.json and
// calls the same undocumented endpoint as Claude Code's /usage. It never
// refreshes the token: when it has expired it says so until Claude Code runs
// again. Click to refresh now.
import { View, div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { theme, home, readTextFile } from "herdr";

const URL = "https://api.anthropic.com/api/oauth/usage";
const POLL_MS = 120_000;

const label = (l) =>
  l.kind === "session" ? "5h"
  : l.kind === "weekly_all" ? "week"
  : l.scope?.model?.display_name ?? l.scope?.surface ?? l.kind;

const hhmm = (iso) => {
  const d = new Date(iso);
  return `${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}`;
};

export default class ClaudeUsage extends View {
  init(_props, cx) {
    this.limits = null;
    this.error = null;
    this.busy = false;
    cx.timer.every(POLL_MS, (cx) => this.refresh(cx));
    this.refresh(cx);
  }

  refresh(cx) {
    if (this.busy) return;
    this.busy = true;
    cx.spawn(async (cx) => {
      try {
        this.limits = await this.load();
        this.error = null;
      } catch (e) {
        this.error = String(e?.message ?? e);
      }
      this.busy = false;
      cx.notify();
    });
  }

  async load() {
    const dir = globalThis.process?.env?.CLAUDE_CONFIG_DIR || `${home()}/.claude`;
    const raw = await readTextFile(`${dir}/.credentials.json`);
    if (!raw) throw new Error("no credentials");
    const oauth = JSON.parse(raw).claudeAiOauth;
    if (!oauth?.accessToken) throw new Error("not logged in");
    if (oauth.expiresAt && oauth.expiresAt < Date.now()) throw new Error("token expired");
    const res = await fetch(URL, {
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

  render(cx) {
    const t = theme();
    const colour = (l) =>
      l.severity && l.severity !== "normal" ? t.blocked
      : l.percent >= 85 ? t.ansi1
      : l.percent >= 60 ? t.ansi3
      : t.ansi2;

    const meter = (l) =>
      h_flex().gap(5).items_center()
        .child(div().text_color(t.muted).child(label(l)))
        .child(div().w(46).h(6).rounded(3).bg(t.border)
          .child(div().h_full().rounded(3).bg(colour(l)).w(Math.max(2, Math.min(46, (46 * l.percent) / 100)))))
        .child(div().text_color(l.percent >= 60 ? colour(l) : t.foreground).child(`${l.percent}%`))
        .when(l.kind === "session" && Boolean(l.resets_at), (el) =>
          el.child(div().text_color(t.dim).child(`↻${hhmm(l.resets_at)}`)));

    return h_flex().id("claude-usage").size_full().px(14).gap(14).items_center()
      .bg(t.chrome).border_t(1).border_color(t.border).text_size(11.8)
      .on_click((_e, cx) => this.refresh(cx))
      .child(div().text_color(t.muted).font_semibold().child("Claude"))
      .when(Boolean(this.error), (el) => el.child(div().text_color(t.blocked).child(`⚠ ${this.error}`)))
      .when(!this.error && !this.limits, (el) => el.child(div().text_color(t.dim).child("…")))
      .when(!this.error && Boolean(this.limits), (el) => el.children(this.limits.map(meter)));
  }
}
