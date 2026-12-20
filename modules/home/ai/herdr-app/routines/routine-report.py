"""routine-report: run summaries from scheduled Claude routines, on one page.

Routines record each run with `post` (status, headline, summary, action
items, ticket links). `ticket` opens a GitHub issue for a problem, or returns
the open one a routine already filed with the same title. `render` rebuilds
the static dashboard: today's runs per routine, the action items they left,
and the open issues across every configured repo.

Configuration comes from the JSON file in $ROUTINE_DASHBOARD_CONFIG (written
by the zenix `herdr-routines.nix` module):
  {"stateDir", "title", "retentionDays", "url",
   "repos": {"owner/name": "what belongs there"},
   "routines": {"name": {"schedule": "...", "watchRepo": "owner/name" | null}}}

`watch` lets a routine work through its watched issues (open, labelled
`watch:<routine>`, in the routine's `watchRepo`) without a general `gh issue`
permission: it can list and view them, and comment on or close only those.

Layout under stateDir:
  reports/<YYYY-MM-DD>/<routine>/<HHMMSSffffff>.json   one file per run
  tickets.json                                   cached open issues
  site/index.html, site/<YYYY-MM-DD>.html        the dashboard
"""

import argparse
import datetime as dt
import html
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

CONFIG = json.loads(Path(os.environ["ROUTINE_DASHBOARD_CONFIG"]).read_text())
STATE = Path(CONFIG["stateDir"])
REPORTS = STATE / "reports"
SITE = STATE / "site"
TICKETS_CACHE = STATE / "tickets.json"
REPOS = CONFIG.get("repos", {})
ROUTINES = CONFIG.get("routines", {})

STATUSES = ("ok", "attention", "failing")
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]*$")
ISSUE_URL_RE = re.compile(r"github\.com/([^/\s]+/[^/\s]+)/issues/(\d+)")
ROUTINE_LABEL = "routine"
TRIAGE_LABEL = "needs-triage"


def die(msg):
    print(f"routine-report: {msg}", file=sys.stderr)
    sys.exit(1)


def now():
    return dt.datetime.now().astimezone()


