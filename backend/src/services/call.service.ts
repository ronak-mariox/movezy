import { Types } from "mongoose";
import { RtcRole, RtcTokenBuilder } from "agora-token";
import config from "../config";
import CallLog, { CallStatus, ICallLog } from "../models/call-log.model";
import BookingModel from "../models/booking.model";
import DriverModel from "../models/driver.model";
import User from "../models/Users";
import { emitToUser } from "../utils/socket.util";
import { sendDataPush } from "./notification.service";

/**
 * In-app voice calls between a booking's customer and partner, over Agora.
 *
 * No phone number is involved anywhere: each side joins an Agora voice
 * channel created for this one call, with a short-lived token the server
 * issues only to the two parties of the booking.
 *
 * Flow (and why it is fast):
 *   1. Caller POSTs start. The server creates the call, signs BOTH tokens,
 *      and sends the invite — callee token included — over the socket (live
 *      apps, milliseconds) and a high-priority data push (closed apps), in
 *      parallel. The caller gets its token in the same response and joins
 *      the channel straight away, so its media path is up while it rings.
 *   2. Callee accepts: the app joins the channel immediately with the token
 *      from the invite and tells the server in parallel — no round trip
 *      between "Accept" and hearing the caller.
 *   3. Either side ends; the other gets call:ended. Unanswered calls are
 *      marked MISSED after RING_TIMEOUT_SEC.
 *
 * Socket events (to room user:<id>, which users and partners both join):
 *   call:incoming  {callId, bookingId, appId, channel, token, uid, callerName, ...}
 *   call:accepted  {callId}
 *   call:ended     {callId, reason: declined|cancelled|missed|ended|busy|failed}
 */

export const RING_TIMEOUT_SEC = 35;
/** Token lifetime. A call is capped well under this by the apps. */
const TOKEN_TTL_SEC = 2 * 60 * 60;
const ACTIVE_BOOKING = ["ASSIGNED", "DRIVER_ARRIVED", "PICKED", "IN_PROGRESS"];
const LIVE: CallStatus[] = ["RINGING", "ONGOING"];

// Fixed Agora uids per side; every call has its own channel, so they can't clash.
const UID = { USER: 1001, DRIVER: 2002 } as const;

// Rate limit: a party may start at most N calls per booking per window.
const MAX_CALLS_PER_WINDOW = 8;
const WINDOW_MS = 10 * 60 * 1000;

type Role = "USER" | "DRIVER";

export class CallError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}

export const isCallingConfigured = (): boolean =>
  Boolean(config.agora.appId && config.agora.appCertificate);

const tokenFor = (channel: string, uid: number): string =>
  RtcTokenBuilder.buildTokenWithUid(
    config.agora.appId,
    config.agora.appCertificate,
    channel,
    uid,
    RtcRole.PUBLISHER,
    TOKEN_TTL_SEC,
    TOKEN_TTL_SEC,
  );

const other = (r: Role): Role => (r === "USER" ? "DRIVER" : "USER");

/** Ring timers for this instance; the DB status is the source of truth. */
const ringTimers = new Map<string, NodeJS.Timeout>();

const clearRing = (callId: string) => {
  const t = ringTimers.get(callId);
  if (t) clearTimeout(t);
  ringTimers.delete(callId);
};

/** Push a "stop ringing" to the callee's phone (closes the incoming-call UI). */
const pushCancel = async (call: ICallLog, reason: string) => {
  const Model: any = call.targetType === "DRIVER" ? DriverModel : User;
  const target: any = await Model.findById(call.targetId).select("fcmToken").lean();
  if (target?.fcmToken) {
    await sendDataPush(
      target.fcmToken,
      { type: "CALL_CANCELLED", callId: String(call._id), reason },
      { ttlSeconds: 60 },
    );
  }
};

/** Move a call out of RINGING/ONGOING once; returns the updated row or null. */
const finish = async (
  callId: string,
  from: CallStatus[],
  to: CallStatus,
  endedBy: "USER" | "DRIVER" | "SYSTEM",
): Promise<ICallLog | null> => {
  const now = new Date();
  const row = await CallLog.findOneAndUpdate(
    { _id: callId, status: { $in: from } },
    { $set: { status: to, endedAt: now, endedBy } },
    { new: true },
  ).lean();
  if (!row) return null;
  clearRing(callId);
  if (row.answeredAt) {
    const sec = Math.max(0, Math.round((now.getTime() - new Date(row.answeredAt).getTime()) / 1000));
    await CallLog.updateOne({ _id: callId }, { $set: { durationSec: sec } });
    row.durationSec = sec;
  }
  return row as ICallLog;
};

