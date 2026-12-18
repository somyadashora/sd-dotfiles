// sd-side: the task lists Claude Code agents keep, as data. Pure, with no
// Herdr in it, so tests/shell-smoke.sh runs it under node; tasks.js reads the
// files with SCRIPT and draws the lists on the board and in the sidebar.
//
// Where Claude Code keeps them (its Task tools, TaskCreate / TaskUpdate):
//   ${CLAUDE_CONFIG_DIR:-~/.claude}/sessions/<pid>.json   {"pid", "sessionId", ...}
//   ${CLAUDE_CONFIG_DIR:-~/.claude}/tasks/<sessionId>/<n>.json
//     {"id", "subject", "description", "activeForm", "status", "blocks", "blockedBy"}
// The pid is the agent's terminal's foreground process (Claude Code), else a
// child of it. After the task reader of Herdr Power Tools' spaces-sidebar
// (stefanoginella/herdr-powertools, Apache-2.0: task-data.js and tasks.js),
// which also reads Codex and OMP; this one reads Claude Code alone. The look
// on the board is after the Plans panel of FBisca/herdr-app-mods.

// One run per machine: `sh -c SCRIPT sd-side <pid> <stamp> ...`, a pair per
// agent, `-` for no stamp. For each it prints
//   S <pid> <session> <stamp>       the session found, with a stamp of its files
//   = <pid>                         ... and nothing changed since <stamp>
//   M <pid> <mtime> <file>          each task file's mtime (seconds)
//   F <pid> <file> <json>           each task file, on one line
//   N <pid>                         no Claude Code session for that pid
// (tab-separated). The stamp is a checksum of the files, so an unchanged list
// costs a cat and a cksum. A JSON string holds no raw line break, so joining a
// file's lines keeps it JSON.
export const SCRIPT = [
  "c=${CLAUDE_CONFIG_DIR:-$HOME/.claude}; LC_ALL=C; export LC_ALL",
  "if stat -c %Y / >/dev/null 2>&1; then st() { stat -c '%Y %n' -- \"$@\"; }; else st() { stat -f '%m %N' -- \"$@\"; }; fi",
  "while [ $# -ge 2 ]; do",
  "  pid=$1; prev=$2; shift 2",
  "  case $pid in ''|*[!0-9]*) continue ;; esac",
  "  m=$c/sessions/$pid.json",
  "  if [ ! -f \"$m\" ]; then",
  "    for k in $(ps -A -o pid= -o ppid= 2>/dev/null | awk -v p=\"$pid\" '$2 == p { print $1 }'); do",
  "      if [ -f \"$c/sessions/$k.json\" ]; then m=$c/sessions/$k.json; break; fi",
  "    done",
  "  fi",
  "  sid=",
  "  [ -f \"$m\" ] && sid=$(head -c 32768 \"$m\" | tr -d '\\r\\n' | sed -n 's/.*\"sessionId\" *: *\"\\([A-Za-z0-9_.-]*\\)\".*/\\1/p')",
  "  case $sid in ''|.|..) printf 'N\\t%s\\n' \"$pid\"; continue ;; esac",
  "  d=$c/tasks/$sid",
  "  if ls \"$d\"/*.json >/dev/null 2>&1; then s=$sid.$(cat \"$d\"/*.json 2>/dev/null | cksum | tr ' ' .); else s=$sid.none; fi",
  "  printf 'S\\t%s\\t%s\\t%s\\n' \"$pid\" \"$sid\" \"$s\"",
  "  if [ \"$s\" = \"$prev\" ]; then printf '=\\t%s\\n' \"$pid\"; continue; fi",
  "  [ \"$s\" = \"$sid.none\" ] && continue",
  "  st \"$d\"/*.json 2>/dev/null | awk -v p=\"$pid\" '{ t = $1; f = $0; sub(/^[0-9]+ /, \"\", f); sub(/.*\\//, \"\", f); printf \"M\\t%s\\t%s\\t%s\\n\", p, t, f }'",
  "  awk -v p=\"$pid\" 'FNR == 1 { if (NR > 1) printf \"\\n\"; f = FILENAME; sub(/.*\\//, \"\", f); printf \"F\\t%s\\t%s\\t\", p, f } { gsub(/[\\t\\r]/, \" \"); printf \"%s\", $0 } END { if (NR) printf \"\\n\" }' \"$d\"/*.json 2>/dev/null",
  "done",
].join("\n");

