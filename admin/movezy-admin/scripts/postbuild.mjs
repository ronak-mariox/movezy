/**
 * The admin panel is served at "/admin/". Vite emits the app at
 * dist/index.html with assets resolving to /admin/assets (base "/admin/").
 * This moves the output to dist/admin/* so the folder layout matches the
 * URLs. The public website is a separate project (website/movezy-website),
 * built and deployed on its own.
 */
import { promises as fs } from "node:fs";
import path from "node:path";

const dist = path.resolve("dist");
const target = path.join(dist, "admin");

const entries = await fs.readdir(dist);
if (!entries.includes("index.html")) {
  console.error("postbuild: dist/index.html missing — run vite build first");
  process.exit(1);
}
await fs.rm(target, { recursive: true, force: true });
await fs.mkdir(target, { recursive: true });
for (const name of entries) {
  if (name === "admin") continue;
  await fs.rename(path.join(dist, name), path.join(target, name));
}
console.log("postbuild: admin panel laid out as dist/admin (served at /admin)");
