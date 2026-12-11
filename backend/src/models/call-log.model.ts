import mongoose, { Schema, Types } from "mongoose";

/**
 * One in-app voice call (Agora) between the two parties of a booking.
 *
 * Calls run inside the apps, so no phone number is involved at any point.
 * Kept so support can answer "did the driver try to call?" and so the call
 * flow (ringing → answered → ended) has one source of truth across both apps.
 *
 * mode BRIDGE / DIRECT are from the old telephony bridge and only appear on
 * historic rows.
 */
export type CallStatus =
  | "RINGING"
  | "ONGOING"
  | "ENDED"
  | "MISSED"
  | "DECLINED"
  | "CANCELLED"
  | "FAILED";

export interface ICallLog {
  _id?: Types.ObjectId;
  bookingId: Types.ObjectId;
  initiatorType: "USER" | "DRIVER";
  initiatorId: Types.ObjectId;
  targetType: "USER" | "DRIVER";
  targetId: Types.ObjectId;
  mode: "AGORA" | "BRIDGE" | "DIRECT" | "UNAVAILABLE";
  provider?: string;
  providerCallId?: string;
  /** Agora channel name (unique per call). */
  channel?: string;
  status?: CallStatus;
  answeredAt?: Date;
  endedAt?: Date;
  /** Talk time in seconds (answered → ended). */
  durationSec?: number;
  endedBy?: "USER" | "DRIVER" | "SYSTEM";
  error?: string;
  createdAt?: Date;
  updatedAt?: Date;
}

const CallLogSchema = new Schema<ICallLog>(
  {
    bookingId: { type: Schema.Types.ObjectId, ref: "Booking", required: true, index: true },
    initiatorType: { type: String, enum: ["USER", "DRIVER"], required: true },
    initiatorId: { type: Schema.Types.ObjectId, required: true },
    targetType: { type: String, enum: ["USER", "DRIVER"], required: true },
    targetId: { type: Schema.Types.ObjectId, required: true },
    mode: { type: String, enum: ["AGORA", "BRIDGE", "DIRECT", "UNAVAILABLE"], required: true },
    provider: String,
    providerCallId: String,
    channel: String,
    status: {
      type: String,
      enum: ["RINGING", "ONGOING", "ENDED", "MISSED", "DECLINED", "CANCELLED", "FAILED"],
      index: true,
    },
    answeredAt: Date,
    endedAt: Date,
    durationSec: Number,
    endedBy: { type: String, enum: ["USER", "DRIVER", "SYSTEM"] },
    error: String,
  },
  { timestamps: true },
);

CallLogSchema.index({ bookingId: 1, initiatorId: 1, createdAt: -1 });
CallLogSchema.index({ bookingId: 1, status: 1 });

const CallLog = mongoose.model<ICallLog>("CallLog", CallLogSchema);
export default CallLog;
