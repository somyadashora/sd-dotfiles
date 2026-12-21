// sd-side's radio, the pure part (no Herdr imports, so the smoke test runs
// it under node against what bin/sd-radio really prints): its `status` and
// `list` output, and how a station and a title are shown.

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
    volume: Number.isFinite(vol) ? vol : null,
    track: Number(o.track) || 0,
    tracks: Number(o.tracks) || 0,
  };
}

// `sd-radio list` (not a terminal): "* NAME URL" for the one playing, else
// "  NAME URL", and "  private" after one of this machine's own stations
// (~/.config/sd-radio/stations) rather than the public list in the repo.
export function parseStations(text) {
  const out = [];
  for (const line of String(text ?? "").split("\n")) {
    const m = line.match(/^([* ]) (\S+)\s+(\S+)(?:\s+(private))?\s*$/);
    if (m) out.push({ name: m[2], url: m[3], private: Boolean(m[4]) });
  }
  return out;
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
