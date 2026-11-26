// Builds api/dist/lambda: one bundled file plus the kit's JSON. Terraform zips that folder.
import { cpSync, mkdirSync, rmSync } from "node:fs";
import path from "node:path";
import { build } from "esbuild";

const root = path.resolve(import.meta.dirname, "..");
const out = path.join(root, "api/dist/lambda");
const data = path.join(root, "site-viewer-lite-starter/data");

rmSync(out, { recursive: true, force: true });
mkdirSync(path.join(out, "data"), { recursive: true });

await build({
  entryPoints: [path.join(root, "api/src/lambda.ts")],
  outfile: path.join(out, "lambda.mjs"),
  bundle: true,
  platform: "node",
  target: "node22",
  format: "esm",
  // The Lambda runtime already ships the AWS SDK: smaller package, nothing to keep updated.
  external: ["@aws-sdk/*"],
  // Some dependencies are CommonJS and expect require() and __dirname to exist.
  banner: {
    js: 'import { createRequire as __cr } from "node:module"; import { fileURLToPath as __fp } from "node:url"; const require = __cr(import.meta.url); const __filename = __fp(import.meta.url); const __dirname = __fp(new URL(".", import.meta.url));',
  },
});

// Explicit list: nothing else in data/ (such as the clouds) ends up in the package.
for (const name of ["users.json", "projects.json", "spaces"]) {
  cpSync(path.join(data, name), path.join(out, "data", name), {
    recursive: true,
  });
}
