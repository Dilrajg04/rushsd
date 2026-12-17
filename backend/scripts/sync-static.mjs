// Copy the static schedule built by the Python data layer into the Worker bundle.
//   cd scripts && python -m rushsd build-static
//   cd ../backend && npm run sync-static
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const src = resolve(here, "../../scripts/data/ucsd_blue_line.json");
const dest = resolve(here, "../data/ucsd_blue_line.json");

let data;
try {
  data = JSON.parse(readFileSync(src, "utf8"));
} catch (err) {
  console.error(`Cannot read ${src}. Run \`cd scripts && python -m rushsd build-static\` first.\n${err.message}`);
  process.exit(1);
}
for (const key of ["routeIds", "stops", "trips", "schedule", "calendar"]) {
  if (!data[key]) {
    console.error(`${src} is missing "${key}"; rebuild it.`);
    process.exit(1);
  }
}
mkdirSync(dirname(dest), { recursive: true });
const out = JSON.stringify(data);
writeFileSync(dest, out + "\n");
const times = Object.values(data.schedule).reduce((n, rows) => n + rows.length, 0);
console.log(
  `Synced ${data.stops.length} stops, ${Object.keys(data.trips).length} trips, ${times} stop times ` +
    `(${Math.round(out.length / 1024)} KB, generated ${data.generatedAt}) -> data/ucsd_blue_line.json`,
);
