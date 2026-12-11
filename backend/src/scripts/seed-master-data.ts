import "dotenv/config";
import mongoose from "mongoose";
import { City, BodyType, FuelType } from "../models/master-data.model";

/**
 * Seed the onboarding master data the driver app's dropdowns read
 * (GET /driver/master-data): cities of operation, fuel types, body types.
 *
 * With these collections empty the partner app's "Select city of operation"
 * and "Select vehicle fuel type" dropdowns showed no options at all, so no
 * driver could finish vehicle onboarding.
 *
 * Insert-only and idempotent: a row that already exists (matched by name, and
 * state for cities) is left exactly as the admin set it, never updated,
 * re-activated or deleted. Everything here stays editable in the admin panel
 * (System Configuration -> Cities / Fuel Types / Body Types).
 *
 * Run with: npx ts-node src/scripts/seed-master-data.ts
 */

// Launch region (Delhi NCR). Add more cities from the admin panel.
const CITIES: { name: string; state: string; aliases?: string[] }[] = [
  { name: "Delhi", state: "Delhi", aliases: ["new delhi"] },
  { name: "Noida", state: "Uttar Pradesh", aliases: ["gautam buddha nagar"] },
  { name: "Greater Noida", state: "Uttar Pradesh" },
  { name: "Ghaziabad", state: "Uttar Pradesh" },
  { name: "Gurugram", state: "Haryana", aliases: ["gurgaon"] },
  { name: "Faridabad", state: "Haryana" },
];

// Same names the backend validates/normalises against
// (services/vehicle-lifecycle.service FUEL_TYPES).
const FUEL_TYPES = ["Petrol", "Diesel", "CNG", "Electric"];

// Truck-style bodies for 3-wheeler and above. 2-wheelers use Scooter/Bike,
// which the app supplies itself.
const BODY_TYPES = ["Open", "Closed"];

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const sameName = (name: string) => ({ $regex: `^${escape(name)}$`, $options: "i" });

async function main() {
  const url = process.env.DB_URL;
  if (!url) throw new Error("DB_URL is not set");
  await mongoose.connect(url);

  let added = 0;
  let kept = 0;

  for (const [i, c] of CITIES.entries()) {
    const exists = await City.exists({ name: sameName(c.name), state: sameName(c.state) });
    if (exists) { kept++; continue; }
    await City.create({ name: c.name, state: c.state, aliases: c.aliases ?? [], isActive: true, sortOrder: i + 1 });
    console.log(`  + city: ${c.name}, ${c.state}`);
    added++;
  }

  for (const [i, name] of FUEL_TYPES.entries()) {
    if (await FuelType.exists({ name: sameName(name) })) { kept++; continue; }
    await FuelType.create({ name, isActive: true, sortOrder: i + 1 });
    console.log(`  + fuel type: ${name}`);
    added++;
  }

  for (const [i, name] of BODY_TYPES.entries()) {
    if (await BodyType.exists({ name: sameName(name) })) { kept++; continue; }
    await BodyType.create({ name, isActive: true, sortOrder: i + 1 });
    console.log(`  + body type: ${name}`);
    added++;
  }

  console.log(`Done: ${added} added, ${kept} already present (left unchanged).`);
  await mongoose.disconnect();
}

main().catch(async (err) => {
  console.error("seed-master-data failed:", err?.message || err);
  await mongoose.disconnect().catch(() => {});
  process.exit(1);
});