// SCRIPT's output: pid -> { sid, stamp, same, files: [{ name, mtime, json }] },
// or { none: true } where no session was found.
export function readOutput(stdout) {
  const out = new Map();
  const at = (pid) => {
    if (!out.has(pid)) out.set(pid, { sid: null, stamp: null, same: false, none: false, files: new Map() });
    return out.get(pid);
  };
  for (const line of String(stdout ?? "").split("\n")) {
    const f = line.split("\t");
    if (f.length < 2 || !/^\d+$/.test(f[1])) continue;
    const e = at(f[1]);
    if (f[0] === "N") e.none = true;
    else if (f[0] === "S" && f.length >= 4) Object.assign(e, { sid: f[2], stamp: f[3] });
    else if (f[0] === "=") e.same = true;
    else if (f[0] === "M" && f.length >= 4 && /^\d+$/.test(f[2])) {
      const name = f.slice(3).join("\t");
      e.files.set(name, { ...(e.files.get(name) ?? {}), name, mtime: Number(f[2]) });
    } else if (f[0] === "F" && f.length >= 4) {
      const name = f[2];
      e.files.set(name, { ...(e.files.get(name) ?? {}), name, json: f.slice(3).join("\t") });
    }
  }
  for (const e of out.values()) e.files = [...e.files.values()];
  return out;
}

// Claude Code's words for a task's state; a deleted task is left out.
const STATUS = { completed: "done", in_progress: "active", pending: "pending" };
const text = (v, max) => (typeof v === "string" && v.trim() ? (v.trim().length > max ? `${v.trim().slice(0, max - 1)}…` : v.trim()) : null);

// The task files, in the order of their ids.
export function toTasks(files) {
  const list = [];
  for (const f of files ?? []) {
    let j;
    try { j = JSON.parse(f.json); } catch { continue; }
    const id = j?.id != null ? String(j.id) : String(f.name ?? "").replace(/\.json$/, "");
    const subject = text(j?.subject, 200);
    if (!subject || j?.status === "deleted" || !/^\d+$/.test(id)) continue;
    list.push({
      id, subject, status: STATUS[j?.status] ?? "pending",
      form: text(j?.activeForm, 200), description: text(j?.description, 1200),
      blockedBy: (Array.isArray(j?.blockedBy) ? j.blockedBy : []).map(String),
      mtime: typeof f.mtime === "number" ? f.mtime : 0,
    });
  }
  return list.sort((a, b) => Number(a.id) - Number(b.id));
}

// Where the list Claude Code is working through begins. The files are one
// list for the whole session, and Claude Code's own rule is that a task made
// once every earlier one is done starts a new list. The files carry no
// creation time (every update rewrites the file, so its mtime is the last
// change), but a pending task was never updated: its mtime is when it was
// made, and a task is made no later than any task after it. So a task starts
// a list when every task before it is done and it was made — by its own
// mtime, or a pending task's after it — no earlier than they were last
// changed. With no such evidence (no pending task left), the start found
// before holds; with none ever, the list is the whole file.
export function listStart(tasks, prev = null) {
  const n = tasks.length;
  const bound = new Array(n);
  for (let i = n - 1, p = Infinity; i >= 0; i--) {
    bound[i] = p;
    if (tasks[i].status === "pending" && tasks[i].mtime) p = Math.min(p, tasks[i].mtime);
  }
  let start = null, doneAt = -Infinity, allDone = true;
  for (let i = 0; i < n; i++) {
    const t = tasks[i];
    const made = t.status === "pending" && t.mtime ? t.mtime : bound[i] < t.mtime ? bound[i] : null;
    if (i > 0 && allDone && made != null && made >= doneAt) start = t.id;
    if (t.status !== "done") allDone = false;
    doneAt = Math.max(doneAt, t.mtime);
  }
  const ids = new Set(tasks.map((t) => t.id));
  const keep = prev != null && ids.has(String(prev)) ? String(prev) : null;
  if (start == null) return keep;
  return keep != null && Number(keep) > Number(start) ? keep : start;
}