const notifyEnded = (call: ICallLog, reason: string) => {
  const payload = { callId: String(call._id), bookingId: String(call.bookingId), reason };
  emitToUser(String(call.initiatorId), "call:ended", payload);
  emitToUser(String(call.targetId), "call:ended", payload);
};

/** Names/photos only — never a phone number. */
const partyCard = async (role: Role, id: Types.ObjectId) => {
  if (role === "DRIVER") {
    const d: any = await DriverModel.findById(id).select("fullName profilePhoto fcmToken").lean();
    return {
      name: (d?.fullName || "").trim() || "Your Movezy partner",
      photo: d?.profilePhoto || "",
      fcmToken: d?.fcmToken || "",
    };
  }
  const u: any = await User.findById(id).select("fullName profileImage fcmToken").lean();
  return {
    name: (u?.fullName || "").trim() || "Movezy customer",
    photo: u?.profileImage || "",
    fcmToken: u?.fcmToken || "",
  };
};

/**
 * Start a call from one party of a booking to the other.
 * Returns everything the caller needs to join the channel at once.
 */
export const startCall = async (params: {
  bookingId: string;
  callerRole: Role;
  callerId: string;
}) => {
  if (!Types.ObjectId.isValid(params.bookingId)) throw new CallError(404, "Booking not found");
  if (!isCallingConfigured()) {
    throw new CallError(503, "Calling is not available right now. Please use chat.");
  }

  const callerId = new Types.ObjectId(params.callerId);
  const booking: any = await BookingModel.findOne({
    _id: params.bookingId,
    ...(params.callerRole === "USER" ? { userId: callerId } : { driverId: callerId }),
  })
    .select("bookingNumber status userId driverId")
    .lean();
  if (!booking) throw new CallError(404, "Booking not found");
  if (!ACTIVE_BOOKING.includes(String(booking.status)) || !booking.driverId) {
    throw new CallError(400, "Calls are available only during an active trip.");
  }

  const targetRole = other(params.callerRole);
  const targetId: Types.ObjectId = targetRole === "USER" ? booking.userId : booking.driverId;
  const bookingId = booking._id as Types.ObjectId;

  // One live call per booking. A stale one (app crashed mid-call) is closed;
  // a fresh one means the other side is calling or already talking.
  // Everything below the booking lookup is independent: fetch it in one go
  // (each sequential DB round trip adds to the time before the phone rings).
  const [live, recent, caller, target] = await Promise.all([
    CallLog.findOne({ bookingId, status: { $in: LIVE } }).sort({ createdAt: -1 }).lean(),
    CallLog.countDocuments({
      bookingId,
      initiatorId: callerId,
      createdAt: { $gte: new Date(Date.now() - WINDOW_MS) },
    }),
    partyCard(params.callerRole, callerId),
    partyCard(targetRole, targetId),
  ]);
  if (live) {
    const ageMs = Date.now() - new Date(live.createdAt as any).getTime();
    const stale =
      (live.status === "RINGING" && ageMs > (RING_TIMEOUT_SEC + 15) * 1000) ||
      (live.status === "ONGOING" && ageMs > TOKEN_TTL_SEC * 1000);
    if (!stale) throw new CallError(409, "A call on this booking is already in progress.");
    const closed = await finish(String(live._id), LIVE, live.status === "RINGING" ? "MISSED" : "ENDED", "SYSTEM");
    if (closed) notifyEnded(closed, "ended");
  }

  if (recent >= MAX_CALLS_PER_WINDOW) {
    throw new CallError(429, "Too many call attempts. Please use chat or try again in a few minutes.");
  }

  // Id generated up front so the channel name goes in with the single insert.
  const callObjectId = new Types.ObjectId();
  const callId = String(callObjectId);
  // Short, unique, Agora-safe (letters/digits/_ under 64 bytes).
  const channel = `mz_${callId}`;
  await CallLog.create({
    _id: callObjectId,
    channel,
    bookingId,
    initiatorType: params.callerRole,
    initiatorId: callerId,
    targetType: targetRole,
    targetId,
    mode: "AGORA",
    provider: "agora",
    status: "RINGING",
  });

  const appId = config.agora.appId;
  const callerUid = UID[params.callerRole];
  const targetUid = UID[targetRole];
  const callerToken = tokenFor(channel, callerUid);
  const targetToken = tokenFor(channel, targetUid);

  const invite = {
    callId,
    bookingId: String(bookingId),
    bookingNumber: String(booking.bookingNumber || ""),
    appId,
    channel,
    token: targetToken,
    uid: targetUid,
    peerUid: callerUid,
    callerName: caller.name,
    callerPhoto: caller.photo,
    callerRole: params.callerRole,
    ringTimeoutSec: RING_TIMEOUT_SEC,
    expiresAt: new Date(Date.now() + RING_TIMEOUT_SEC * 1000).toISOString(),
  };

  // Socket and push in parallel: whichever reaches the phone first rings it;
  // the apps de-duplicate by callId.
  emitToUser(String(targetId), "call:incoming", invite);
  if (target.fcmToken) {
    void sendDataPush(
      target.fcmToken,
      Object.fromEntries(
        Object.entries({ type: "CALL_INCOMING", ...invite }).map(([k, v]) => [k, String(v)]),
      ),
      {
        ttlSeconds: RING_TIMEOUT_SEC,
        iosAlert: { title: `${caller.name} is calling`, body: "Movezy call — open the app to answer" },
      },
    );
  }

  // Missed if nobody answers in time.
  ringTimers.set(
    callId,
    setTimeout(async () => {
      ringTimers.delete(callId);
      const row = await finish(callId, ["RINGING"], "MISSED", "SYSTEM").catch(() => null);
      if (row) {
        notifyEnded(row, "missed");
        void pushCancel(row, "missed");
      }
    }, RING_TIMEOUT_SEC * 1000),
  );

  return {
    mode: "AGORA" as const,
    callId,
    bookingId: String(bookingId),
    appId,
    channel,
    token: callerToken,
    uid: callerUid,
    peerUid: targetUid,
    peerName: target.name,
    peerPhoto: target.photo,
    ringTimeoutSec: RING_TIMEOUT_SEC,
    message: "Calling…",
  };
};

