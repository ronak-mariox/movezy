// src/pages/CMSEdit.tsx
//
// Editor for one legal/content document (Terms, Privacy, Refund, …). Loads
// the live copy from GET /admin/content/:type and publishes with PUT (version
// bump + audit entry). Whatever is published here is what the website and
// both apps show — they all read /content/:type on open, nothing is cached.
//
// The document is stored as a small safe subset of HTML (see policyHtml.ts).
// Admins edit it visually — headings, bold, lists, links, and tables pasted
// from Word / Google Docs — and can drop to the HTML source when needed.
import React, { useCallback, useEffect, useRef, useState } from "react";
import { useParams, useNavigate } from "react-router-dom";
import {
  ArrowLeft,
  Save,
  AlertTriangle,
  CheckCircle,
  Eye,
  Code,
  PenLine,
  Bold,
  Italic,
  List,
  ListOrdered,
  Link2,
  Unlink,
  Heading2,
  Heading3,
  Pilcrow,
  Undo2,
  Redo2,
  RotateCcw,
  MapPin,
} from "lucide-react";
import { fetchContentByType, updateContentByType } from "../services/api";
import type { ContentItem } from "../services/api";
import { legalDocBySlug } from "../constants/legalDocs";
import {
  sanitizePolicyHtml,
  toEditableHtml,
  policyTextLength,
  formatPolicyHtml,
} from "../utils/policyHtml";

type Mode = "visual" | "html" | "preview";

/** Typography for the visual editor and the preview (no prose plugin here). */
const DOC_CSS = `
.policy-doc { color:#374151; font-size:14px; line-height:1.7; }
.policy-doc h1 { font-size:22px; font-weight:700; color:#111827; margin:0 0 12px; }
.policy-doc h2 { font-size:17px; font-weight:700; color:#111827; margin:22px 0 8px; }
.policy-doc h3 { font-size:15px; font-weight:600; color:#1f2937; margin:16px 0 6px; }
.policy-doc h4 { font-size:14px; font-weight:600; color:#1f2937; margin:12px 0 4px; }
.policy-doc p { margin:0 0 10px; }
.policy-doc ul { list-style:disc; padding-left:22px; margin:0 0 10px; }
.policy-doc ol { list-style:decimal; padding-left:22px; margin:0 0 10px; }
.policy-doc li { margin:3px 0; }
.policy-doc a { color:#2563eb; text-decoration:underline; }
.policy-doc strong, .policy-doc b { font-weight:600; color:#111827; }
.policy-doc table { width:100%; border-collapse:collapse; margin:8px 0 14px; font-size:13px; }
.policy-doc th, .policy-doc td { border:1px solid #e5e7eb; padding:6px 8px; text-align:left; vertical-align:top; }
.policy-doc th { background:#f9fafb; font-weight:600; }
.policy-doc blockquote { border-left:3px solid #e5e7eb; padding-left:12px; color:#6b7280; }
.policy-editor:focus { outline:none; }
.policy-editor:empty:before { content:attr(data-placeholder); color:#9ca3af; }
`;

const WEBSITE_MIN_CHARS = 400;

