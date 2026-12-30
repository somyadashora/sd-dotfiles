// sd-side's radio, the pure part (no Herdr imports, so the smoke test runs
// it under node against what bin/sd-radio really prints): its `status` and
// `items` output, the tabs and the search, and how a station and a title are
// shown.

// `sd-radio status`: KEY=VALUE lines.
export function parseStatus(text) {
  const o = {};
  for (const line of String(text ?? "").split("\n")) {
    const i = line.indexOf("=");
    if (i > 0) o[line.slice(0, i)] = line.slice(i + 1);
  }
  const vol = o.volume == null || o.volume === "" ? null : Number(o.volume);
  return {
    dir: o.dir ?? "",
    state: o.state === "playing" || o.state === "paused" ? o.state : "stopped",
    title: o.title ?? "",
    station: o.station ?? "",
    kind: o.kind ?? "",
    url: o.url ?? "",
    volume: Number.isFinite(vol) ? vol : null,
    track: Number(o.track) || 0,
    tracks: Number(o.tracks) || 0,
    shuffle: o.shuffle === "on",
  };
}

// `sd-radio items`: KIND NAME URL SOURCE TITLE N, tabs between. KIND is
// radio, playlists or songs (a line of the stations files), or track, a song
// inside the playlist NAME. SOURCE is private for this machine's own file
// (~/.config/sd-radio/stations), public for the list in the repo. N is how
// many songs a playlist has, "" until they were read.
export function parseItems(text) {
  const out = [];
  for (const line of String(text ?? "").split("\n")) {
    const [kind, name, url, source, title = "", n = ""] = line.split("\t");
    if (!url || !["radio", "playlists", "songs", "track"].includes(kind)) continue;
    out.push({ kind, name, url, title, n: n === "" ? null : Number(n), private: source === "private" });
  }
  return out;
}

export const TABS = [["radio", "Radio"], ["playlists", "Playlists"], ["songs", "Songs"]];

// Which tab shows it: Songs has yours, then the ones inside the playlists.
export const tabOf = (it) => (it.kind === "track" ? "songs" : it.kind);

// What a line is, across reads of the list.
export const itemKey = (it) => (it ? `${it.kind}\t${it.name}\t${it.url}` : "");

// The lines of a tab; with a query, whatever the tab, those that have every
// word: in the name or the title first, then the songs of a playlist whose
// name has them. The terminal player's item_filter (bin/sd-radio) is the same.
export function filterItems(items, tab, query) {
  const words = String(query ?? "").toLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) return items.filter((it) => tabOf(it) === tab);
  const has = (s) => words.every((w) => s.toLowerCase().includes(w));
  const first = (it) => has(it.kind === "track" ? it.title : `${it.name} ${it.title}`);
  return [...items.filter(first), ...items.filter((it) => !first(it) && has(`${it.name} ${it.title}`))];
}

// Whether it is what plays. A song inside a playlist by its URL; the player
// knows no kind when an older sd-radio started it.
export function isPlaying(st, it) {
  if (!st || !it || st.state === "stopped" || it.name !== st.station) return false;
  if (it.kind === "track") return st.kind === "playlists" && it.url === st.url;
  return !st.kind || st.kind === it.kind;
}

// Where a station plays from, short: the host, else the file's name.
export function where(url) {
  const m = String(url ?? "").match(/^[a-z][a-z0-9+.-]*:\/\/([^/?#]*)/i);
  if (m) return m[1];
  return String(url ?? "").split("/").pop();
}

// What the line says: the stream's title, else the station.
export function titleOf(st) {
  if (!st || st.state === "stopped") return "";
  return st.title && st.title !== st.station ? st.title : st.station || "Radio";
}