/** The call, if `role/id` is one of its two parties. */
const loadForParty = async (callId: string, role: Role, id: string) => {
  if (!Types.ObjectId.isValid(callId)) throw new CallError(404, "Call not found");
  const call = await CallLog.findById(callId).lean();
  if (!call) throw new CallError(404, "Call not found");
  const isCaller = call.initiatorType === role && String(call.initiatorId) === String(id);
  const isCallee = call.targetType === role && String(call.targetId) === String(id);
  if (!isCaller && !isCallee) throw new CallError(404, "Call not found");
  return { call: call as ICallLog, isCaller, isCallee };
};

export type CallAction = "accept" | "decline" | "cancel" | "end";

/**
 * accept / decline (callee), cancel (caller, before answer), end (either,
 * any time). Idempotent: repeating an action, or acting on a call that has
 * already finished, returns the current status instead of failing — two
 * phones racing to hang up is normal.
 */
export const actOnCall = async (callId: string, action: CallAction, role: Role, id: string) => {
  const { call, isCaller, isCallee } = await loadForParty(callId, role, id);

  if (action === "accept") {
    if (!isCallee) throw new CallError(403, "Only the person being called can answer.");
    const row = await CallLog.findOneAndUpdate(
      { _id: callId, status: "RINGING" },
      { $set: { status: "ONGOING", answeredAt: new Date() } },
      { new: true },
    ).lean();
    if (!row) {
      // Too late: caller hung up or it timed out.
      const fresh = await CallLog.findById(callId).select("status").lean();
      return { status: fresh?.status || "ENDED", ok: fresh?.status === "ONGOING" };
    }
    clearRing(callId);
    emitToUser(String(call.initiatorId), "call:accepted", { callId });
    // The callee's other devices stop ringing.
    emitToUser(String(call.targetId), "call:answered-elsewhere", { callId });
    return { status: "ONGOING", ok: true };
  }

  if (action === "decline") {
    if (!isCallee) throw new CallError(403, "Only the person being called can decline.");
    const row = await finish(callId, ["RINGING"], "DECLINED", role);
    if (row) notifyEnded(row, "declined");
    return { status: row?.status || call.status, ok: true };
  }

  if (action === "cancel" && isCaller) {
    const row = await finish(callId, ["RINGING"], "CANCELLED", role);
    if (row) {
      notifyEnded(row, "cancelled");
      void pushCancel(row, "cancelled");
      return { status: "CANCELLED", ok: true };
    }
    // Already answered: treat as hang-up.
  }

  // end (or cancel after answer)
  const row =
    (await finish(callId, ["ONGOING"], "ENDED", role)) ||
    (await finish(callId, ["RINGING"], isCaller ? "CANCELLED" : "DECLINED", role));
  if (row) {
    notifyEnded(row, "ended");
    if (row.status === "CANCELLED") void pushCancel(row, "cancelled");
  }
  return { status: row?.status || call.status, ok: true, durationSec: row?.durationSec };
};

/** Current state — the app checks this when opened from a stale invite. */
export const getCall = async (callId: string, role: Role, id: string) => {
  const { call } = await loadForParty(callId, role, id);
  return {
    callId,
    status: call.status,
    bookingId: String(call.bookingId),
    durationSec: call.durationSec || 0,
  };
};