const CMSEdit: React.FC = () => {
  const { slug } = useParams<{ slug: string }>();
  const navigate = useNavigate();
  const meta = legalDocBySlug(slug);

  const [doc, setDoc] = useState<ContentItem | null>(null);
  const [title, setTitle] = useState("");
  const [body, setBody] = useState(""); // working HTML
  const [baseline, setBaseline] = useState({ title: "", body: "" });
  const [mode, setMode] = useState<Mode>("visual");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [savedAt, setSavedAt] = useState<Date | null>(null);
  const editorRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!meta) return;
    (async () => {
      setLoading(true);
      setError("");
      try {
        const res = await fetchContentByType(meta.type);
        const c: ContentItem | null = res?.data?.content || null;
        const html = c?.content ? toEditableHtml(c.content) : "";
        setDoc(c);
        setTitle(c?.title || meta.label);
        setBody(html);
        setBaseline({ title: c?.title || meta.label, body: html });
      } catch (e: any) {
        setError(e?.message || "Could not load content");
      } finally {
        setLoading(false);
      }
    })();
  }, [meta?.type]);

  // The visual editor is uncontrolled (React re-rendering a contentEditable
  // would reset the caret), so push HTML into it only when it is (re)shown.
  useEffect(() => {
    if (mode === "visual" && !loading && editorRef.current) {
      editorRef.current.innerHTML = body;
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode, loading]);

  const dirty = !loading && (title !== baseline.title || body !== baseline.body);

  useEffect(() => {
    if (!dirty) return;
    const warn = (e: BeforeUnloadEvent) => {
      e.preventDefault();
      e.returnValue = "";
    };
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, [dirty]);

  const syncFromEditor = useCallback(() => {
    if (editorRef.current) setBody(editorRef.current.innerHTML);
  }, []);

  const exec = (command: string, value?: string) => {
    editorRef.current?.focus();
    document.execCommand(command, false, value);
    syncFromEditor();
  };

  const addLink = () => {
    const url = window.prompt("Link address (https://… or mailto:…)", "https://");
    if (!url || url === "https://") return;
    exec("createLink", url.trim());
  };

  const onPaste = (e: React.ClipboardEvent<HTMLDivElement>) => {
    e.preventDefault();
    const html = e.clipboardData.getData("text/html");
    const text = e.clipboardData.getData("text/plain");
    const clean = html ? sanitizePolicyHtml(html) : toEditableHtml(text);
    document.execCommand("insertHTML", false, clean);
    syncFromEditor();
  };

  const switchMode = (next: Mode) => {
    if (next === mode) return;
    if (mode === "visual") syncFromEditor();
    if (next === "html") setBody((b) => formatPolicyHtml(sanitizePolicyHtml(b)));
    if (next === "visual" && mode === "html") setBody((b) => sanitizePolicyHtml(b));
    setMode(next);
  };

  const discard = () => {
    if (!window.confirm("Discard your unpublished changes?")) return;
    setTitle(baseline.title);
    setBody(baseline.body);
    if (editorRef.current) editorRef.current.innerHTML = baseline.body;
  };

  if (!meta) {
    return (
      <div className="p-6">
        <p className="text-gray-500">
          Unknown content page “{slug}”.{" "}
          <button className="text-blue-600 underline" onClick={() => navigate("/admin/cms")}>
            Back to Content & Policies
          </button>
        </p>
      </div>
    );
  }

  const textLength = policyTextLength(body);
  const onWebsite = meta.shownOn.some((s) => s.startsWith("Website"));

  const save = async () => {
    const latest = mode === "visual" && editorRef.current ? editorRef.current.innerHTML : body;
    const clean = sanitizePolicyHtml(latest);
    if (!title.trim() || !policyTextLength(clean)) {
      setError("Title and content are both required.");
      return;
    }
    if (
      !window.confirm(
        `Publish "${title.trim()}"?\n\nIt goes live immediately on:\n• ${
          meta.shownOn.join("\n• ") || "the content API"
        }`,
      )
    )
      return;
    setSaving(true);
    setError("");
    try {
      const res = await updateContentByType(meta.type, { title: title.trim(), content: clean });
      const c: ContentItem | null = res?.data?.content || null;
      if (c) setDoc(c);
      setBody(clean);
      setBaseline({ title: title.trim(), body: clean });
      setTitle(title.trim());
      if (mode === "visual" && editorRef.current) editorRef.current.innerHTML = clean;
      setSavedAt(new Date());
    } catch (e: any) {
      setError(e?.message || "Publish failed");
    } finally {
      setSaving(false);
    }
  };

  const ToolBtn: React.FC<{
    onClick: () => void;
    title: string;
    children: React.ReactNode;
  }> = ({ onClick, title: t, children }) => (
    <button
      type="button"
      title={t}
      // mousedown, not click: a click would blur the editor and lose the selection
      onMouseDown={(e) => {
        e.preventDefault();
        onClick();
      }}
      className="p-1.5 rounded-md text-gray-600 hover:bg-gray-100 hover:text-gray-900"
    >
      {children}
    </button>
  );

  const tabs: { id: Mode; label: string; icon: React.ElementType }[] = [
    { id: "visual", label: "Edit", icon: PenLine },
    { id: "html", label: "HTML", icon: Code },
    { id: "preview", label: "Preview", icon: Eye },
  ];

  return (
    <div className="p-6 space-y-5 max-w-5xl">
      <style>{DOC_CSS}</style>

      <div className="flex items-center justify-between flex-wrap gap-3">
        <div className="flex items-center gap-3">
          <button
            onClick={() => {
              if (dirty && !window.confirm("You have unpublished changes. Leave anyway?")) return;
              navigate("/admin/cms");
            }}
            className="p-2 border rounded-lg text-gray-500 hover:bg-gray-50"
          >
            <ArrowLeft className="w-4 h-4" />
          </button>
          <div>
            <h1 className="text-xl font-bold text-gray-800">{meta.label}</h1>
            <p className="text-xs text-gray-500">
              {doc
                ? `v${doc.version} · last published ${
                    doc.publishedAt
                      ? new Date(doc.publishedAt).toLocaleString("en-IN", {
                          dateStyle: "medium",
                          timeStyle: "short",
                        })
                      : "—"
                  }${doc.updatedBy?.name ? ` by ${doc.updatedBy.name}` : ""}`
                : "Not created yet — publishing will create it"}
            </p>
          </div>
        </div>
        <div className="flex items-center gap-2">
          {savedAt && !dirty && (
            <span className="text-xs text-emerald-600 flex items-center gap-1">
              <CheckCircle className="w-3.5 h-3.5" /> Published {savedAt.toLocaleTimeString("en-IN")}
            </span>
          )}
          {dirty && (
            <>
              <span className="text-xs text-amber-600 font-medium">Unpublished changes</span>
              <button
                onClick={discard}
                className="px-3 py-2 text-sm border rounded-lg text-gray-600 hover:bg-gray-50 flex items-center gap-1.5"
              >
                <RotateCcw className="w-4 h-4" /> Discard
              </button>
            </>
          )}
          <button
            onClick={save}
            disabled={saving || loading || !dirty}
            className="px-4 py-2 text-sm font-medium bg-blue-600 text-white rounded-lg hover:bg-blue-700 disabled:opacity-50 flex items-center gap-1.5"
          >
            <Save className="w-4 h-4" />
            {saving ? "Publishing…" : "Publish"}
          </button>
        </div>
      </div>

      <div className="bg-blue-50 border border-blue-100 rounded-lg px-4 py-3 text-xs text-blue-900">
        <p className="font-semibold flex items-center gap-1.5 mb-1">
          <MapPin className="w-3.5 h-3.5" /> Publishing updates this text everywhere it is shown:
        </p>
        {meta.shownOn.length ? (
          <ul className="list-disc pl-5 space-y-0.5">
            {meta.shownOn.map((s) => (
              <li key={s}>{s}</li>
            ))}
          </ul>
        ) : (
          <p>Not shown in the apps or website yet — it is still served at /content/{meta.type}.</p>
        )}
      </div>

      {onWebsite && !loading && textLength > 0 && textLength < WEBSITE_MIN_CHARS && (
        <div className="bg-amber-50 border border-amber-200 rounded-lg px-4 py-2.5 text-xs text-amber-800 flex items-center gap-2">
          <AlertTriangle className="w-4 h-4 shrink-0" />
          The website only shows a policy once it has at least {WEBSITE_MIN_CHARS} characters of text
          (currently {textLength}). The apps show it regardless.
        </div>
      )}

      {error && (
        <div className="bg-red-50 border border-red-200 text-red-700 text-sm rounded-lg px-4 py-3">
          {error}
        </div>
      )}

      {loading ? (
        <p className="text-gray-400 py-10 text-center">Loading…</p>
      ) : (
        <div className="space-y-4">
          <label className="block">
            <span className="text-sm text-gray-600">Title</span>
            <input
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              className="mt-1 w-full border rounded-lg px-3 py-2 focus:ring-2 focus:ring-blue-500"
            />
          </label>

          <div className="bg-white border rounded-xl overflow-hidden">
            <div className="flex items-center justify-between border-b bg-gray-50 px-2 py-1.5 flex-wrap gap-2">
              <div className="flex items-center gap-0.5">
                {mode === "visual" && (
                  <>
                    <ToolBtn title="Section heading" onClick={() => exec("formatBlock", "<h2>")}>
                      <Heading2 className="w-4 h-4" />
                    </ToolBtn>
                    <ToolBtn title="Sub-heading" onClick={() => exec("formatBlock", "<h3>")}>
                      <Heading3 className="w-4 h-4" />
                    </ToolBtn>
                    <ToolBtn title="Normal paragraph" onClick={() => exec("formatBlock", "<p>")}>
                      <Pilcrow className="w-4 h-4" />
                    </ToolBtn>
                    <span className="w-px h-5 bg-gray-200 mx-1" />
                    <ToolBtn title="Bold" onClick={() => exec("bold")}>
                      <Bold className="w-4 h-4" />
                    </ToolBtn>
                    <ToolBtn title="Italic" onClick={() => exec("italic")}>
                      <Italic className="w-4 h-4" />
                    </ToolBtn>
                    <span className="w-px h-5 bg-gray-200 mx-1" />
                    <ToolBtn title="Bulleted list" onClick={() => exec("insertUnorderedList")}>
                      <List className="w-4 h-4" />
                    </ToolBtn>
                    <ToolBtn title="Numbered list" onClick={() => exec("insertOrderedList")}>
                      <ListOrdered className="w-4 h-4" />
                    </ToolBtn>
                    <span className="w-px h-5 bg-gray-200 mx-1" />
                    <ToolBtn title="Add link" onClick={addLink}>
                      <Link2 className="w-4 h-4" />
                    </ToolBtn>
                    <ToolBtn title="Remove link" onClick={() => exec("unlink")}>
                      <Unlink className="w-4 h-4" />
                    </ToolBtn>
                    <span className="w-px h-5 bg-gray-200 mx-1" />
                    <ToolBtn title="Undo" onClick={() => exec("undo")}>
                      <Undo2 className="w-4 h-4" />
                    </ToolBtn>
                    <ToolBtn title="Redo" onClick={() => exec("redo")}>
                      <Redo2 className="w-4 h-4" />
                    </ToolBtn>
                  </>
                )}
                {mode === "html" && (
                  <span className="text-xs text-gray-500 px-2">
                    Allowed tags: h1–h4, p, ul/ol/li, strong, em, a, table, br. Anything else is removed on publish.
                  </span>
                )}
                {mode === "preview" && (
                  <span className="text-xs text-gray-500 px-2">Exactly what will be published.</span>
                )}
              </div>
              <div className="flex items-center bg-white border rounded-lg p-0.5">
                {tabs.map((t) => (
                  <button
                    key={t.id}
                    onClick={() => switchMode(t.id)}
                    className={`px-3 py-1 text-xs font-medium rounded-md flex items-center gap-1 ${
                      mode === t.id ? "bg-gray-800 text-white" : "text-gray-600 hover:bg-gray-100"
                    }`}
                  >
                    <t.icon className="w-3.5 h-3.5" /> {t.label}
                  </button>
                ))}
              </div>
            </div>

            {mode === "visual" && (
              <div
                ref={editorRef}
                contentEditable
                suppressContentEditableWarning
                onInput={syncFromEditor}
                onBlur={syncFromEditor}
                onPaste={onPaste}
                data-placeholder="Write or paste the policy here — formatting from Word / Google Docs is kept."
                className="policy-doc policy-editor min-h-[460px] max-h-[70vh] overflow-y-auto p-6"
              />
            )}
            {mode === "html" && (
              <textarea
                value={body}
                onChange={(e) => setBody(e.target.value)}
                rows={26}
                spellCheck={false}
                className="w-full px-4 py-3 font-mono text-xs leading-relaxed focus:outline-none"
              />
            )}
            {mode === "preview" && (
              <div
                className="policy-doc min-h-[460px] max-h-[70vh] overflow-y-auto p-6"
                dangerouslySetInnerHTML={{ __html: sanitizePolicyHtml(body) }}
              />
            )}
          </div>
          <p className="text-[11px] text-gray-400 text-right">{textLength.toLocaleString("en-IN")} characters</p>
        </div>
      )}
    </div>
  );
};

export default CMSEdit;