// The list from its start.
export function fromStart(tasks, start) {
  if (start == null) return tasks;
  const i = tasks.findIndex((t) => t.id === String(start));
  return i < 0 ? tasks : tasks.slice(i);
}

// The start found before carries over only within one list: the same
// session, not cleared since, and the task at that id still the one it was.
// Once the files are gone, a new list in the same session can number from 1
// again, and an old start of 3 would cut its first two tasks off. Matching
// the task as well catches a clear that happened between two reads.
function keptStart(prev, all, same) {
  if (!same || prev.gone || prev.start == null) return null;
  const id = String(prev.start);
  const was = prev.tasks?.find((t) => t.id === id);
  const is = all.find((t) => t.id === id);
  return was && is && was.subject === is.subject ? prev.start : null;
}

// What a read does to the list kept for an agent: `prev` the entry kept so
// far ({ sid, stamp, start, tasks }), `read` the agent's part of readOutput.
// Unchanged files keep it. Files gone with the same session mean Claude Code
// cleared a finished list: keep it, every task done, and start the next list
// from scratch. Another session starts afresh.
export function nextEntry(prev, read, now = Date.now()) {
  if (!read || read.none || !read.sid) return null;
  const same = prev && prev.sid === read.sid;
  if (read.same && same) return { ...prev, at: now };
  if (read.stamp === `${read.sid}.none` || !read.files.length) {
    return same && prev.tasks?.length
      ? { ...prev, stamp: read.stamp, at: now, gone: true, tasks: prev.tasks.map((t) => ({ ...t, status: "done" })) }
      : { sid: read.sid, stamp: read.stamp, start: null, tasks: [], at: now };
  }
  const all = toTasks(read.files);
  const start = listStart(all, keptStart(prev, all, same));
  return { sid: read.sid, stamp: read.stamp, start, tasks: fromStart(all, start), at: now };
}

// ---- how a task is drawn ----
// A pending task is ready when every task it waits on is done (or not in the
// list), else waiting. A task in progress is drawn so only while its agent
// works: while the agent needs you it waits on you (blocked), and once the
// agent stopped it is "stopped" (Power Tools' drawnStatus).
export function stateOf(task, byId, agent) {
  if (task.status === "done") return "done";
  if (task.status === "active") return agent === "working" ? "active" : agent === "waiting" ? "blocked" : "stopped";
  const open = task.blockedBy.filter((id) => byId.get(id) && byId.get(id).status !== "done");
  return open.length ? "waiting" : "ready";
}
export function openBlockers(task, byId) {
  return task.blockedBy.filter((id) => byId.get(id) && byId.get(id).status !== "done");
}

// Done / total, and the task the agent is on: the one in progress, else the
// next to do.
export function progress(tasks) {
  const done = tasks.filter((t) => t.status === "done").length;
  const cur = tasks.find((t) => t.status === "active") ?? tasks.find((t) => t.status === "pending") ?? null;
  return { done, total: tasks.length, current: cur, finished: tasks.length > 0 && done === tasks.length };
}

// What a list shows in at most `max` lines, an "N earlier" and an "N more"
// line included: every task while they fit; past that, the task in progress
// and the two after it, as many before them as fit, and the rest folded
// (Power Tools' `windowed`).
export function windowed(tasks, all = false, max = 8) {
  const n = tasks.length;
  if (all || n <= max) return { earlier: 0, shown: tasks, more: 0 };
  const at = tasks.findIndex((t) => t.status === "active");
  const cur = at < 0 ? tasks.findIndex((t) => t.status !== "done") : at;
  const here = cur < 0 ? n : cur;
  if (here + 3 <= max - 1) return { earlier: 0, shown: tasks.slice(0, max - 1), more: n - (max - 1) };
  const to = Math.min(n, here + 3);
  const from = to - (max - 1 - (to < n ? 1 : 0));
  return { earlier: from, shown: tasks.slice(from, to), more: n - to };
}
