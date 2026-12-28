// E2E-1226 guard: every edge-function source file must PARSE. A mid-line comment once swallowed the closing "});" of
// supabase/functions/hq-system-health/index.ts; the suites never import that function, so they all stayed green while the
// deployed function could not start. This test runs `deno lint` (a pure syntax parse + lint, no type check, no network)
// over every .ts file under supabase/functions and fails on any PARSE error. Lint findings themselves are ignored here:
// only the JSON "errors" list (files that could not be parsed) counts. Needs --allow-run=deno (package.json test:edge, CI).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

const FUNCTIONS = new URL("../../supabase/functions/", import.meta.url);

function tsFiles(dir: URL, out: string[] = []): string[] {
  for (const e of Deno.readDirSync(dir)) {
    const u = new URL(e.name + (e.isDirectory ? "/" : ""), dir);
    if (e.isDirectory) tsFiles(u, out);
    else if (e.isFile && /\.(ts|tsx|mts)$/.test(e.name)) out.push(u.pathname);
  }
  return out;
}

type LintJson = { version: number; diagnostics: unknown[]; errors: { file_path: string; message: string }[] };
async function lint(args: string[], stdin?: string): Promise<LintJson> {
  const cmd = new Deno.Command("deno", {
    args: ["lint", "--json", "--no-config", ...args],
    stdin: stdin === undefined ? "null" : "piped", stdout: "piped", stderr: "null",
    env: { NO_COLOR: "1", DENO_NO_PACKAGE_JSON: "1" },
  });
  const p = cmd.spawn();
  if (stdin !== undefined) { const w = p.stdin.getWriter(); await w.write(new TextEncoder().encode(stdin)); await w.close(); }
  const { stdout } = await p.output();
  const text = new TextDecoder().decode(stdout);
  try { return JSON.parse(text) as LintJson; } catch { throw new Error("deno lint did not answer JSON: " + text.slice(0, 300)); }
}

Deno.test("the parse check itself catches the hq-system-health mistake (a comment that swallows the closing brackets)", async () => {
  const broken = 'Deno.serve(async (req: Request) => {\n  if (!req.ok) return json({ error: "no" }, 500); // the old comment ends the line });\n';
  const r = await lint(["--ext=ts", "-"], broken);
  assertEquals(r.version, 1);
  assert(r.errors.length === 1 && /SyntaxError/.test(r.errors[0].message), "a parse error must be reported: " + JSON.stringify(r.errors));
  const fine = await lint(["--ext=ts", "-"], "export const ok = (a: number): number => a + 1;\n");
  assertEquals(fine.errors, []);
});

Deno.test("every supabase/functions/**/*.ts file parses (every function's index.ts included)", async () => {
  const files = tsFiles(FUNCTIONS).sort();
  const indexes = files.filter((f) => f.endsWith("/index.ts"));
  // every function folder (not _shared) has an index.ts, and all of them are in the list
  const folders = [...Deno.readDirSync(FUNCTIONS)].filter((e) => e.isDirectory && !e.name.startsWith("_")).map((e) => e.name).sort();
  assert(folders.length >= 30, "found only " + folders.length + " function folders");
  for (const f of folders) assert(indexes.some((p) => p.endsWith("/functions/" + f + "/index.ts")), f + "/index.ts is missing");
  const r = await lint(files);
  assertEquals(r.version, 1);
  assertEquals(r.errors.map((e) => e.file_path + ": " + e.message.split("\n")[0]), [], "edge-function files that do not parse");
});
