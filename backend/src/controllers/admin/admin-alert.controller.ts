import { Request, Response } from "express";
import { Types } from "mongoose";
import AdminAlert from "../../models/admin-alert.model";
import {
  AlertAudience,
  SECTION_AUDIENCE as SECTION_AUDIENCE_FOR_QUERY,
  TYPE_AUDIENCE as TYPE_AUDIENCE_FOR_QUERY,
  present,
  sectionsFor,
} from "../../services/admin-alert.service";

/**
 * The admin alert feed (bell + sidebar counts). Every query is limited to the
 * sections the signed-in admin's role can open.
 */
const scope = (req: Request) => {
  const admin: any = (req as any).admin || {};
  const adminId = String(admin._id || (req as any).adminId || "");
  return { adminId, sections: sectionsFor(admin) };
};

const unreadFilter = (adminId: string) =>
  Types.ObjectId.isValid(adminId)
    ? { readBy: { $ne: new Types.ObjectId(adminId) } }
    : {};

const escapeRegex = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

/**
 * Mongo filter for one audience. Rows written before `audience` was stored
 * are matched the same way audienceOf() classifies them.
 */
const legacyMatch = (audience: "customer" | "driver"): any[] => {
  const out: any[] = [];
  const types = Object.entries(TYPE_AUDIENCE_FOR_QUERY)
    .filter(([, a]) => a === audience)
    .map(([t]) => t);
  if (types.length) out.push({ type: { $in: types } });
  const secs = Object.entries(SECTION_AUDIENCE_FOR_QUERY)
    .filter(([, a]) => a === audience)
    .map(([s]) => s);
  if (secs.length) out.push({ section: { $in: secs } });
  out.push({
    type: { $in: ["TICKET_NEW", "TICKET_REPLY"] },
    message: { $regex: audience === "driver" ? "^Partner" : "^Customer" },
  });
  return out;
};

const audienceFilter = (audience: AlertAudience) => {
  const legacy =
    audience === "general"
      ? { audience: { $exists: false }, $nor: [...legacyMatch("customer"), ...legacyMatch("driver")] }
      : { audience: { $exists: false }, $or: legacyMatch(audience) };
  return { $or: [{ audience }, legacy] };
};

/**
 * GET /admin/alerts
 *   ?section=orders            one section, or a comma list (orders,sos)
 *   &audience=customer|driver|general
 *   &q=text                    search title + message
 *   &unread=1
 *   &before=<ISO date>         older page (cursor = last row's `at`)
 *   &limit=
 */
export const listAlerts = async (req: Request, res: Response) => {
  const { adminId, sections } = scope(req);
  const limit = Math.min(Math.max(Number(req.query.limit) || 30, 1), 100);
  const wanted = req.query.section
    ? String(req.query.section).split(",").map((s) => s.trim()).filter(Boolean)
    : null;
  const allowed = wanted ? sections.filter((s) => wanted.includes(s)) : sections;

  const and: any[] = [{ section: { $in: allowed } }];
  if (String(req.query.unread || "") === "1") and.push(unreadFilter(adminId));

  const audience = String(req.query.audience || "");
  if (audience === "customer" || audience === "driver" || audience === "general") {
    and.push(audienceFilter(audience));
  }

  const q = String(req.query.q || "").trim().slice(0, 80);
  if (q) {
    const rx = new RegExp(escapeRegex(q), "i");
    and.push({ $or: [{ title: rx }, { message: rx }] });
  }

  const before = req.query.before ? new Date(String(req.query.before)) : null;
  if (before && Number.isFinite(before.getTime())) and.push({ at: { $lt: before } });

  let rows: any[] = allowed.length
    ? await AdminAlert.find({ $and: and }).sort({ at: -1 }).limit(limit + 1).lean()
    : [];
  const hasMore = rows.length > limit;
  rows = rows.slice(0, limit);

  res.locals.data = {
    alerts: rows.map((a) => present(a, adminId)),
    sections,
    hasMore,
  };
};

/** GET /admin/alerts/counts — unread per section, plus the total. */
export const alertCounts = async (req: Request, res: Response) => {
  const { adminId, sections } = scope(req);
  const counts: Record<string, number> = {};
  for (const s of sections) counts[s] = 0;
  if (sections.length) {
    const rows = await AdminAlert.aggregate([
      { $match: { section: { $in: sections }, ...unreadFilter(adminId) } },
      { $group: { _id: "$section", n: { $sum: 1 } } },
    ]);
    for (const r of rows) counts[r._id] = r.n;
  }
  const total = Object.values(counts).reduce((a, b) => a + b, 0);
  res.locals.data = { counts, total, sections };
};

/**
 * PUT /admin/alerts/read — body { ids?: string[], section?: string, all?: true }.
 * Marks read for THIS admin only; colleagues keep their own unread state.
 */
export const markAlertsRead = async (req: Request, res: Response) => {
  const { adminId, sections } = scope(req);
  if (!Types.ObjectId.isValid(adminId)) {
    return res.status(401).json({ success: false, message: "Authentication required" });
  }
  const body = req.body || {};
  const filter: any = { section: { $in: sections }, ...unreadFilter(adminId) };

  if (Array.isArray(body.ids) && body.ids.length) {
    filter._id = { $in: body.ids.filter((id: any) => Types.ObjectId.isValid(String(id))) };
  } else if (body.section) {
    if (!sections.includes(String(body.section))) {
      res.locals.data = { updated: 0 };
      return;
    }
    filter.section = String(body.section);
  } else if (body.all !== true) {
    return res.status(400).json({ success: false, message: "Nothing to mark as read." });
  }

  const out = await AdminAlert.updateMany(filter, {
    $addToSet: { readBy: new Types.ObjectId(adminId) },
  });
  res.locals.data = { updated: out.modifiedCount || 0 };
};
