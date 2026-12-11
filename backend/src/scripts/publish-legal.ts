import "dotenv/config";
import fs from "fs";
import path from "path";
import mongoose from "mongoose";
import connectDB from "../models";
import { Content } from "../models/content.model";

/**
 * Publish a legal document (Privacy / Terms / Refund …) from an HTML file in
 * docs/legal into the CMS — the same record Admin → Content & Policies edits,
 * and the one the website and both apps read from GET /content/:type.
 *
 * Same effect as pressing Save in the admin panel: updates in place, bumps the
 * version, stamps publishedAt.
 *
 *   npx ts-node src/scripts/publish-legal.ts PRIVACY docs/legal/privacy-policy.html
 *   npx ts-node src/scripts/publish-legal.ts PRIVACY docs/legal/privacy-policy.html --dry-run
 */
const TYPES = ["TERMS", "DRIVER_TERMS", "PRIVACY", "ABOUT", "REFUND", "CANCELLATION"] as const;
const TITLES: Record<string, string> = {
  TERMS: "Terms of Use",
  PRIVACY: "Privacy Policy",
  ABOUT: "About Movezy",
  REFUND: "Refund Policy",
  CANCELLATION: "Cancellation Policy",
};

(async () => {
  const [typeArg, fileArg] = process.argv.slice(2);
  const dryRun = process.argv.includes("--dry-run");
  const type = String(typeArg || "").toUpperCase();
  if (!TYPES.includes(type as any) || !fileArg) {
    console.error(`usage: publish-legal.ts <${TYPES.join("|")}> <file.html> [--dry-run]`);
    process.exit(1);
  }
  const html = fs.readFileSync(path.resolve(fileArg), "utf8").trim();
  const words = html.replace(/<[^>]*>/g, " ").split(/\s+/).filter(Boolean).length;
  if (words < 100) throw new Error(`${fileArg} has only ${words} words — refusing to publish a stub`);

  await connectDB();
  const before: any = await Content.findOne({ type, language: "en" }).select("version publishedAt").lean();
  console.log(`${type}: current version ${before?.version ?? "none"} → publishing ${words} words from ${fileArg}`);
  if (dryRun) {
    console.log("dry run — nothing written");
  } else {
    const updated: any = await Content.findOneAndUpdate(
      { type, language: "en" },
      {
        $set: { title: TITLES[type], content: html, isActive: true, publishedAt: new Date() },
        $inc: { version: 1 },
      },
      { new: true, upsert: true, runValidators: true, setDefaultsOnInsert: true },
    ).lean();
    console.log(`published ${type} version ${updated?.version} at ${updated?.publishedAt?.toISOString()}`);
  }
  await mongoose.disconnect();
})().catch(async (e) => {
  console.error(e?.message || e);
  await mongoose.disconnect().catch(() => {});
  process.exit(1);
});