def write_atomic(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def read_body(arg):
    if arg is not None:
        return arg
    if sys.stdin.isatty():
        return ""
    return sys.stdin.read()


def check_routine(name):
    if not NAME_RE.match(name):
        die(f"bad routine name {name!r}")
    if name not in ROUTINES:
        print(f"routine-report: note: {name!r} isn't a configured routine", file=sys.stderr)


def check_repo(repo):
    if repo not in REPOS:
        die(f"unknown repo {repo!r}; configured repos:\n" + "\n".join(f"  {r}: {d}" for r, d in REPOS.items()))


# --- GitHub -----------------------------------------------------------------


def gh(*args, stdin=None):
    return subprocess.run(["gh", *args], input=stdin, capture_output=True, text=True)


def fetch_repo_issues(repo):
    p = gh("issue", "list", "-R", repo, "--state", "open", "--limit", "300",
           "--json", "number,title,url,labels,createdAt,updatedAt")
    if p.returncode != 0:
        return {"issues": [], "error": (p.stderr.strip() or "gh failed").splitlines()[-1]}
    issues = json.loads(p.stdout)
    for i in issues:
        i["labels"] = [lb["name"] for lb in i["labels"]]
    return {"issues": issues, "error": None}


def load_tickets():
    try:
        return json.loads(TICKETS_CACHE.read_text())
    except (OSError, ValueError):
        return {"fetched": None, "repos": {}}


def save_tickets(cache):
    write_atomic(TICKETS_CACHE, json.dumps(cache, indent=1))


def refresh_tickets(repos=None):
    cache = load_tickets()
    repos = list(repos or REPOS)
    with ThreadPoolExecutor(max_workers=8) as pool:
        for repo, result in zip(repos, pool.map(fetch_repo_issues, repos)):
            result["fetched"] = now().isoformat(timespec="seconds")
            cache["repos"][repo] = result
    cache["repos"] = {r: v for r, v in cache["repos"].items() if r in REPOS}
    if set(repos) == set(REPOS):
        cache["fetched"] = now().isoformat(timespec="seconds")
    save_tickets(cache)
    return cache


def ensure_labels(repo, labels):
    p = gh("label", "list", "-R", repo, "--limit", "500", "--json", "name")
    have = {lb["name"] for lb in json.loads(p.stdout)} if p.returncode == 0 else set()
    colors = {ROUTINE_LABEL: "5319e7", TRIAGE_LABEL: "fbca04"}
    for lb in labels:
        if lb in have:
            continue
        desc = {ROUTINE_LABEL: "Opened by a scheduled Claude routine",
                TRIAGE_LABEL: "Maintainer needs to evaluate"}.get(
                    lb, f"Opened by the {lb.removeprefix('routine:')} routine")
        gh("label", "create", lb, "-R", repo, "--color", colors.get(lb, "c5def5"), "--description", desc)


def norm_title(t):
    return " ".join(t.casefold().split())


# --- commands ---------------------------------------------------------------


def cmd_post(a):
    check_routine(a.routine)
    t = now()
    tickets = []
    for url in a.ticket:
        m = ISSUE_URL_RE.search(url)
        if not m:
            die(f"not a GitHub issue URL: {url}")
        tickets.append({"repo": m[1], "number": int(m[2]), "url": f"https://github.com/{m[1]}/issues/{m[2]}"})
    report = {
        "routine": a.routine,
        "time": t.isoformat(timespec="seconds"),
        "host": socket.gethostname(),
        "status": a.status,
        "headline": a.headline.strip(),
        "summary": read_body(a.summary).strip(),
        "actions": [x.strip() for x in a.action if x.strip()],
        "tickets": tickets,
    }
    path = REPORTS / t.strftime("%F") / a.routine / f"{t.strftime('%H%M%S%f')}.json"
    write_atomic(path, json.dumps(report, indent=1))
    render()
    print(f"recorded {path}")
    print(f"dashboard: {CONFIG.get('url') or SITE / 'index.html'}")


def cmd_ticket(a):
    check_routine(a.routine)
    check_repo(a.repo)
    rlabel = f"routine:{a.routine}"
    p = gh("issue", "list", "-R", a.repo, "--state", "open", "--label", rlabel,
           "--limit", "300", "--json", "number,title,url")
    if p.returncode == 0:
        for i in json.loads(p.stdout):
            if norm_title(i["title"]) == norm_title(a.title):
                print(i["url"])
                print("(already open; not creating a duplicate)", file=sys.stderr)
                return
    labels = [ROUTINE_LABEL, rlabel, TRIAGE_LABEL, *a.label]
    ensure_labels(a.repo, labels)
    body = read_body(a.body).strip()
    body += (f"\n\n---\n_Opened by the `{a.routine}` routine on {socket.gethostname()}, "
             f"{now().strftime('%Y-%m-%d %H:%M %Z')}._\n")
    args = ["issue", "create", "-R", a.repo, "--title", a.title, "--body-file", "-"]
    for lb in labels:
        args += ["--label", lb]
    p = gh(*args, stdin=body)
    if p.returncode != 0:
        die(f"gh issue create failed: {p.stderr.strip()}")
    print(p.stdout.strip().splitlines()[-1])
    refresh_tickets([a.repo])
    render()


def cmd_comment(a):
    m = ISSUE_URL_RE.search(a.url)
    if not m:
        die(f"not a GitHub issue URL: {a.url}")
    body = read_body(a.body).strip()
    if not body:
        die("empty comment")
    if a.routine:
        body += f"\n\n_— `{a.routine}` routine, {now().strftime('%Y-%m-%d %H:%M %Z')}_"
    check_repo(m[1])
    p = gh("issue", "comment", m[2], "-R", m[1], "--body-file", "-", stdin=body)
    if p.returncode != 0:
        die(f"gh issue comment failed: {p.stderr.strip()}")
    print(p.stdout.strip())


# --- watch ------------------------------------------------------------------


def watch_scope(routine):
    check_routine(routine)
    repo = ROUTINES.get(routine, {}).get("watchRepo")
    if not repo:
        die(f"routine {routine!r} has no watchRepo configured")
    return repo, f"watch:{routine}"


def watched_issue(routine, number):
    """The open issue `number` in the routine's watchRepo, if it carries its watch label."""
    repo, label = watch_scope(routine)
    p = gh("issue", "view", str(number), "-R", repo, "--json", "number,title,url,state,labels")
    if p.returncode != 0:
        die(f"gh issue view failed: {p.stderr.strip()}")
    i = json.loads(p.stdout)
    if label not in {lb["name"] for lb in i["labels"]}:
        die(f"{repo}#{number} isn't labelled {label}")
    if i["state"] != "OPEN":
        die(f"{repo}#{number} isn't open")
    return repo, i


def watch_body(a):
    body = a.body.strip()
    if not body:
        die("empty comment")
    return body + f"\n\n_— `{a.routine}` routine, {now().strftime('%Y-%m-%d %H:%M %Z')}_"


def cmd_watch_list(a):
    repo, label = watch_scope(a.routine)
    p = gh("issue", "list", "-R", repo, "--state", "open", "--label", label,
           "--limit", "100", "--json", "number,title,url")
    if p.returncode != 0:
        die(f"gh issue list failed: {p.stderr.strip()}")
    for i in json.loads(p.stdout):
        print(f"{i['number']}\t{i['title']}\t{i['url']}")


def cmd_watch_view(a):
    repo, i = watched_issue(a.routine, a.number)
    p = gh("issue", "view", str(i["number"]), "-R", repo, "--json", "title,body,comments,url")
    if p.returncode != 0:
        die(f"gh issue view failed: {p.stderr.strip()}")
    d = json.loads(p.stdout)
    print(f"{d['title']}\n{d['url']}\n\n{d['body'].strip()}")
    for c in d["comments"]:
        print(f"\n--- {c['author']['login']}, {c['createdAt']}\n{c['body'].strip()}")


def cmd_watch_comment(a):
    repo, i = watched_issue(a.routine, a.number)
    p = gh("issue", "comment", str(i["number"]), "-R", repo, "--body-file", "-", stdin=watch_body(a))
    if p.returncode != 0:
        die(f"gh issue comment failed: {p.stderr.strip()}")
    print(p.stdout.strip())


def cmd_watch_close(a):
    repo, i = watched_issue(a.routine, a.number)
    p = gh("issue", "close", str(i["number"]), "-R", repo, "--reason", "completed",
           "--comment", watch_body(a))
    if p.returncode != 0:
        die(f"gh issue close failed: {p.stderr.strip()}")
    print(i["url"])
    refresh_tickets([repo])
    render()


def cmd_tickets(a):
    cache = refresh_tickets() if not a.cached else load_tickets()
    for repo in REPOS:
        entry = cache["repos"].get(repo, {})
        if entry.get("error"):
            print(f"{repo}: couldn't list issues: {entry['error']}")
            continue
        for i in entry.get("issues", []):
            routines = [lb.removeprefix("routine:") for lb in i["labels"] if lb.startswith("routine:")]
            if a.routine and a.routine not in routines:
                continue
            tag = f" [routine: {', '.join(routines)}]" if routines else ""
            print(f"{repo}#{i['number']}\t{i['title']}{tag}\t{i['url']}")


def cmd_repos(_a):
    for r, d in REPOS.items():
        print(f"{r}\t{d}")


def cmd_render(a):
    if a.refresh:
        refresh_tickets()
    prune()
    render()
    print(SITE / "index.html")


# --- reports ----------------------------------------------------------------


def report_days():
    if not REPORTS.is_dir():
        return []
    return sorted((d.name for d in REPORTS.iterdir() if re.match(r"^\d{4}-\d\d-\d\d$", d.name)), reverse=True)


def day_runs(day):
    """{routine: [run, ...] oldest first} for one day."""
    out = {}
    base = REPORTS / day
    if not base.is_dir():
        return out
    for rdir in sorted(base.iterdir()):
        runs = []
        for f in sorted(rdir.glob("*.json")):
            try:
                runs.append(json.loads(f.read_text()))
            except (OSError, ValueError):
                continue
        if runs:
            out[rdir.name] = runs
    return out


def last_run_before(routine, day, days):
    for d in days:
        if d < day and (REPORTS / d / routine).is_dir():
            runs = day_runs(d).get(routine)
            if runs:
                return runs[-1]
    return None


def prune():
    keep = int(CONFIG.get("retentionDays", 60))
    cutoff = (now().date() - dt.timedelta(days=keep)).isoformat()
    for d in report_days():
        if d < cutoff:
            shutil.rmtree(REPORTS / d, ignore_errors=True)
            (SITE / f"{d}.html").unlink(missing_ok=True)


# --- rendering --------------------------------------------------------------


def inline(s):
    s = html.escape(s)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"(https?://[^\s<]+)", r'<a href="\1">\1</a>', s)
    return s


