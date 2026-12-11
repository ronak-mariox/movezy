import PDFDocument from "pdfkit";
import { APP_TIMEZONE } from "../utils/timezone";
import fs from "fs";
import path from "path";
import { IInvoice } from "../models/invoice.model";

/**
 * Invoice PDF rendering.
 *
 * Kept separate from invoice.service so the money math and the presentation
 * stay independent — this module only formats what it is handed.
 */

const INK = "#1F2937";
const MUTED = "#6B7280";
const RULE = "#E5E7EB";
const BRAND = "#EE6A2C";

const PAGE_MARGIN = 50;
const CONTENT_WIDTH = 595.28 - PAGE_MARGIN * 2; // A4 width minus margins

/** ₹ is not in PDFKit's built-in WinAnsi fonts, so use "Rs." rather than a tofu box. */
const money = (n: number): string =>
  `Rs. ${Number(n || 0).toLocaleString("en-IN", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`;

const formatDate = (d?: Date): string => {
  if (!d) return "-";
  const dt = new Date(d);
  if (Number.isNaN(dt.getTime())) return "-";
  // Explicit zone: printed on a UTC host this read 05:36 for an 11:06 trip.
  return dt.toLocaleString("en-IN", {
    timeZone: APP_TIMEZONE,
    day: "2-digit",
    month: "short",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
};

/** Header date as in the design: "15 Nov 2026, 1:57 pm". */
const headerDate = (d?: Date): string => {
  if (!d) return "-";
  const dt = new Date(d);
  if (Number.isNaN(dt.getTime())) return "-";
  const parts = new Intl.DateTimeFormat("en-IN", {
    timeZone: APP_TIMEZONE,
    day: "numeric",
    month: "short",
    year: "numeric",
    hour: "numeric",
    minute: "2-digit",
    hour12: true,
  }).formatToParts(dt);
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? "";
  return `${get("day")} ${get("month")} ${get("year")}, ${get("hour")}:${get("minute")} ${get("dayPeriod").toLowerCase()}`;
};

interface InvoicePdfInput {
  invoice: IInvoice;
  /** Populated booking, if available — used for route/customer detail only. */
  booking?: any;
  /** Company identity from Settings / Tax identity (legal name, address, contact). */
  company?: { name?: string; legalName?: string; address?: string; email?: string; phone?: string };
}

/** One label/amount line. `negative` renders discounts as "- Rs. x". */
const row = (
  doc: PDFKit.PDFDocument,
  label: string,
  amount: number,
  opts: { bold?: boolean; negative?: boolean } = {},
) => {
  const y = doc.y;
  doc
    .font(opts.bold ? "Helvetica-Bold" : "Helvetica")
    .fontSize(10)
    .fillColor(opts.bold ? INK : MUTED)
    .text(label, PAGE_MARGIN, y, { width: CONTENT_WIDTH - 120 });

  doc
    .font(opts.bold ? "Helvetica-Bold" : "Helvetica")
    .fillColor(opts.bold ? INK : MUTED)
    .text(
      `${opts.negative ? "- " : ""}${money(amount)}`,
      PAGE_MARGIN + CONTENT_WIDTH - 120,
      y,
      { width: 120, align: "right" },
    );

  doc.moveDown(0.45);
};

const rule = (doc: PDFKit.PDFDocument) => {
  doc
    .moveTo(PAGE_MARGIN, doc.y)
    .lineTo(PAGE_MARGIN + CONTENT_WIDTH, doc.y)
    .strokeColor(RULE)
    .lineWidth(1)
    .stroke();
  doc.moveDown(0.6);
};

/**
 * Render an invoice to a PDF buffer.
 *
 * Only non-zero charge lines are printed, so a simple trip doesn't show a wall
 * of "Rs. 0.00" rows.
 */
export const renderInvoicePdf = async ({
  invoice,
  booking,
  company,
}: InvoicePdfInput): Promise<Buffer> => {
  const doc = new PDFDocument({ size: "A4", margin: PAGE_MARGIN });
  // Invoices saved before the GSTIN was configured carry the placeholder.
  const rawGstin = String(invoice.companyGstin || "").trim().toUpperCase();
  const companyGstin =
    rawGstin && rawGstin !== "GSTIN-NOT-SET" && rawGstin.length === 15
      ? rawGstin
      : "27ACFFM4170N1ZT";

  const chunks: Buffer[] = [];
  doc.on("data", (c: Buffer) => chunks.push(c));
  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on("end", () => resolve(Buffer.concat(chunks)));
    doc.on("error", reject);
  });

  // ── Header (redesign) ─────────────────────────────────────────────────
  //   [logo]                               TAX INVOICE
  //                                        MZ-INV-2611-00008   (bold)
  //                                        15 Nov 2026, 1:57 pm
  //   Movezy · Goods delivery & logistics
  //   <registered address>
  //   GSTIN <company GSTIN>
  //
  // The logo (assets/logo.png, resolved from the process root so it works
  // from dist/ too) already carries the "Movezy" wordmark; the name is only
  // printed as text if the file is ever missing.
  const top = PAGE_MARGIN;
  // invoice_logo.png is the mark + wordmark without the tagline, as on the
  // client's invoice document; logo.png is the fallback.
  const logoPath = ["invoice_logo.png", "logo.png"]
    .map((f) => path.join(process.cwd(), "assets", f))
    .find((p) => fs.existsSync(p)) || "";
  let logoBottom = top;
  let logoDrawn = false;
  if (logoPath) {
    try {
      doc.image(logoPath, PAGE_MARGIN, top - 4, { height: 52 });
      logoBottom = top + 48;
      logoDrawn = true;
    } catch {
      logoDrawn = false;
    }
  }
  if (!logoDrawn) {
    doc
      .font("Helvetica-Bold")
      .fontSize(22)
      .fillColor(BRAND)
      .text("Movezy", PAGE_MARGIN, top);
    logoBottom = doc.y;
  }

  // Right column: label, invoice number, date.
  const rightX = PAGE_MARGIN + CONTENT_WIDTH * 0.45;
  const rightW = CONTENT_WIDTH * 0.55;
  doc
    .font("Helvetica-Bold")
    .fontSize(9)
    .fillColor(MUTED)
    .text("TAX INVOICE", rightX, top, {
      width: rightW,
      align: "right",
      characterSpacing: 1,
    });
  doc
    .font("Helvetica-Bold")
    .fontSize(14)
    .fillColor(INK)
    .text(invoice.invoiceNumber, rightX, undefined, {
      width: rightW,
      align: "right",
    });
  doc
    .font("Helvetica")
    .fontSize(10)
    .fillColor(MUTED)
    .text(headerDate(invoice.generatedAt), rightX, undefined, {
      width: rightW,
      align: "right",
    });
  const rightBottom = doc.y;

  // Who is invoicing, under the logo: trading line, legal name, registered
  // address, contact, GSTIN — from Settings / Tax identity.
  doc.y = Math.max(logoBottom, rightBottom) + 10;
  // As in the client's invoice document: trade line, registered address,
  // GSTIN — nothing else in the header. A legal name is added only when one
  // is configured and differs from the brand (GST needs the registered name).
  const legal = company?.legalName;
  const identity = [
    "Movezy · Goods delivery & logistics",
    legal && legal !== "Movezy" ? legal : undefined,
    company?.address,
    `GSTIN ${companyGstin}`,
  ].filter(Boolean) as string[];
  doc.font("Helvetica").fontSize(9.5).fillColor(MUTED);
  for (const line of identity) {
    doc.text(line, PAGE_MARGIN, undefined, { width: CONTENT_WIDTH * 0.7 });
  }

  doc.moveDown(1.5);
  doc.x = PAGE_MARGIN;
  rule(doc);

  // Parties
  const user = booking?.userId;
  doc.font("Helvetica-Bold").fontSize(10).fillColor(INK).text("Billed to");
  doc.font("Helvetica").fontSize(10).fillColor(MUTED);
  doc.text(user?.fullName || "Customer");
  if (user?.mobileNumber) doc.text(String(user.mobileNumber));
  if (invoice.customerGstin) doc.text(`GSTIN: ${invoice.customerGstin}`);
  doc.moveDown(0.5);
  // (Supplier GSTIN is in the header; printing it again here was a duplicate.)
  const split: any = (invoice as any).taxBreakdown;
  if (split?.placeOfSupplyCode) {
    doc.text(
      `Place of supply: ${split.placeOfSupplyName ? `${split.placeOfSupplyName} ` : ""}(${split.placeOfSupplyCode})`,
    );
  }
  doc.moveDown(0.8);

  // Trip
  if (booking) {
    doc.font("Helvetica-Bold").fontSize(10).fillColor(INK).text("Trip");
    doc.font("Helvetica").fontSize(9).fillColor(MUTED);
    if (booking.bookingNumber) doc.text(`Booking: ${booking.bookingNumber}`);
    if (booking.pickup?.address) doc.text(`From: ${booking.pickup.address}`);
    if (booking.drop?.address) doc.text(`To: ${booking.drop.address}`);
    if (booking.completedAt)
      doc.text(`Completed: ${formatDate(booking.completedAt)}`);
    doc.moveDown(0.8);
  }

  rule(doc);

  // Charges — only what actually applies to this trip.
  doc.font("Helvetica-Bold").fontSize(11).fillColor(INK).text("Charges");
  doc.moveDown(0.5);

  // Spell the distance line out as km × rate when the booking recorded it,
  // so the reader can check it against the base fare + per-km card.
  const inv: any = invoice;
  const priced = Number(inv.perKmRate) > 0 && Number(inv.distanceKm) > 0;
  const includedKm = Number(inv.includedKm) || 0;
  const chargeableKm = Math.max(0, Number(inv.distanceKm) - includedKm);
  const charges: [string, number][] = [
    [
      priced && includedKm > 0 ? `Base fare (incl. first ${includedKm} km)` : "Base fare",
      invoice.baseFare,
    ],
    [
      priced
        ? `Distance charge (${chargeableKm.toFixed(2)} km x Rs. ${Number(inv.perKmRate)}/km)`
        : "Distance charge",
      invoice.distanceCharge,
    ],
    ["Time charge", invoice.timeCharge],
    ["Surge charge", invoice.surgeCharge],
    ["Add-ons", invoice.addonCharges],
    ["Extra stops", (invoice as any).stopCharges || 0],
    ["Loading / unloading", invoice.loadingUnloadingCharge],
    ["Waiting charge", invoice.waitingCharge],
    ["Toll charges", invoice.tollCharges],
    ["Minimum fare adjustment", inv.minimumFareAdjustment || 0],
  ];
  charges
    .filter(([, amount]) => Number(amount) > 0)
    .forEach(([label, amount]) => row(doc, label, amount));

  doc.moveDown(0.2);
  row(doc, "Subtotal", invoice.subtotal, { bold: true });

  const discounts: [string, number][] = [
    ["Promo discount", invoice.promoDiscount],
    ["Coin discount", invoice.coinDiscount],
    ["Enterprise discount", invoice.enterpriseDiscount],
  ];
  const anyDiscount = discounts.some(([, a]) => Number(a) > 0);
  if (anyDiscount) {
    doc.moveDown(0.2);
    discounts
      .filter(([, amount]) => Number(amount) > 0)
      .forEach(([label, amount]) => row(doc, label, amount, { negative: true }));
  }

  // Tax lines as charged: CGST+SGST within the company's state, IGST across
  // states, plain GST when the place of supply could not be established.
  if (split && split.supplyType === "INTRA_STATE") {
    row(doc, `CGST (${split.cgstRate}%)`, split.cgstAmount);
    row(doc, `SGST (${split.sgstRate}%)`, split.sgstAmount);
  } else if (split && split.supplyType === "INTER_STATE") {
    row(doc, `IGST (${split.igstRate}%)`, split.igstAmount);
  } else if (Number(invoice.totalTax) > 0) {
    row(doc, `GST (${invoice.gstPercentage ?? 0}%)`, invoice.totalTax);
  }

  doc.moveDown(0.3);
  rule(doc);
  row(doc, "Total", invoice.grandTotal, { bold: true });

  // Status
  doc.moveDown(0.6);
  const paid = invoice.status === "PAID";
  doc
    .font("Helvetica-Bold")
    .fontSize(10)
    .fillColor(paid ? "#10B981" : BRAND)
    .text(
      paid ? `PAID${invoice.paidAt ? ` on ${formatDate(invoice.paidAt)}` : ""}` : invoice.status,
      PAGE_MARGIN,
      doc.y,
      { width: CONTENT_WIDTH, align: "right" },
    );

  // Footer
  doc.moveDown(2);
  doc
    .font("Helvetica")
    .fontSize(8)
    .fillColor(MUTED)
    .text(
      "This is a computer-generated invoice and does not require a signature.",
      PAGE_MARGIN,
      doc.y,
      { width: CONTENT_WIDTH, align: "center" },
    );

  doc.end();
  return done;
};

export default { renderInvoicePdf };
