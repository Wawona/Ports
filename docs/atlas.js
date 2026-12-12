function deploymentVerdict(progress, deployment, progressSha) {
  if (!deployment) return { state: "missing", current: false };
  if (deployment.progress_sha256 !== progressSha || deployment.evidence_digest !== progress.evidence_digest) {
    return { state: "mismatched", current: false };
  }
  if (deployment.engineering_source_sha !== progress.engineering_source_revision) {
    return { state: "stale", current: false };
  }
  return { state: "matching", current: false, publication: deployment.publication || "artifact_generated" };
}

async function sha256Hex(text) {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

const dataP = (async () => {
  const progressText = await (await fetch(new URL("progress.json", document.baseURI))).text();
  const progress = JSON.parse(progressText);
  const progressSha = await sha256Hex(progressText);
  let deployment = null;
  const response = await fetch(new URL("deployment.json", document.baseURI));
  if (response.ok) deployment = await response.json();
  const verdict = deploymentVerdict(progress, deployment, progressSha);
  return { progress, deployment, verdict };
})();
const state = { view: "map", q: "", color: "maturity", zoom: [], selected: null, data: null };

function $(id) { return document.getElementById(id); }

function groups(projects) {
  const cats = new Map();
  for (const p of projects) {
    if (!match(p)) continue;
    if (!cats.has(p.category)) cats.set(p.category, new Map());
    const fam = cats.get(p.category);
    if (!fam.has(p.family)) fam.set(p.family, []);
    fam.get(p.family).push(p);
  }
  return cats;
}

function match(p) {
  const q = state.q.trim().toLowerCase();
  if (!q) return true;
  return (p.name + " " + p.id + " " + p.family + " " + p.language + " " + (p.upstream || ""))
    .toLowerCase().includes(q);
}

function colorOf(p) {
  if (state.color === "maturity") return "m" + p.maturity;
  const gate = {
    wayland: "wayland_compiles",
    x11: "x11_compiles",
    quartz: "wayland_only_config",
    build: "compiles_arm64",
  }[state.color];
  if (!gate) return "m" + p.maturity;
  const g = p.gates.find((x) => x.id === gate);
  if (!g || !g.applicable) return "s-unknown";
  return "s-" + g.state;
}

function worst(items) {
  const ranks = items.map((p) => p.maturity);
  const m = Math.max(...ranks);
  return { maturity: m, id: items[0].category, name: items.length + "" };
}

function layout(items, x, y, w, h, out) {
  if (!items.length || w < 1 || h < 1) return;
  const total = items.reduce((s, it) => s + it.value, 0) || 1;
  const alongX = w >= h;
  let offset = 0;
  for (const it of items) {
    const frac = it.value / total;
    const cw = alongX ? w * frac : w;
    const ch = alongX ? h : h * frac;
    const cx = alongX ? x + offset : x;
    const cy = alongX ? y : y + offset;
    out.push({ x: cx, y: cy, w: cw, h: ch, item: it });
    offset += alongX ? cw : ch;
  }
}

function currentNodes() {
  const cats = groups(state.data.projects);
  if (!state.zoom.length) {
    return [...cats.entries()].map(([id, fams]) => {
      const projects = [...fams.values()].flat();
      return { id, name: id, value: Math.max(projects.length, 1), projects, kind: "category" };
    });
  }
  if (state.zoom.length === 1) {
    const fams = cats.get(state.zoom[0]) || new Map();
    return [...fams.entries()].map(([id, projects]) => ({
      id, name: id, value: projects.length, projects, kind: "family",
    }));
  }
  const fams = cats.get(state.zoom[0]) || new Map();
  const projects = fams.get(state.zoom[1]) || [];
  return projects.map((p) => ({ id: p.id, name: p.name, value: 1, projects: [p], kind: "project" }));
}

function draw() {
  const stage = $("stage");
  stage.innerHTML = "";
  const nodes = currentNodes().sort((a, b) => b.value - a.value);
  const rects = [];
  layout(nodes, 0, 0, stage.clientWidth, stage.clientHeight, rects);
  for (const r of rects) {
    const el = document.createElement("button");
    el.className = "cell " + (r.item.kind === "project" ? colorOf(r.item.projects[0]) : "m" + (r.item.projects.reduce((m, p) => Math.max(m, p.maturity), 0)));
    el.style.left = r.x + "px";
    el.style.top = r.y + "px";
    el.style.width = Math.max(r.w, 0) + "px";
    el.style.height = Math.max(r.h, 0) + "px";
    el.textContent = r.item.name;
    el.title = r.item.kind === "project"
      ? `${r.item.projects[0].name} L${r.item.projects[0].maturity} ${r.item.projects[0].build_status}`
      : `${r.item.projects.length} projects`;
    el.addEventListener("click", () => selectNode(r.item));
    stage.appendChild(el);
  }
  crumbs();
}

function selectNode(item) {
  if (item.kind === "category") state.zoom = [item.id];
  else if (item.kind === "family") state.zoom = [state.zoom[0], item.id];
  else {
    state.selected = item.projects[0].id;
    location.hash = "#/p/" + state.selected;
  }
  draw();
  detail();
}

function crumbs() {
  const c = $("crumbs");
  c.innerHTML = "";
  const add = (label, zoom) => {
    const b = document.createElement("button");
    b.textContent = label;
    b.addEventListener("click", () => { state.zoom = zoom; draw(); });
    c.appendChild(b);
  };
  add("All", []);
  if (state.zoom[0]) add(state.zoom[0], [state.zoom[0]]);
  if (state.zoom[1]) add(state.zoom[1], state.zoom.slice());
}

function detail() {
  const box = $("detail");
  const p = state.data.projects.find((x) => x.id === state.selected);
  if (!p) { box.innerHTML = "<p>Select a project. Gray means catalogued, not verified.</p>"; return; }
  const gates = p.gates.filter((g) => g.applicable).map((g) =>
    `<li>${g.id}: ${g.state}</li>`).join("");
  const na = p.gates.filter((g) => !g.applicable).length;
  box.innerHTML = `<h2>${p.name}</h2>
    <p>L${p.maturity}. Completion ${p.completed_weight}/${p.applicable_weight} applicable gate weight.
    Build ${p.build_status}. Runtime ${p.runtime_status}.</p>
    <p><a href="${p.upstream}">Upstream</a>
    ${p.patches ? "Patches " + p.patches : "No portability patch."}
    ${p.revision ? "Revision " + p.revision : "Revision not pinned."}</p>
    <p>${p.category} / ${p.family} / ${p.language}</p>
    <p>Depends: ${p.depends.join(", ") || "none recorded"}</p>
    <ul>${gates}</ul>
    <p>${na} gates not applicable.</p>
    <p><a href="#/p/${p.id}">Link</a></p>`;
}

function show(view) {
  state.view = view;
  for (const id of ["map", "list", "matrix", "graph", "blockers", "timeline"]) {
    $(id).hidden = id !== view;
  }
  document.querySelectorAll("nav button[data-view]").forEach((b) => {
    b.setAttribute("aria-current", b.dataset.view === view ? "true" : "false");
  });
  if (view === "map") draw();
  if (view === "list") renderList();
  if (view === "matrix") renderMatrix();
  if (view === "graph") renderGraph();
  if (view === "blockers") renderBlockers();
  if (view === "timeline") renderTimeline();
}

function renderList() {
  const rows = state.data.projects.filter(match).sort((a, b) => a.name.localeCompare(b.name));
  $("list").innerHTML = `<table><tr><th>Project</th><th>L</th><th>Build</th><th>Weight</th></tr>` +
    rows.map((p) => `<tr><td><a href="#/p/${p.id}">${p.name}</a></td><td>${p.maturity}</td><td>${p.build_status}</td><td>${p.completed_weight}/${p.applicable_weight}</td></tr>`).join("") +
    "</table>";
}

function renderMatrix() {
  const cols = ["compiles_arm64", "wayland_compiles", "wayland_socket", "shm_present", "x11_compiles", "wayland_only_config", "graphical_verified"];
  const rows = state.data.projects.filter(match);
  $("matrix").innerHTML = `<table><tr><th>Project</th>${cols.map((c) => `<th>${c}</th>`).join("")}</tr>` +
    rows.map((p) => `<tr><td><a href="#/p/${p.id}">${p.id}</a></td>` +
      cols.map((c) => {
        const g = p.gates.find((x) => x.id === c);
        const t = !g || !g.applicable ? "n/a" : g.state;
        return `<td>${t}</td>`;
      }).join("") + "</tr>").join("") + "</table>";
}

function renderGraph() {
  const id = state.selected;
  const edges = state.data.dependencies;
  const down = edges.filter((e) => e.to === id).map((e) => e.from);
  const up = edges.filter((e) => e.from === id).map((e) => e.to);
  $("graph").innerHTML = id
    ? `<p>${id}</p><p>Depends on: ${up.join(", ") || "none recorded"}</p><p>Required by: ${down.join(", ") || "none recorded"}</p>`
    : "<p>Select a project to see recorded edges. Most catalog rows have no dependency edges yet.</p>";
}

function renderBlockers() {
  $("blockers").innerHTML = "<ul>" + state.data.blockers.map((b) =>
    `<li><b>${b.id}</b> (${b.state}) ${b.summary} Downstream: ${b.downstream.join(", ")}</li>`).join("") + "</ul>";
}

function renderTimeline() {
  $("timeline").innerHTML = "<ul>" + state.data.engineering_rounds.map((r) =>
    `<li>Round ${r.id}: ${r.summary}</li>`).join("") + "</ul>";
}

function stats() {
  const s = state.data.summary;
  $("stats").innerHTML = [
    ["Catalogued", s.projects],
    ["Audited", s.audited],
    ["Compiled", s.compiled],
    ["Wayland infrastructure", s.wayland_infrastructure_compiled ?? "n/a"],
    ["Toolkit Wayland backends", s.wayland_backend_compiled],
    ["Graphically verified", s.graphically_verified],
    ["Blocked or failed gate", s.blocked],
    ["Gate weight", s.completion_weight_done + "/" + s.completion_weight_applicable],
  ].map(([k, v]) => `<span>${k} <b>${v}</b></span>`).join("");
}

const MATRIX_COLS = ["compiles_arm64", "wayland_compiles", "wayland_socket", "shm_present", "x11_compiles", "wayland_only_config", "graphical_verified"];

function gateCell(p, id) {
  const g = p.gates.find((x) => x.id === id);
  if (!g || !g.applicable) return "n/a";
  return g.state;
}

function statusText(mode) {
  const d = state.data;
  const s = d.summary;
  const rounds = d.engineering_rounds || [];
  const latest = rounds[rounds.length - 1];
  const prev = rounds.length > 1 ? rounds[rounds.length - 2] : null;
  const recorded = d.projects.filter((p) => p.build_status && p.build_status !== "not_started");
  const untouched = d.projects.length - recorded.length;
  const lines = [
    "WAWONA PORTS STATUS",
    "Schema: " + (d.schema_version || 1),
    "Mode: " + (mode === "full" ? "full" : "compact"),
    "Engineering source revision: " + (d.engineering_source_revision || d.integration_revision || "unknown"),
    "Evidence digest: " + (d.evidence_digest || "not recorded"),
    "Deployment metadata: " + (state.deploymentVerdict ? state.deploymentVerdict.state : "not loaded") + " (not a publication confirmation)",
    "Generated: " + (d.generated_at || "unknown"),
    "Build profile: " + (d.build_profile || "not recorded"),
    "Compositor revisions: " + ((d.compositor_observations || []).map((c) => c.revision + " (" + c.role + ")").join("; ") || "not recorded"),
    "Current round: " + (latest ? latest.id : "unknown"),
    "Newly passed: " + ((d.current_deltas && d.current_deltas.newly_passed) || "not recorded"),
    "Newly failed: " + ((d.current_deltas && d.current_deltas.newly_failed) || "not recorded"),
    "Newly stale: " + ((d.current_deltas && d.current_deltas.newly_stale) || "not recorded"),
    "Resolved blockers: " + ((d.current_deltas && d.current_deltas.resolved_blockers) || "not recorded"),
    "Open blockers: " + ((d.current_deltas && d.current_deltas.open_blockers) || "not recorded"),
    "Atlas: https://wawona.github.io/Ports/",
    "Paste this into the next engineering round. Catalog rows are not ports. A native binary is not a reproducible port. Cocoa is not Wayland.",
    "",
    "Catalogued: " + s.projects,
    "Audited: " + s.audited,
    "Compiled artifacts: " + s.compiled,
    "Wayland infrastructure compiled: " + (s.wayland_infrastructure_compiled ?? "unknown"),
    "Toolkit Wayland backends compiled: " + s.wayland_backend_compiled,
    "Configured: " + (s.configured ?? "unknown"),
    "Header packages installed: " + (s.headers_installed ?? "unknown"),
    "Host tools verified: " + (s.host_tools_verified ?? "unknown"),
    "Repeatable recipe builds: " + (s.repeatable_recipe_builds ?? 0),
    "Bit-identical builds: " + (s.bit_identical_builds ?? 0),
    "Resource databases: " + (s.resource_databases ?? 0),
    "Graphically verified: " + s.graphically_verified,
    "Applicable gate weight: " + s.completion_weight_done + " / " + s.completion_weight_applicable,
    "Completion: " + s.completion,
    "",
    "Changed since previous round",
  ];
  if (prev) lines.push("Round " + prev.id + " (previous): " + prev.summary);
  if (latest) lines.push("Round " + latest.id + " (latest): " + latest.summary);
  lines.push("Recorded builds now: " + recorded.length + ". Catalog rows with no build record: " + untouched + ".");
  lines.push("");
  const listed = mode === "full" ? d.projects : recorded;
  lines.push(mode === "full" ? "All projects" : "Recorded projects");
  for (const p of listed.slice().sort((a, b) => a.id.localeCompare(b.id))) {
    const cells = MATRIX_COLS.map((c) => c + "=" + gateCell(p, c)).join(" ");
    lines.push(
      "- " + p.id + " rev=" + (p.revision || "unpinned") +
      " build=" + p.build_status + " runtime=" + p.runtime_status +
      " L" + p.maturity + " weight=" + p.completed_weight + "/" + p.applicable_weight +
      (p.patches ? " patches=" + p.patches : " patches=none") +
      " | " + cells
    );
  }
  lines.push("");
  lines.push("Unchanged");
  lines.push(untouched + " catalogued projects still have build_status not_started. Do not treat them as ports.");
  lines.push("");
  lines.push("Blockers");
  for (const b of d.blockers || []) {
    lines.push("- " + b.id + " [" + b.state + "] " + b.project + ": " + b.summary + " Downstream: " + (b.downstream || []).join(", "));
  }
  lines.push("");
  lines.push("Work next");
  const next = recorded.filter((p) =>
    p.build_status !== "compiled" || p.runtime_status === "stale" || p.runtime_status === "not_tested");
  for (const p of next.sort((a, b) => a.id.localeCompare(b.id))) {
    const failed = p.gates.filter((g) => g.applicable && (g.state === "failed" || g.state === "blocked" || g.state === "not_started"));
    if (!failed.length && p.build_status === "compiled" && p.runtime_status !== "stale" && p.runtime_status !== "not_tested") continue;
    const bits = failed.slice(0, 6).map((g) => g.id + ":" + g.state).join(", ");
    lines.push("- " + p.id + " (" + p.build_status + ", runtime " + p.runtime_status + ")" + (bits ? ": " + bits : ""));
  }
  lines.push("- Do not award graphical verification. graphically_verified is " + s.graphically_verified + ".");
  lines.push("- Do not count libwayland as a toolkit Wayland backend.");
  return lines.join("\n");
}

async function copyStatus(mode) {
  const button = mode === "full" ? $("copy-full") : $("copy-status");
  const text = statusText(mode);
  try {
    await navigator.clipboard.writeText(text);
  } catch (err) {
    const area = document.createElement("textarea");
    area.value = text;
    document.body.appendChild(area);
    area.select();
    document.execCommand("copy");
    area.remove();
  }
  const previous = button.textContent;
  button.textContent = "Copied";
  setTimeout(() => { button.textContent = previous; }, 1200);
}

function route() {
  const h = location.hash.replace(/^#\/?/, "");
  if (h.startsWith("p/")) {
    state.selected = h.slice(2);
    show("map");
    detail();
    return;
  }
  show(h || "map");
}

dataP.then(({ progress, deployment, verdict }) => {
  state.data = progress;
  state.deployment = deployment;
  state.deploymentVerdict = verdict;
  stats();
  $("q").addEventListener("input", () => { state.q = $("q").value; if (state.view === "map") draw(); if (state.view === "list") renderList(); if (state.view === "matrix") renderMatrix(); });
  $("color").addEventListener("change", () => { state.color = $("color").value; if (state.view === "map") draw(); });
  document.querySelectorAll("nav button[data-view]").forEach((b) => b.addEventListener("click", () => { location.hash = "#/" + b.dataset.view; }));
  $("copy-status").addEventListener("click", () => { copyStatus("compact"); });
  $("copy-full").addEventListener("click", () => { copyStatus("full"); });
  $("theme").addEventListener("click", () => {
    const cur = document.documentElement.dataset.theme === "light" ? "dark" : "light";
    document.documentElement.dataset.theme = cur;
  });
  window.addEventListener("hashchange", route);
  window.addEventListener("resize", () => { if (state.view === "map") draw(); });
  route();
  if (!$("map").hidden) draw();
});
