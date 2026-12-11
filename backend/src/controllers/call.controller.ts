import { Request, Response } from "express";
import {
  CallAction,
  CallError,
  actOnCall,
  getCall,
  startCall,
} from "../services/call.service";

/**
 * In-app (Agora) calls between a booking's customer and partner. The same
 * handlers serve both apps; the role comes from which auth middleware ran.
 * Responses carry both envelopes the apps read: {success, code, message, data}.
 */

type Role = "USER" | "DRIVER";

const who = (req: Request, role: Role): string =>
  String(role === "DRIVER" ? (req as any).driverId : (req as any).userId || (req as any).user?._id);

const send = (res: Response, status: number, message: string, data: any = {}) =>
  res.status(status).json({ success: status < 400, code: status < 400 ? 1 : 0, message, data });

const fail = (res: Response, e: any) => {
  if (e instanceof CallError) return send(res, e.status, e.message);
  console.error("[call] failed:", e?.message || e);
  return send(res, 500, "Could not complete the call request. Please try again.");
};

const ACTIONS: CallAction[] = ["accept", "decline", "cancel", "end"];

const start = (role: Role) => async (req: Request, res: Response) => {
  try {
    const data = await startCall({
      bookingId: req.params.bookingId,
      callerRole: role,
      callerId: who(req, role),
    });
    return send(res, 200, data.message, data);
  } catch (e) {
    return fail(res, e);
  }
};

const act = (role: Role) => async (req: Request, res: Response) => {
  try {
    const action = String(req.params.action) as CallAction;
    if (!ACTIONS.includes(action)) return send(res, 400, "Unknown call action");
    const data = await actOnCall(req.params.callId, action, role, who(req, role));
    return send(res, 200, "ok", data);
  } catch (e) {
    return fail(res, e);
  }
};

const status = (role: Role) => async (req: Request, res: Response) => {
  try {
    return send(res, 200, "ok", await getCall(req.params.callId, role, who(req, role)));
  } catch (e) {
    return fail(res, e);
  }
};

/** POST /bookings/:bookingId/call — customer calls the partner. */
export const userCallDriver = start("USER");
/** POST /driver/app/bookings/:bookingId/call — partner calls the customer. */
export const driverCallCustomer = start("DRIVER");

/** POST /bookings/calls/:callId/:action  (accept | decline | cancel | end) */
export const userCallAction = act("USER");
/** POST /driver/app/calls/:callId/:action */
export const driverCallAction = act("DRIVER");

/** GET /bookings/calls/:callId */
export const userCallStatus = status("USER");
/** GET /driver/app/calls/:callId */
export const driverCallStatus = status("DRIVER");
