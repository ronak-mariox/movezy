import { Request, Response, NextFunction } from "express";
import * as AccountDeletion from "../services/account-deletion.service";
import { notifyAdmins, partnerName } from "../services/admin-alert.service";

/**
 * "Delete my account" for both apps. GET tells the confirm screen what's in
 * the way (live trip, unpaid earnings) and what money would be lost; POST
 * schedules the deletion and closes the login.
 */

const ownerOf = (req: Request): { kind: "user" | "driver"; id: string } => {
  const driverId = (req as any).driverId;
  if (driverId) return { kind: "driver", id: String(driverId) };
  return { kind: "user", id: String((req as any).user._id) };
};

export const getDeletionCheck = async (
  req: Request,
  _res: Response,
  next: NextFunction,
) => {
  const { kind, id } = ownerOf(req);
  req.rData = await AccountDeletion.checkDeletion(kind, id);
  next();
};

export const requestDeletion = async (
  req: Request,
  _res: Response,
  next: NextFunction,
) => {
  const { kind, id } = ownerOf(req);
  const result = await AccountDeletion.requestDeletion(kind, id);
  if (result.blockers.length) {
    req.rCode = 0;
    req.msg = result.blockers[0];
    req.rData = { blockers: result.blockers };
    return next();
  }
  const when = result.scheduledFor!.toLocaleDateString("en-IN", {
    day: "numeric",
    month: "short",
    year: "numeric",
  });
  void notifyAdmins({
    section: kind === "user" ? "app-users" : "riders",
    type: kind === "user" ? "CUSTOMER_DELETION" : "PARTNER_DELETION",
    audience: kind === "user" ? "customer" : "driver",
    severity: "warning",
    title: `${kind === "user" ? "Customer" : "Partner"} requested account deletion`,
    message:
      (kind === "user" ? "" : `${await partnerName(id)} · `) +
      `Deletes on ${when} unless they sign in again`,
    link: kind === "user" ? `/admin/users/${id}` : "/admin/riders",
    entityId: String(id),
  });

  req.msg = `Your account will be deleted on ${result.scheduledFor!.toLocaleDateString(
    "en-IN",
    { day: "numeric", month: "long", year: "numeric" },
  )}. Sign in again before then to keep it.`;
  req.rData = { scheduledFor: result.scheduledFor };
  next();
};
