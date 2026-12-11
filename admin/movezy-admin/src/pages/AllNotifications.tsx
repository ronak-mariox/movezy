import React, { useCallback, useEffect, useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import {
  AlertTriangle,
  Bell,
  BellRing,
  Building2,
  CheckCheck,
  ClipboardList,
  FileCheck,
  Mail,
  RefreshCw,
  Search,
  ShieldAlert,
  TicketCheck,
  Truck,
  User,
  Wallet,
} from "lucide-react";
import {
  call,
  SECTION_LABELS,
  timeAgo,
  useAdminAlerts,
  type AdminAlert,
} from "../components/Layout/AdminAlerts";

/**
 * All Notifications — one place to see every admin alert together: support
 * ticket updates, driver (partner) events, customer events, bookings, SOS,
 * payouts and enquiries. The bell dropdown shows only the latest few; this
 * page has filters, search, unread-only and "load more".
 *
 * The server only returns sections the signed-in admin's role can open, so a
 * tab whose sections are all hidden for this role isn't shown.
 */

type Audience = "customer" | "driver" | "general";

interface Tab {
  id: string;
  label: string;
  sections?: string[];
  audience?: Audience;
  icon: React.ElementType;
}

const TABS: Tab[] = [
  { id: "all", label: "All", icon: Bell },
  { id: "tickets", label: "Tickets", sections: ["support"], icon: TicketCheck },
  { id: "drivers", label: "Drivers", audience: "driver", icon: Truck },
  { id: "customers", label: "Customers", audience: "customer", icon: User },
  { id: "bookings", label: "Bookings & SOS", sections: ["orders", "sos"], icon: ClipboardList },
  { id: "payouts", label: "Payouts", sections: ["payouts"], icon: Wallet },
  {
    id: "enquiries",
    label: "Enquiries",
    sections: ["website-enquiries", "enterprises"],
    icon: Mail,
  },
];

const SECTION_ICON: Record<string, React.ElementType> = {
  orders: ClipboardList,
  sos: ShieldAlert,
  support: TicketCheck,
  "website-enquiries": Mail,
  riders: Truck,
  compliance: FileCheck,
  payouts: Wallet,
  enterprises: Building2,
  "app-users": User,
};

const AUDIENCE_CHIP: Record<Audience, { label: string; cls: string } | null> = {
  customer: { label: "Customer", cls: "bg-sky-50 text-sky-700 border-sky-100" },
  driver: { label: "Driver", cls: "bg-violet-50 text-violet-700 border-violet-100" },
  general: null,
};

const PAGE = 30;

const dayLabel = (iso: string) => {
  const d = new Date(iso);
  const today = new Date();
  const start = (x: Date) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const diff = Math.round((start(today) - start(d)) / 86400000);
  if (diff === 0) return "Today";
  if (diff === 1) return "Yesterday";
  return d.toLocaleDateString("en-IN", {
    weekday: "short",
    day: "numeric",
    month: "short",
    year: d.getFullYear() === today.getFullYear() ? undefined : "numeric",
  });
};

const AllNotifications: React.FC = () => {
  const navigate = useNavigate();
  const { sections, counts, total, markRead } = useAdminAlerts();

  const [tab, setTab] = useState("all");
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [query, setQuery] = useState("");
  const [q, setQ] = useState("");
  const [rows, setRows] = useState<AdminAlert[]>([]);
  const [hasMore, setHasMore] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const [error, setError] = useState("");
  const [nonce, setNonce] = useState(0);
  /** Which request the rows on screen came from. */
  const [loaded, setLoaded] = useState<{ path: string; key: string } | null>(null);

  // Debounce the search box.
  useEffect(() => {
    const t = window.setTimeout(() => setQ(query.trim()), 350);
    return () => window.clearTimeout(t);
  }, [query]);

  const visibleTabs = useMemo(
    () =>
      TABS.filter(
        (t) => !t.sections || t.sections.some((s) => sections.includes(s)),
      ),
    [sections],
  );
  const active = visibleTabs.find((t) => t.id === tab) || TABS[0];

  const buildPath = useCallback(
    (before?: string) => {
      const p = new URLSearchParams({ limit: String(PAGE) });
      if (active.sections) p.set("section", active.sections.join(","));
      if (active.audience) p.set("audience", active.audience);
      if (unreadOnly) p.set("unread", "1");
      if (q) p.set("q", q);
      if (before) p.set("before", before);
      return `/admin/alerts?${p.toString()}`;
    },
    [active, unreadOnly, q],
  );

  const path = buildPath();
  // Refetch page one when filters change, on Refresh, and when the unread
  // total moves (a live alert arrived, or something was read elsewhere).
  const fetchKey = `${path}#${nonce}#${total}`;
  const loading = loaded?.path !== path; // new filters → skeleton
  const refreshing = loaded?.key !== fetchKey; // same filters → quiet reload
  const load = () => setNonce((n) => n + 1);

  useEffect(() => {
    let stale = false;
    void call(path)
      .catch(() => null)
      .then((data) => {
        if (stale) return; // a newer request won
        if (!data) {
          setError("Couldn't load notifications. Check your connection and try again.");
          setRows([]);
          setHasMore(false);
        } else {
          setError("");
          setRows(data.alerts || []);
          setHasMore(Boolean(data.hasMore));
        }
        setLoaded({ path, key: fetchKey });
      });
    return () => {
      stale = true;
    };
  }, [path, fetchKey]);

  const loadMore = async () => {
    const last = rows[rows.length - 1];
    if (!last || loadingMore) return;
    setLoadingMore(true);
    const data = await call(buildPath(last.at)).catch(() => null);
    if (data) {
      setRows((prev) => {
        const seen = new Set(prev.map((r) => r._id));
        return [...prev, ...(data.alerts || []).filter((a: AdminAlert) => !seen.has(a._id))];
      });
      setHasMore(Boolean(data.hasMore));
    }
    setLoadingMore(false);
  };

  const open = (a: AdminAlert) => {
    if (!a.read) {
      setRows((prev) => prev.map((r) => (r._id === a._id ? { ...r, read: true } : r)));
      void markRead({ ids: [a._id] });
    }
    if (a.link) navigate(a.link);
  };

  const markOne = (a: AdminAlert) => {
    setRows((prev) => prev.map((r) => (r._id === a._id ? { ...r, read: true } : r)));
    void markRead({ ids: [a._id] });
  };

  const markAllShown = async () => {
    const ids = rows.filter((r) => !r.read).map((r) => r._id);
    if (!ids.length) return;
    setRows((prev) => prev.map((r) => ({ ...r, read: true })));
    if (tab === "all" && !q && !unreadOnly) {
      await markRead({ all: true });
    } else {
      await markRead({ ids });
    }
    if (unreadOnly) load();
  };

  const tabUnread = (t: Tab) => {
    if (t.id === "all") return total;
    if (t.sections) return t.sections.reduce((n, s) => n + (counts[s] || 0), 0);
    return 0; // audience tabs span sections; no cheap count
  };

  // Group rows by day for the list.
  const groups = useMemo(() => {
    const out: { label: string; items: AdminAlert[] }[] = [];
    for (const r of rows) {
      const label = dayLabel(r.at);
      const g = out[out.length - 1];
      if (g && g.label === label) g.items.push(r);
      else out.push({ label, items: [r] });
    }
    return out;
  }, [rows]);

  const unreadShown = rows.some((r) => !r.read);

  return (
    <section className="space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex items-start gap-3">
          <div className="rounded-xl bg-movezy-100 p-2.5 text-movezy-600">
            <BellRing className="h-6 w-6" />
          </div>
          <div>
            <h1 className="text-2xl font-bold text-gray-900">All Notifications</h1>
            <p className="mt-1 text-sm text-gray-600">
              Ticket updates, driver and customer activity, bookings, SOS and payouts — in one place.
              {total > 0 && (
                <span className="ml-1 font-semibold text-movezy-600">{total} unread</span>
              )}
            </p>
          </div>
        </div>
        <div className="flex gap-2">
          <button
            onClick={load}
            disabled={refreshing}
            className="inline-flex items-center gap-1.5 rounded-lg border border-gray-200 bg-white px-3 py-2 text-sm font-medium text-gray-700 hover:bg-gray-50 disabled:opacity-50"
          >
            <RefreshCw className={`h-4 w-4 ${refreshing ? "animate-spin" : ""}`} />
            Refresh
          </button>
          <button
            onClick={() => void markAllShown()}
            disabled={!unreadShown}
            className="inline-flex items-center gap-1.5 rounded-lg bg-movezy-600 px-3 py-2 text-sm font-semibold text-white hover:bg-movezy-700 disabled:opacity-40"
          >
            <CheckCheck className="h-4 w-4" />
            Mark all as read
          </button>
        </div>
      </div>

      {/* Tabs */}
      <div className="flex gap-2 overflow-x-auto pb-1">
        {visibleTabs.map((t) => {
          const Icon = t.icon;
          const n = tabUnread(t);
          const on = active.id === t.id;
          return (
            <button
              key={t.id}
              onClick={() => setTab(t.id)}
              className={`inline-flex shrink-0 items-center gap-1.5 rounded-full border px-3.5 py-1.5 text-sm font-medium transition ${
                on
                  ? "border-movezy-600 bg-movezy-600 text-white shadow-sm"
                  : "border-gray-200 bg-white text-gray-600 hover:bg-gray-50"
              }`}
            >
              <Icon className="h-4 w-4" />
              {t.label}
              {n > 0 && (
                <span
                  className={`ml-0.5 min-w-[20px] rounded-full px-1.5 text-[11px] font-bold leading-5 ${
                    on ? "bg-white text-movezy-600" : "bg-movezy-100 text-movezy-700"
                  }`}
                >
                  {n > 99 ? "99+" : n}
                </span>
              )}
            </button>
          );
        })}
      </div>

      {/* Search + unread toggle */}
      <div className="flex flex-wrap items-center gap-3 rounded-xl bg-white p-3 shadow-sm">
        <label className="relative min-w-[220px] flex-1">
          <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-gray-400" />
          <input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search by booking no., ticket ID, name, phone…"
            className="w-full rounded-lg border border-gray-200 py-2 pl-9 pr-3 text-sm outline-none focus:border-movezy-400 focus:ring-2 focus:ring-movezy-100"
          />
        </label>
        <label className="inline-flex cursor-pointer select-none items-center gap-2 text-sm font-medium text-gray-700">
          <input
            type="checkbox"
            checked={unreadOnly}
            onChange={(e) => setUnreadOnly(e.target.checked)}
            className="h-4 w-4 accent-[#ff6200]"
          />
          Unread only
        </label>
      </div>

      {error && (
        <p role="alert" className="rounded-xl bg-red-50 p-4 text-sm text-red-700">
          {error}
        </p>
      )}

      {/* List */}
      {loading ? (
        <div className="space-y-2">
          {Array.from({ length: 6 }).map((_, i) => (
            <div key={i} className="h-20 animate-pulse rounded-xl bg-white shadow-sm" />
          ))}
        </div>
      ) : !rows.length && !error ? (
        <div className="rounded-xl bg-white p-12 text-center shadow-sm">
          <Bell className="mx-auto h-10 w-10 text-gray-300" />
          <p className="mt-3 font-medium text-gray-700">
            {unreadOnly ? "You're all caught up" : "No notifications here yet"}
          </p>
          <p className="mt-1 text-sm text-gray-500">
            {q ? "Nothing matches your search." : "New activity will show up here as it happens."}
          </p>
        </div>
      ) : (
        <div className="space-y-5">
          {groups.map((g) => (
            <div key={g.label}>
              <p className="mb-2 px-1 text-xs font-semibold uppercase tracking-wide text-gray-400">
                {g.label}
              </p>
              <div className="divide-y divide-gray-100 overflow-hidden rounded-xl border border-gray-100 bg-white shadow-sm">
                {g.items.map((a) => {
                  const Icon = SECTION_ICON[a.section] || Bell;
                  const chip = AUDIENCE_CHIP[(a.audience || "general") as Audience];
                  const tone =
                    a.severity === "critical"
                      ? "bg-red-100 text-red-600"
                      : a.severity === "warning"
                        ? "bg-amber-100 text-amber-600"
                        : "bg-movezy-100 text-movezy-600";
                  return (
                    <div
                      key={a._id}
                      className={`group flex items-start gap-3 px-4 py-3.5 transition hover:bg-gray-50 ${
                        a.read ? "" : "bg-movezy-50/40"
                      }`}
                    >
                      <div className={`mt-0.5 shrink-0 rounded-lg p-2 ${tone}`}>
                        {a.severity === "critical" ? (
                          <AlertTriangle className="h-4 w-4" />
                        ) : (
                          <Icon className="h-4 w-4" />
                        )}
                      </div>
                      <button className="min-w-0 flex-1 text-left" onClick={() => open(a)}>
                        <div className="flex flex-wrap items-center gap-1.5">
                          <span className="text-[11px] font-semibold uppercase tracking-wide text-gray-400">
                            {SECTION_LABELS[a.section] || a.section}
                          </span>
                          {chip && (
                            <span
                              className={`rounded-full border px-2 text-[11px] font-medium leading-5 ${chip.cls}`}
                            >
                              {chip.label}
                            </span>
                          )}
                          {a.severity !== "info" && (
                            <span
                              className={`rounded-full px-2 text-[11px] font-semibold leading-5 ${
                                a.severity === "critical"
                                  ? "bg-red-600 text-white"
                                  : "bg-amber-100 text-amber-700"
                              }`}
                            >
                              {a.severity === "critical" ? "Critical" : "Needs attention"}
                            </span>
                          )}
                        </div>
                        <p
                          className={`mt-0.5 text-sm ${
                            a.read ? "font-medium text-gray-700" : "font-semibold text-gray-900"
                          }`}
                        >
                          {a.title}
                        </p>
                        {a.message && (
                          <p className="mt-0.5 line-clamp-2 text-xs text-gray-500">{a.message}</p>
                        )}
                      </button>
                      <div className="flex shrink-0 flex-col items-end gap-1.5">
                        <span
                          className="text-xs text-gray-400"
                          title={new Date(a.at).toLocaleString("en-IN")}
                        >
                          {timeAgo(a.at)}
                        </span>
                        {!a.read ? (
                          <button
                            onClick={() => markOne(a)}
                            title="Mark as read"
                            className="flex items-center gap-1 text-[11px] font-medium text-movezy-600 opacity-80 hover:opacity-100"
                          >
                            <span className="h-2 w-2 rounded-full bg-movezy-500" />
                            Mark read
                          </button>
                        ) : null}
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          ))}

          {hasMore && (
            <div className="text-center">
              <button
                onClick={() => void loadMore()}
                disabled={loadingMore}
                className="rounded-lg border border-gray-200 bg-white px-5 py-2 text-sm font-medium text-gray-700 hover:bg-gray-50 disabled:opacity-50"
              >
                {loadingMore ? "Loading…" : "Load older notifications"}
              </button>
            </div>
          )}
          <p className="pb-2 text-center text-xs text-gray-400">
            Notifications are kept for 30 days.
          </p>
        </div>
      )}
    </section>
  );
};

export default AllNotifications;
