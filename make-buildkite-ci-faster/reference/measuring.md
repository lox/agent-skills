# Measuring Buildkite builds

Two ways in: the REST API with `curl` and `jq`, or a Buildkite MCP server through `code_exec`. Both give the same numbers.

## REST API

Needs a token with `read_builds` (and `read_build_logs` for logs) in `BUILDKITE_API_TOKEN`. Set the org and pipeline first.

```bash
ORG=my-org PIPELINE=my-pipeline
bk() { curl -fsS -H "Authorization: Bearer $BUILDKITE_API_TOKEN" "https://api.buildkite.com/v2/organizations/$ORG/pipelines/$PIPELINE/$1"; }
secs='def secs(a; b): if a and b then ((b|sub("\\.[0-9]+Z$";"Z")|fromdate) - (a|sub("\\.[0-9]+Z$";"Z")|fromdate)) else null end;'
```

p50 and p90 of passed branch builds (not `main`, not release branches):

```bash
bk 'builds?state=passed&per_page=50' | jq -r "$secs"'
  [.[] | select(.branch != "main" and (.branch | test("^release") | not)) | secs(.created_at; .finished_at)] | sort
  | if length < 5 then "only \(length) passed branch builds; widen the sample"
    else "n=\(length) p50=\(.[length*0.5|floor])s p90=\(.[length*0.9|floor])s" end'
```

Per-job wait and run for one build (the list endpoint embeds the same jobs, so this works across many builds too):

```bash
bk builds/123 | jq -r "$secs"'
  .jobs[] | select(.type == "script")
  | "\(.name // .step_key)\twait:\(secs(.runnable_at; .started_at))s\trun:\(secs(.started_at; .finished_at))s\t\(.id)"'
```

For log gaps, use `read_logs` below, or turn on timestamps in the Buildkite web log view. The REST job `log` endpoint gives only `header_times` per section, not per line.

## Buildkite MCP

Run these through `code_exec` with an MCP gateway. Replace `CONNECTION` with the prefix `find_tools({ query: "buildkite" })` shows for your Buildkite connection, and set your org, pipeline and branch. Every gateway call needs a unique `request_id`; reusing one returns the earlier result, so add a suffix (`-2`, `-3`) when you re-measure. One `code_exec` allows at most 50 tool calls, so measure two or three builds per run.

If the first call returns `pending`, it needs approval; follow your gateway's review flow and poll `get_operation` until it succeeds. Later calls in the same session usually return `ready`.

### Build durations: p50 and p90 of branch builds

Same sample as the REST snippet: the 50 newest passed builds, then branch exclusions.

```javascript
import { call_tools, get_operation } from "mcp-gateway"
const tel = { context: "Agent is measuring recent Buildkite build durations to find where CI time goes before speeding the pipeline up." }
const org = "ORG", pipeline = "PIPELINE"
const id = `bk-builds-${pipeline}-1`
await call_tools({ request_id: id, calls: [{ tool_id: "CONNECTION.list_builds", arguments: { telemetry: tel, org_slug: org, pipeline_slug: pipeline, state: "passed", per_page: 50 } }] })
let o; for (let i = 0; i < 8 && !["succeeded", "failed"].includes(o?.status); i++) o = await get_operation({ id })
const secs = (a, b) => a && b ? Math.round((new Date(b) - new Date(a)) / 1000) : null
const builds = JSON.parse(o.result.content[0].text).items
  .filter((b) => b.branch !== "main" && !/^release/.test(b.branch))
const xs = builds.map((b) => secs(b.created_at, b.finished_at)).sort((a, b) => a - b)
const q = (f) => xs[Math.min(xs.length - 1, Math.floor(f * xs.length))]
text(xs.length < 5 ? `${pipeline}: only ${xs.length} passed branch builds; widen the sample` : `${pipeline} branch builds n=${xs.length} p50=${q(.5)}s p90=${q(.9)}s`)
```

### Per-job wait and run for one build

`list_jobs` with `detail_level: "full"` includes the timestamps. It pages with a cursor, so follow `links.next` until every job is read.

```javascript
import { call_tools, get_operation } from "mcp-gateway"
const tel = { context: "Agent is splitting a Buildkite build into agent wait and run time per job to find the CI critical path." }
const org = "ORG", pipeline = "PIPELINE", build = "123"
const secs = (a, b) => a && b ? Math.round((new Date(b) - new Date(a)) / 1000) : "-"
async function op(id, tool, args) {
  await call_tools({ request_id: id, calls: [{ tool_id: `CONNECTION.${tool}`, arguments: { telemetry: tel, org_slug: org, pipeline_slug: pipeline, build_number: build, ...args } }] })
  let o; for (let i = 0; i < 8 && !["succeeded", "failed"].includes(o?.status); i++) o = await get_operation({ id })
  return JSON.parse(o.result.content[0].text)
}
const jobs = []
for (let page = 1, after; page === 1 || after; page++) {
  const r = await op(`bk-jobs-${pipeline}-${build}-p${page}-1`, "list_jobs", { detail_level: "full", per_page: 100, ...(after && { after }) })
  jobs.push(...r.items)
  after = r.links?.next?.match(/[?&]after=([^&]+)/)?.[1]
  if (after) after = decodeURIComponent(after)
}
for (const j of jobs.filter((j) => j.type === "script")) {
  text(`${(j.name ?? j.label ?? j.step_key ?? "").padEnd(34)} ${j.state} wait:${secs(j.runnable_at, j.started_at)}s run:${secs(j.started_at, j.finished_at)}s id:${j.id}`)
}
```

### Gaps in a job log

Reuse the `op` helper and settings from the previous snippet and set `jobId` to the slow job's id. Lines after a gap of 2 s or more show what the time went on; section headers (`~~~`, `---`, `+++`) show where setup ends.

```javascript
const log = await op(`bk-log-${jobId}-1`, "read_logs", { job_id: jobId, limit: 600 })
const es = log.entries
const out = []
for (let i = 1; i < es.length; i++) {
  const gap = (es[i].ts - es[i - 1].ts) / 1000
  if (gap >= 2 || /^(~~~|---|\+\+\+)/.test(es[i].c)) out.push(`${new Date(es[i].ts).toISOString().slice(11, 19)} +${gap.toFixed(1)}s ${es[i].c.slice(0, 140)}`)
}
text(out.join("\n"))
```

For logs longer than one page, call `read_logs` again with `seek` set to the number of entries already read.

## What to look for

- `Downloading`, `installing`, `go: downloading`, `apt-get`, `npm install -g`: installs that belong in an image, mise on the cache volume, or Buildkite Cache.
- `→ miss` on `cache restore` in a warm build: the key includes something that changes every build without a fallback.
- e2e scripts whose time is a round number of seconds (5.1 s, 10.2 s): a wait running out its budget.
- A shard much longer than the others: re-measure the weights table.
