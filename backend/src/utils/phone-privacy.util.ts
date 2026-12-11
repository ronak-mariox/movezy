/**
 * Phone-number privacy. Customers and partners never see each other's full
 * number: they talk through in-app (Agora) calls and chat, and any number an
 * app does receive is masked.
 */

/** "9876543210" → "XXXXXX3210". Empty stays empty. */
export const maskPhone = (phone: string | null | undefined): string => {
  const digits = String(phone || "").replace(/\D/g, "");
  if (!digits) return "";
  return `XXXXXX${digits.slice(-4)}`;
};

/** The form of a phone number an app may show. */
export const presentPhone = (phone: string | null | undefined): string => maskPhone(phone);