def render_text(text):
    """Small, HTML-safe subset of Markdown: paragraphs, bullets, headings, pipe tables, code fences."""
    out, lines, i = [], text.splitlines(), 0
    while i < len(lines):
        line = lines[i]
        st = line.strip()
        if not st:
            i += 1
        elif st.startswith("```"):
            j = i + 1
            while j < len(lines) and not lines[j].strip().startswith("```"):
                j += 1
            out.append("<pre>" + html.escape("\n".join(lines[i + 1:j])) + "</pre>")
            i = j + 1
        elif st.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].strip().startswith("|"):
                cells = [c.strip() for c in lines[i].strip().strip("|").split("|")]
                if not all(re.fullmatch(r":?-+:?", c) for c in cells if c):
                    rows.append(cells)
                i += 1
            if rows:
                head = "".join(f"<th>{inline(c)}</th>" for c in rows[0])
                body = "".join("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in r) + "</tr>" for r in rows[1:])
                out.append(f'<table class="md"><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table>')
        elif re.match(r"^([-*]|\d+\.)\s", st):
            items = []
            while i < len(lines) and re.match(r"^\s*([-*]|\d+\.)\s", lines[i]):
                items.append(re.sub(r"^\s*([-*]|\d+\.)\s+", "", lines[i]))
                i += 1
                while i < len(lines) and lines[i].startswith("  ") and lines[i].strip() \
                        and not re.match(r"^\s*([-*]|\d+\.)\s", lines[i]):
                    items[-1] += " " + lines[i].strip()
                    i += 1
            out.append("<ul>" + "".join(f"<li>{inline(x)}</li>" for x in items) + "</ul>")
        elif st.startswith("#"):
            out.append(f"<h4>{inline(st.lstrip('#').strip())}</h4>")
            i += 1
        else:
            para = []
            while i < len(lines) and lines[i].strip() and not re.match(r"^(```|\||#|([-*]|\d+\.)\s)", lines[i].strip()):
                para.append(inline(lines[i].strip()))
                i += 1
            out.append("<p>" + "<br>".join(para) + "</p>")
    return "\n".join(out)


def esc(s):
    return html.escape(str(s))


def hm(iso):
    return dt.datetime.fromisoformat(iso).strftime("%H:%M")


def ago(iso):
    d = now() - dt.datetime.fromisoformat(iso.replace("Z", "+00:00"))
    if d.days >= 1:
        return f"{d.days}d"
    h = d.seconds // 3600
    return f"{h}h" if h else f"{d.seconds // 60}m"


def pill(status):
    label = {"ok": "OK", "attention": "Needs attention", "failing": "Failing", "none": "No run"}[status]
    return f'<span class="pill s-{status}">{label}</span>'


def ticket_index(cache):
    idx = {}
    for repo, entry in cache["repos"].items():
        for i in entry.get("issues", []):
            idx[(repo, i["number"])] = i
    return idx


def ticket_links(tickets, idx, cache):
    if not tickets:
        return ""
    items = []
    for t in tickets:
        i = idx.get((t["repo"], t["number"]))
        known = t["repo"] in cache["repos"] and not cache["repos"][t["repo"]].get("error")
        if i:
            title = esc(i["title"])
        elif known:
            title = "<em>closed</em>"
        else:
            title = ""
        items.append(f'<li><a href="{esc(t["url"])}">{esc(t["repo"])}#{t["number"]}</a> {title}</li>')
    return '<div class="tickets"><h4>Tickets</h4><ul>' + "".join(items) + "</ul></div>"


def routine_card(name, runs, prev, idx, cache, is_today):
    sched = ROUTINES.get(name, {}).get("schedule", "")
    sched_html = f'<span class="muted">{esc(sched)}</span>' if sched else ""
    if not runs:
        last = f"last run {esc(prev['time'][:10])} ({esc(prev['status'])})" if prev else "never run"
        msg = "No run yet today" if is_today else "Did not run"
        return (f'<section class="card s-none-b"><header><h3>{esc(name)}</h3>{pill("none")}{sched_html}</header>'
                f'<p class="muted">{msg} · {last}</p></section>')
    r = runs[-1]
    actions = ""
    if r["actions"]:
        actions = '<div class="actions"><h4>To do</h4><ul>' + "".join(
            f"<li>{inline(x)}</li>" for x in r["actions"]) + "</ul></div>"
    earlier = ""
    if len(runs) > 1:
        rows = []
        for e in reversed(runs[:-1]):
            body = render_text(e["summary"]) if e["summary"] else ""
            if e["actions"]:
                body += "<ul>" + "".join(f"<li>{inline(x)}</li>" for x in e["actions"]) + "</ul>"
            rows.append(f'<details class="run"><summary><span class="dot s-{e["status"]}"></span>'
                        f'{hm(e["time"])} · {esc(e["headline"])}</summary>{body}</details>')
        earlier = (f'<details class="earlier"><summary>{len(runs) - 1} earlier run(s) today</summary>'
                   + "".join(rows) + "</details>")
    return (f'<section class="card s-{r["status"]}-b"><header><h3>{esc(name)}</h3>{pill(r["status"])}'
            f'<span class="muted">{hm(r["time"])} · {esc(r.get("host", ""))}</span>{sched_html}</header>'
            f'<p class="headline">{inline(r["headline"])}</p>'
            f'<div class="summary">{render_text(r["summary"])}</div>{actions}'
            f'{ticket_links(r["tickets"], idx, cache)}{earlier}</section>')


def tickets_section(cache):
    total = sum(len(e.get("issues", [])) for e in cache["repos"].values())
    by_routine = sum(1 for e in cache["repos"].values() for i in e.get("issues", []) if ROUTINE_LABEL in i["labels"])
    fetched = f"fetched {hm(cache['fetched'])}" if cache.get("fetched") else "not fetched yet"
    parts = [f'<h2>Open tickets <span class="muted">{total} open · {by_routine} from routines · {fetched}</span></h2>']
    for repo in REPOS:
        entry = cache["repos"].get(repo)
        if entry is None:
            continue
        if entry.get("error"):
            parts.append(f'<div class="repo"><h3>{esc(repo)}</h3><p class="muted">couldn\'t list issues: {esc(entry["error"])}</p></div>')
            continue
        issues = sorted(entry["issues"], key=lambda i: i["updatedAt"], reverse=True)
        if not issues:
            continue
        rows = []
        for i in issues:
            labels = "".join(
                f'<span class="label{" lr" if lb == ROUTINE_LABEL or lb.startswith("routine:") else ""}">{esc(lb)}</span>'
                for lb in i["labels"])
            cls = ' class="from-routine"' if ROUTINE_LABEL in i["labels"] else ""
            rows.append(f'<tr{cls}><td class="num"><a href="{esc(i["url"])}">#{i["number"]}</a></td>'
                        f'<td><a href="{esc(i["url"])}">{esc(i["title"])}</a> {labels}</td>'
                        f'<td class="age" title="opened {esc(i["createdAt"][:10])}">{ago(i["updatedAt"])}</td></tr>')
        parts.append(f'<div class="repo"><h3><a href="https://github.com/{esc(repo)}/issues">{esc(repo)}</a> '
                     f'<span class="muted">{len(issues)}</span></h3><table>{"".join(rows)}</table></div>')
    return "\n".join(parts)


CSS = """
:root{color-scheme:dark;--bg:#14161a;--fg:#e4e6ea;--card:#1d2026;--mut:#9097a3;--line:#2c3038;--ok:#3fb950;--att:#e3a33b;--fail:#f06a6a;--none:#7d838d;--link:#79a6ff}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.5 system-ui,sans-serif}
a{color:var(--link);text-decoration:none}a:hover{text-decoration:underline}
.top{display:flex;align-items:baseline;gap:1rem;flex-wrap:wrap;padding:1rem 1.5rem;border-bottom:1px solid var(--line)}
.top h1{margin:0;font-size:1.3rem}.nav{margin-left:auto;display:flex;gap:.8rem}
.wrap{display:grid;grid-template-columns:minmax(0,3fr) minmax(320px,2fr);gap:1.5rem;padding:1.5rem}
@media(max-width:1000px){.wrap{grid-template-columns:1fr}}
.stats{display:flex;gap:.6rem;flex-wrap:wrap;margin-bottom:1rem}
.stat{background:var(--card);border:1px solid var(--line);border-radius:8px;padding:.5rem .9rem;min-width:7rem}
.stat b{display:block;font-size:1.4rem}.stat span{color:var(--mut);font-size:.8rem}
.card{background:var(--card);border:1px solid var(--line);border-left:4px solid var(--none);border-radius:8px;padding:.8rem 1rem;margin-bottom:1rem}
.s-ok-b{border-left-color:var(--ok)}.s-attention-b{border-left-color:var(--att)}.s-failing-b{border-left-color:var(--fail)}
.card header{display:flex;align-items:center;gap:.6rem;flex-wrap:wrap}.card h3{margin:0;font-size:1.05rem}
.pill{font-size:.72rem;font-weight:600;padding:.1rem .5rem;border-radius:99px;color:#fff}
.s-ok{background:var(--ok)}.s-attention{background:var(--att)}.s-failing{background:var(--fail)}.s-none{background:var(--none)}
.dot{display:inline-block;width:.6rem;height:.6rem;border-radius:50%;margin-right:.4rem}
.muted{color:var(--mut);font-weight:normal;font-size:.85rem}.headline{font-weight:600;margin:.5rem 0}
.summary p,.summary ul{margin:.4rem 0}h4{margin:.6rem 0 .2rem;font-size:.9rem}
.actions{background:color-mix(in srgb,var(--att) 10%,transparent);border-radius:6px;padding:.3rem .8rem;margin:.6rem 0}
.actions ul{margin:.2rem 0;padding-left:1.2rem}
code{background:color-mix(in srgb,var(--mut) 15%,transparent);padding:0 .25rem;border-radius:3px;font-size:.9em}
pre{background:color-mix(in srgb,var(--mut) 12%,transparent);padding:.5rem;border-radius:6px;overflow:auto}
table{border-collapse:collapse;width:100%}td,th{padding:.25rem .4rem;border-bottom:1px solid var(--line);text-align:left;vertical-align:top}
table.md{width:auto;margin:.4rem 0}.num,.age{white-space:nowrap;color:var(--mut)}
details summary{cursor:pointer;color:var(--mut)}details.run{margin:.3rem 0 .3rem 1rem}details.run[open] summary{color:var(--fg)}
.repo{background:var(--card);border:1px solid var(--line);border-radius:8px;padding:.5rem .8rem;margin-bottom:1rem}
.repo h3{margin:.2rem 0 .4rem;font-size:.95rem}
.label{font-size:.7rem;border:1px solid var(--line);border-radius:99px;padding:0 .4rem;margin-left:.2rem;color:var(--mut);white-space:nowrap}
.label.lr{border-color:#5319e7;color:#8a63ff}tr.from-routine td:first-child{box-shadow:inset 3px 0 #8a63ff}
.todo{background:var(--card);border:1px solid var(--line);border-left:4px solid var(--att);border-radius:8px;padding:.6rem 1rem;margin-bottom:1rem}
.todo ul{margin:.3rem 0;padding-left:1.2rem}.todo li span{color:var(--mut);font-size:.8rem}
h2{font-size:1.05rem;margin:0 0 .8rem}
"""


def page(day, days, cache):
    today = now().strftime("%F")
    is_today = day == today
    runs = day_runs(day)
    names = list(ROUTINES) if is_today else []
    names += sorted(n for n in runs if n not in names)
    idx = ticket_index(cache)

    order = {"failing": 0, "attention": 1, "ok": 2}
    names.sort(key=lambda n: (order.get(runs[n][-1]["status"], 3) if n in runs else 3, n))

    counts = {s: 0 for s in (*STATUSES, "none")}
    todos = []
    for n in names:
        if n in runs:
            r = runs[n][-1]
            counts[r["status"]] += 1
            todos += [(n, x) for x in r["actions"]]
        else:
            counts["none"] += 1
    open_total = sum(len(e.get("issues", [])) for e in cache["repos"].values())

    cards = "\n".join(
        routine_card(n, runs.get(n, []), last_run_before(n, day, days) if n not in runs else None, idx, cache, is_today)
        for n in names) or '<p class="muted">No routines configured.</p>'
    todo_html = ""
    if todos:
        todo_html = ('<div class="todo"><h2>To do</h2><ul>' + "".join(
            f"<li>{inline(x)} <span>· {esc(n)}</span></li>" for n, x in todos) + "</ul></div>")

    def stat(v, label, cls=""):
        return f'<div class="stat {cls}"><b>{v}</b><span>{label}</span></div>'

    stats = (stat(counts["failing"], "failing") + stat(counts["attention"], "need attention")
             + stat(counts["ok"], "OK") + stat(counts["none"], "not run" if not is_today else "not run yet")
             + stat(len(todos), "to-do items") + stat(open_total, "open tickets"))

    all_days = sorted(set(days) | {today}, reverse=True)
    pos = all_days.index(day)
    nav = []
    if pos + 1 < len(all_days):
        nav.append(f'<a href="{all_days[pos + 1]}.html">← {all_days[pos + 1]}</a>')
    if pos > 0:
        nxt = "index" if all_days[pos - 1] == today else all_days[pos - 1]
        nav.append(f'<a href="{nxt}.html">{all_days[pos - 1]} →</a>')
    if not is_today:
        nav.append('<a href="index.html">Today</a>')
    pretty = dt.date.fromisoformat(day).strftime("%A, %B %-d %Y")
    refresh = '<meta http-equiv="refresh" content="300">' if is_today else ""

    return f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">{refresh}
<title>{esc(CONFIG.get("title", "Routines"))} · {day}</title><style>{CSS}</style></head><body>
<div class="top"><h1>{esc(CONFIG.get("title", "Routines"))}</h1><span>{pretty}</span>
<span class="muted">rendered {now().strftime("%H:%M")}</span><div class="nav">{"".join(nav)}</div></div>
<div class="wrap"><main><div class="stats">{stats}</div>{todo_html}{cards}</main>
<aside>{tickets_section(cache)}</aside></div></body></html>
"""


def render():
    cache = load_tickets()
    days = report_days()
    today = now().strftime("%F")
    SITE.mkdir(parents=True, exist_ok=True)
    for day in days:
        if day != today:
            write_atomic(SITE / f"{day}.html", page(day, days, cache))
    today_html = page(today, days, cache)
    write_atomic(SITE / "index.html", today_html)
    write_atomic(SITE / f"{today}.html", today_html)


# --- CLI --------------------------------------------------------------------


def main():
    ap = argparse.ArgumentParser(prog="routine-report", description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("post", help="record a routine run (summary on stdin)")
    p.add_argument("--routine", required=True)
    p.add_argument("--status", required=True, choices=STATUSES)
    p.add_argument("--headline", required=True, help="one-line result")
    p.add_argument("--action", action="append", default=[], help="a task for a human (repeatable)")
    p.add_argument("--ticket", action="append", default=[], help="GitHub issue URL (repeatable)")
    p.add_argument("--summary", help="summary text (default: stdin)")
    p.set_defaults(func=cmd_post)

    p = sub.add_parser("ticket", help="open an issue, or print the routine's open one with the same title (body on stdin)")
    p.add_argument("--routine", required=True)
    p.add_argument("--repo", required=True)
    p.add_argument("--title", required=True)
    p.add_argument("--label", action="append", default=[], help="extra label (repeatable)")
    p.add_argument("--body", help="issue body (default: stdin)")
    p.set_defaults(func=cmd_ticket)

    p = sub.add_parser("comment", help="comment on an issue (body on stdin)")
    p.add_argument("url")
    p.add_argument("--routine")
    p.add_argument("--body", help="comment text (default: stdin)")
    p.set_defaults(func=cmd_comment)

    p = sub.add_parser("watch", help="the routine's watched issues (labelled watch:<routine>)")
    wsub = p.add_subparsers(dest="watch_cmd", required=True)
    w = wsub.add_parser("list", help="list the open watched issues")
    w.add_argument("--routine", required=True)
    w.set_defaults(func=cmd_watch_list)
    w = wsub.add_parser("view", help="show a watched issue with its comments")
    w.add_argument("number", type=int)
    w.add_argument("--routine", required=True)
    w.set_defaults(func=cmd_watch_view)
    for name, func, what in (("comment", cmd_watch_comment, "comment on"),
                             ("close", cmd_watch_close, "close as completed, with a comment,")):
        w = wsub.add_parser(name, help=f"{what} a watched issue (text only via --body)")
        w.add_argument("number", type=int)
        w.add_argument("--routine", required=True)
        w.add_argument("--body", required=True)
        w.set_defaults(func=func)

    p = sub.add_parser("tickets", help="list open issues across the configured repos")
    p.add_argument("--routine", help="only issues opened by this routine")
    p.add_argument("--cached", action="store_true", help="use the cached list instead of asking GitHub")
    p.set_defaults(func=cmd_tickets)

    p = sub.add_parser("repos", help="list the configured repos and what belongs in each")
    p.set_defaults(func=cmd_repos)

    p = sub.add_parser("render", help="rebuild the dashboard")
    p.add_argument("--refresh", action="store_true", help="re-fetch open issues first")
    p.set_defaults(func=cmd_render)

    a = ap.parse_args()
    a.func(a)


if __name__ == "__main__":
    main()
