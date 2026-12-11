// src/constants/legalDocs.ts
//
// The legal / informational documents managed from Content & Policies, and
// every place each one is shown. One list so the index page, the editor and
// the "where is this live" hints can never drift apart.
import type React from "react";
import { FileText, Shield, Receipt, Ban, Info, Truck } from "lucide-react";

export type LegalDocType =
  | "TERMS"
  | "DRIVER_TERMS"
  | "PRIVACY"
  | "REFUND"
  | "CANCELLATION"
  | "ABOUT";

export interface LegalDocMeta {
  type: LegalDocType;
  slug: string;
  label: string;
  icon: React.ElementType;
  blurb: string;
  /** Every surface that reads this document from /content/:type. */
  shownOn: string[];
}

export const LEGAL_DOCS: LegalDocMeta[] = [
  {
    type: "TERMS",
    slug: "terms",
    label: "Terms of Use (Customers)",
    icon: FileText,
    blurb: "The agreement customers accept",
    shownOn: [
      "Website → /terms-of-use",
      "Customer app → Login & OTP screens (Terms link)",
      "Customer app → Profile → Terms & Policies",
      "Driver app → only while Driver Partner Terms is not published",
    ],
  },
  {
    type: "DRIVER_TERMS",
    slug: "driver-terms",
    label: "Driver Partner Terms",
    icon: Truck,
    blurb: "The agreement driver partners accept",
    shownOn: [
      "Driver app → Login & OTP screens (Terms link)",
      "Driver app → Profile → Terms & Policies",
    ],
  },
  {
    type: "PRIVACY",
    slug: "privacy",
    label: "Privacy Policy",
    icon: Shield,
    blurb: "How personal data is collected and used",
    shownOn: [
      "Website → /privacy-policy",
      "Customer app → Login & OTP screens, Profile → Terms & Policies",
      "Driver app → Login & OTP screens, Profile → Terms & Policies",
    ],
  },
  {
    type: "REFUND",
    slug: "refund",
    label: "Refund Policy",
    icon: Receipt,
    blurb: "When and how customers get money back",
    shownOn: [
      "Website → /refund-policy",
      "Customer app → Profile → Terms & Policies",
    ],
  },
  {
    type: "CANCELLATION",
    slug: "cancellation",
    label: "Cancellation Policy",
    icon: Ban,
    blurb: "Cancellation windows and charges",
    shownOn: ["Customer app → Profile → Terms & Policies"],
  },
  {
    type: "ABOUT",
    slug: "about",
    label: "About Movezy",
    icon: Info,
    blurb: "Company information",
    shownOn: [],
  },
];

export const legalDocBySlug = (slug?: string) =>
  LEGAL_DOCS.find((d) => d.slug === slug);
