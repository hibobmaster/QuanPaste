import * as zhHans from "./zh-Hans.ts";
import * as zhHant from "./zh-Hant.ts";
import * as en from "./en.ts";
import type { LocaleMeta, SiteCopy, LegalCopy } from "./schema.ts";

export { LEGAL_DOCUMENTS, type LegalDocument, type LocaleMeta, type SiteCopy, type LegalCopy } from "./schema.ts";

// To add a new language:
// 1. Add src/locales/<lang>.ts exporting { meta, siteCopy, legalCopy }
// 2. Register it in LOCALE_META, SITE_COPY, and LEGAL_COPY below.
export const LOCALE_META: readonly LocaleMeta[] = [
  zhHans.meta,
  zhHant.meta,
  en.meta,
];

export const DEFAULT_LOCALE = "en";

export const languages: readonly string[] = LOCALE_META.map((m) => m.code);

const SITE_COPY: Record<string, SiteCopy> = {
  "zh-Hans": zhHans.siteCopy,
  "zh-Hant": zhHant.siteCopy,
  en: en.siteCopy,
};

const LEGAL_COPY: Record<string, LegalCopy> = {
  "zh-Hans": zhHans.legalCopy,
  "zh-Hant": zhHant.legalCopy,
  en: en.legalCopy,
};

export function resolveLocale(code?: string | null): string {
  return code && code in SITE_COPY ? code : DEFAULT_LOCALE;
}

export function getMeta(code: string): LocaleMeta {
  return (
    LOCALE_META.find((m) => m.code === code) ??
    LOCALE_META.find((m) => m.code === DEFAULT_LOCALE)!
  );
}

export function getSiteCopy(code: string): SiteCopy {
  return SITE_COPY[resolveLocale(code)];
}

export function getLegalCopy(code: string): LegalCopy {
  return LEGAL_COPY[resolveLocale(code)];
}

export function detectLocale(
  browserLanguages: readonly string[],
  saved?: string | null,
): string {
  if (saved && saved in SITE_COPY) return saved;
  for (const raw of browserLanguages) {
    if (raw in SITE_COPY) return raw;
    if (/^zh/i.test(raw)) {
      return /Hant|HK|TW|MO/i.test(raw) ? "zh-Hant" : "zh-Hans";
    }
    const base = raw.split("-")[0]?.toLowerCase();
    const match = languages.find((l) => l.toLowerCase() === base);
    if (match) return match;
  }
  return DEFAULT_LOCALE;
}
