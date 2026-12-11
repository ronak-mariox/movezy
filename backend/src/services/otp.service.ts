import config from "../config";
import { sendTemplateSms, SmsTemplateKey } from "./sms.service";

/**
 * Login OTP delivery, switched by OTP_MODE in .env:
 *
 *   OTP_MODE=dev   No SMS is sent. Every login accepts DEV_OTP (default 123456)
 *                  — for local work and testing without MSG91.
 *   OTP_MODE=real  A random OTP goes out by SMS through MSG91, and only that
 *                  OTP is accepted. Needs MSG91_AUTH_KEY and MSG91_TEMPLATE_ID
 *                  (one template for both apps); if a send fails, the app is told so instead of waiting
 *                  for an SMS that never comes.
 *
 * The switch is independent of NODE_ENV, so a staging server can run real SMS
 * and a production-like box can still be tested with the dev OTP (it warns
 * loudly when that happens).
 */

export type OtpMode = "dev" | "real";

export const otpMode = (): OtpMode => config.auth.otpMode;

/** True when `otp` is the shared dev OTP and dev mode is on. */
export const isDevOtp = (otp: unknown): boolean =>
  otpMode() === "dev" &&
  Boolean(config.auth.devOtp) &&
  String(otp ?? "").trim() === String(config.auth.devOtp);

/** What real mode needs from .env for login OTPs, by variable name. */
export const missingOtpConfig = (): string[] => {
  const missing: string[] = [];
  if (!config.sms.msg91AuthKey) missing.push("MSG91_AUTH_KEY");
  if (!config.sms.msg91Templates.LOGIN_OTP) missing.push("MSG91_TEMPLATE_ID");
  return missing;
};

/**
 * Deliver a login OTP. Returns false only in real mode when the SMS did not go
 * out; the caller then reports the failure to the app.
 */
export const deliverLoginOtp = async (
  mobileNumber: string,
  otp: string,
  app: "customer" | "driver",
): Promise<boolean> => {
  // Both apps use the same MSG91 template (MSG91_TEMPLATE_ID).
  const template: SmsTemplateKey = "LOGIN_OTP";
  if (otpMode() === "dev") {
    console.log(
      `[otp:dev] ${app} login OTP for ${mobileNumber} — no SMS sent; use the dev OTP to log in`,
    );
    return true;
  }
  try {
    return await sendTemplateSms(mobileNumber, template, { otp });
  } catch (err: any) {
    console.error(`[otp] ${app} login OTP send failed: ${err?.message || err}`);
    return false;
  }
};

/** Message the apps show when a real-mode OTP could not be sent. */
export const OTP_SEND_FAILED =
  "We couldn't send the OTP right now. Please try again in a minute.";

/** One clear line at startup saying which mode is on and what is missing. */
export const logOtpModeOnStartup = (): void => {
  if (otpMode() === "dev") {
    const line = `OTP mode: DEV — no SMS is sent; every login accepts the dev OTP (DEV_OTP).`;
    if (config.env === "production") {
      console.warn(
        `\n⚠️  ${line}\n⚠️  This server runs NODE_ENV=production: anyone can log in to any account with the dev OTP. Set OTP_MODE=real.\n`,
      );
    } else {
      console.log(`🔑 ${line}`);
    }
    return;
  }
  const missing = missingOtpConfig();
  if (missing.length) {
    console.warn(
      `\n⚠️  OTP mode: REAL, but MSG91 is not fully configured — missing ${missing.join(", ")}.` +
        `\n⚠️  Logins will fail with "couldn't send the OTP" until these are set in .env.\n`,
    );
  } else {
    console.log(
      `📱 OTP mode: REAL — login OTPs (both apps) go by SMS through MSG91${
        config.sms.msg91SenderId ? ` as ${config.sms.msg91SenderId}` : ""
      }.`,
    );
  }
};
