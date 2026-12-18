import { useEffect, useState, useRef } from "react";
import { version as clientVersion } from "../package.json";
import * as api from "./api";
import type { Status, Summary } from "./types";
import "./styles.css";

const defaultURL = "https://cpa.aishui.ren/v1";
const shapes = {
  cycle: "M3.8 10a8.3 8.3 0 0 1 14.5-3.4L21 9m0-6v6h-6m5.2 5a8.3 8.3 0 0 1-14.5 3.4L3 15m0 6v-6h6",
  latest: "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M7.5 12.4l3 3 6-6.5",
  upgrade: "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 16.5v-9m-4 4 4-4 4 4",
  warning: "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 7v6m0 4v-.5",
  more: "M12 8v8m-4-4h8M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0",
  down: "m6 9 6 6 6-6",
  settings:
    "M3 6h6m4 0h8M3 18h12m4 0h2M3 12h2m4 0h12M13 6a2 2 0 1 1-4 0 2 2 0 1 1 4 0M9 12a2 2 0 1 1-4 0 2 2 0 1 1 4 0M19 18a2 2 0 1 1-4 0 2 2 0 1 1 4 0",
  refresh: "M20 11a8 8 0 1 0-1.5 5M20 4v7h-7",
  history: "M3 11a9 9 0 1 1 2 7M3 5v6h6m3-4v5l3 2",
  key: "M14 13a5 5 0 1 0-3-3l-8 8v3h4v-3h3l4-5Zm3-6h.1",
  check: "m5 12 5 5 9-10",
  close: "M6 6l12 12M18 6 6 18",
  lock: "M7 10V7a5 5 0 0 1 10 0v3M5 10h14v11H5zM12 14v3",
  external: "M14 4h6v6m0-6L10 14M9 5H5a1 1 0 0 0-1 1v13a1 1 0 0 0 1 1h13a1 1 0 0 0 1-1v-4",
  arrow: "m9 6 6 6-6 6",
  shield: "m12 2 8 3v6q0 7-8 11-8-4-8-11V5zM8 12l3 3 5-6",
};
function Icon({ name }: { name: keyof typeof shapes }) {
  return (
    <svg
      width="20"
      height="20"
      viewBox="0 0 24 24"
      aria-hidden="true"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d={shapes[name]} />
    </svg>
  );
}
const msg = (e: unknown) => (typeof e === "string" ? e : "无法完成操作，请重试");
const time = (secs: number) =>
  new Date(secs * 1000).toLocaleTimeString("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false });
const tools = ["codex", "claude", "opencode", "openclaw", "pi"] as const;
type Tool = (typeof tools)[number];
const name = { codex: "Codex", claude: "Claude Code", opencode: "OpenCode", openclaw: "OpenClaw", pi: "Pi" };
const byTool = <V,>(fn: (t: Tool, i: number) => V) =>
  Object.fromEntries(tools.map((t, i) => [t, fn(t, i)])) as Record<Tool, V>;
const statusOf = (t: Tool) =>
  t === "codex" ? api.status() : t === "claude" ? api.claudeStatus() : api.toolStatus(t);
const savedBase = (states: Record<Tool, Status>) =>
  tools.map((t) => states[t].summary?.api_url).find(Boolean) ?? defaultURL;
const empty: Status = { configured: false, detected: false, summary: null, warning: null };
const none = byTool<boolean>(() => false);
const authError = (e: string) => /Key|认证失败/.test(e);

export default function App() {
  const [states, setStates] = useState(() => byTool(() => empty));
  const [loaded, setLoaded] = useState(false);
  const [key, setKey] = useState("");
  const [selected, setSelected] = useState(none);
  const [connected, setConnected] = useState(none);
  const [expanded, setExpanded] = useState(false);
  const [more, setMore] = useState(false);
  const [verified, setVerified] = useState<Partial<Record<Tool, Summary>>>({});
  const [issues, setIssues] = useState<Partial<Record<Tool, string>>>({});
  const [restoreSet, setRestoreSet] = useState(none);
  const [checkingKey, setCheckingKey] = useState(false);
  const [action, setAction] = useState("");
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const [panel, setPanel] = useState<"models" | "restore" | "settings" | "setup" | null>(null);
  const [base, setBase] = useState(defaultURL);
  const [draft, setDraft] = useState("");
  const [invalid, setInvalid] = useState("");
  const [automatic, setAutomatic] = useState(() => localStorage.getItem("cpa.autoUpdate") !== "off");
  const [updateNote, setUpdateNote] = useState("");
  const [showVersion, setShowVersion] = useState(false);
  const [updateFailed, setUpdateFailed] = useState(false);
  const versionBox = useRef<HTMLDivElement>(null);
  const versionButton = useRef<HTMLButtonElement>(null);
  const [checking, setChecking] = useState(false);
  const [offered, setOffered] = useState<string | null>(null);
  const installed = tools.filter((t) => states[t].configured);
  const configured = installed.length > 0;
  const savedURL = savedBase(states);
  const changedURL = base !== savedURL;
  const updating = action === "install";
  const dialog = useRef<HTMLDialogElement>(null);
  const busy = !!action;
  const token = key.trim();
  const chosen = tools.filter((t) => selected[t]);
  const additions = chosen.filter((t) => !states[t].configured);
  const current = configured && !token && !changedURL;
  const adding = current && additions.length > 0;
  const folded = current && !expanded;
  const verifiedAny = chosen.some((t) => !!verified[t]);
  const info = (t: Tool) => (token ? verified[t] : changedURL ? null : states[t].summary);
  const catalogs = tools.filter((t) => info(t));
  const single = catalogs.length === 1 && !adding ? info(catalogs[0]) : null;
  const visible = tools.filter(
    (t) =>
      states[t].detected ||
      states[t].configured ||
      selected[t] ||
      (t === "codex" && !tools.some((k) => states[k].detected || states[k].configured)),
  );
  const showAll = more || visible.length === tools.length;
  const focusError = tools
    .map((t) =>
      issues[t] ? (t === "codex" && !states.claude.detected ? "" : name[t] + " · ") + issues[t] : "",
    )
    .filter(Boolean)
    .join("；");
  const editable = !busy && !key && !changedURL;
  const idle = useRef(false);
  idle.current = loaded && editable && !panel && !showVersion && automatic;
  const nextUpdate = useRef(0);
  const canInstall = useRef({ home: false, settings: false });
  canInstall.current = {
    home: showVersion && !panel && editable,
    settings: panel === "settings" && editable && draft === base,
  };
  const requesting = useRef(false);
  async function checkUpdate(source: "auto" | "home" | "settings", confirmed?: string | null) {
    if (requesting.current || (source === "auto" && !idle.current)) return;
    requesting.current = true;
    // Count a user-initiated check, too. “Later” must survive the startup timer.
    nextUpdate.current = Date.now() + 6 * 3600000;
    if (source === "home") setShowVersion(true);
    setUpdateFailed(false);
    setChecking(true);
    try {
      const { latest, version } = await api.updates();
      setOffered(latest ?? null);
      if (!latest) {
        setUpdateNote("已是最新版本 v" + version);
        return;
      }
      setUpdateNote("可更新至 v" + latest);
      if (source === "auto" ? !idle.current : confirmed !== latest || !canInstall.current[source]) return;
      setShowVersion(false);
      setPanel(null);
      setAction("install");
      setMessage("正在安装 v" + latest + "，完成后自动重启…");
      try {
        await api.installUpdate(latest);
      } catch (e) {
        setAction("");
        setMessage("");
        setError(msg(e));
        setUpdateNote(msg(e));
      }
    } catch (e) {
      setOffered(null);
      setUpdateFailed(true);
      setUpdateNote(msg(e));
    } finally {
      requesting.current = false;
      setChecking(false);
    }
  }
  function closeVersion() {
    setShowVersion(false);
    versionButton.current?.focus();
  }
  useEffect(() => {
    if (!showVersion) return;
    const outside = (e: Event) => {
      if (!versionBox.current?.contains(e.target as Node)) setShowVersion(false);
    };
    const escape = (e: KeyboardEvent) => {
      if (e.key === "Escape") closeVersion();
    };
    document.addEventListener("keydown", escape);
    document.addEventListener("pointerdown", outside);
    document.addEventListener("focusin", outside);
    return () => {
      document.removeEventListener("keydown", escape);
      document.removeEventListener("pointerdown", outside);
      document.removeEventListener("focusin", outside);
    };
  }, [showVersion]);
  useEffect(() => {
    if (!automatic) return;
    const timer = setInterval(() => {
      if (Date.now() >= nextUpdate.current) void checkUpdate("auto");
    }, 15000);
    return () => clearInterval(timer);
  }, [automatic]);
  async function saveURL() {
    try {
      const next = await api.normalizeURL(draft);
      if (next !== base) {
        edit("");
        setExpanded(true);
        setVerified({});
        setBase(next);
        setError("");
        setMessage(next !== savedURL ? "请重新输入此地址的 Key，配置后生效。" : "");
      }
      setPanel(null);
    } catch (e) {
      setInvalid(msg(e));
    }
  }

  useEffect(() => {
    let live = true,
      initialized = false;
    const pairFailed = { ...none };
    async function initialize() {
      if (initialized) return;
      const pair = await Promise.allSettled(tools.map(statusOf));
      if (!live || initialized) return;
      initialized = true;
      const suggested = await api.windowReady().catch((e) => {
        if (live) setError(msg(e));
        return null;
      });
      if (!live) return;
      tools.forEach((t, i) => (pairFailed[t] = pair[i].status === "rejected"));
      const next = byTool((_, i) => {
        const r = pair[i];
        return r.status === "fulfilled" ? r.value : { ...empty, warning: msg(r.reason) };
      });
      setStates(next);
      setBase(savedBase(next));
      setSelected(byTool((t) => next[t].configured || next[t].detected));
      setIssues(byTool((t) => next[t].warning ?? ""));
      if (suggested) {
        setDraft(suggested);
        setPanel("setup");
      }
      setLoaded(true);
    }
    void initialize();
    function synced(t: Tool, s: Summary) {
      if (!live) return;
      setStates((prev) => ({ ...prev, [t]: { ...prev[t], configured: true, summary: s, warning: null } }));
      if (!initialized || pairFailed[t]) {
        setSelected((prev) => ({ ...prev, [t]: true }));
        setBase(s.api_url ?? defaultURL);
        pairFailed[t] = false;
      }
      setIssues((prev) => ({ ...prev, [t]: "" }));
      setConnected((prev) => ({ ...prev, [t]: true }));
      if (s.changed || s.pending)
        setMessage(s.pending ? "部分模型暂时不可用，下次同步确认。" : "请重新启动 " + name[t] + "。");
    }
    function paused(t: Tool, e: string) {
      if (!live) return;
      setIssues((prev) => ({ ...prev, [t]: e }));
      setConnected((prev) => ({ ...prev, [t]: false }));
      if (authError(e)) setExpanded(true);
    }
    const stop = api.watch(
      (s) => synced("codex", s),
      (e) => paused("codex", e),
      initialize,
      (s) => synced("claude", s),
      (e) => paused("claude", e),
      synced,
      paused,
    );
    return () => {
      live = false;
      stop();
    };
  }, []);
  useEffect(() => {
    if (!token || !chosen.length) {
      setCheckingKey(false);
      return;
    }
    let live = true;
    setCheckingKey(true);
    const timer = setTimeout(async () => {
      let shared: Promise<Summary> | undefined;
      const results = await Promise.allSettled(
        chosen.map((t) =>
          t === "codex"
            ? api.verify(token, base)
            : t === "claude"
              ? api.claudeVerify(token, base)
              : (shared ??= api.toolVerify(token, base)),
        ),
      );
      if (!live) return;
      const previews: typeof verified = {},
        failures: typeof issues = {};
      results.forEach((r, i) => {
        if (r.status === "fulfilled") previews[chosen[i]] = r.value;
        else failures[chosen[i]] = msg(r.reason);
      });
      setVerified(previews);
      setIssues(failures);
      setCheckingKey(false);
    }, 450);
    return () => {
      live = false;
      clearTimeout(timer);
    };
  }, [token, base, selected]);
  useEffect(() => {
    if (panel) dialog.current?.showModal();
    else dialog.current?.close();
  }, [panel]);
  async function recheck() {
    if (busy) return;
    setAction("detect");
    setMessage("");
    try {
      const list = await Promise.all(
        tools.map(async (t) => (t === "codex" ? api.detectCodex() : (await statusOf(t)).detected)),
      );
      setStates((prev) => byTool((t, i) => ({ ...prev[t], detected: list[i] })));
      setSelected((prev) => byTool((t, i) => prev[t] || list[i]));
      if (!list.some(Boolean)) setMessage("未检测到 Codex，安装后请重新检测。");
    } catch (e) {
      setError(msg(e));
    } finally {
      setAction("");
    }
  }
  function edit(s: string) {
    if (s.trim() !== token) {
      setVerified({});
      setIssues({});
      setError("");
      setMessage("");
    }
    setKey(s);
  }
  const syncing = current && !adding;
  const ready = loaded && !busy && chosen.length > 0 && (current || (!!token && !checkingKey && verifiedAny));
  async function run(restore = false) {
    if (busy || !loaded) return;
    const targets = restore ? installed.filter((t) => restoreSet[t]) : adding ? additions : chosen;
    if (!targets.length) return;
    setPanel(null);
    setAction(restore ? "restore" : syncing ? "sync" : "apply");
    setError("");
    setMessage("");
    const next = { ...states },
      failures: typeof issues = { ...issues },
      successes: Tool[] = [],
      restart: Tool[] = [];
    for (const t of targets) {
      try {
        if (restore) {
          await (t === "codex" ? api.restore() : t === "claude" ? api.claudeRestore() : api.toolRestore(t));
          next[t] = { ...states[t], configured: false, summary: null, warning: null };
          restart.push(t);
        } else {
          if (token && !verified[t]) throw issues[t] ?? "验证未通过";
          const s = syncing
            ? await (t === "codex" ? api.sync() : t === "claude" ? api.claudeSync() : api.toolSync(t))
            : await (t === "codex"
                ? api.apply(token || null, base)
                : t === "claude"
                  ? api.claudeApply(token || null, base)
                  : api.toolApply(t, token || null, base));
          next[t] = { ...states[t], configured: true, summary: s, warning: null };
          if (s.changed) restart.push(t);
        }
        delete failures[t];
        successes.push(t);
        setConnected((prev) => ({ ...prev, [t]: !restore }));
      } catch (e) {
        failures[t] = msg(e);
        setConnected((prev) => ({ ...prev, [t]: false }));
      }
    }
    const errors = Object.values(failures);
    setStates(next);
    setIssues(failures);
    if (successes.length) {
      setKey("");
      setVerified({});
      setBase(savedBase(next));
      setExpanded(errors.some(authError));
      if (restore)
        setSelected((prev) => ({ ...prev, ...Object.fromEntries(successes.map((t) => [t, false])) }));
      const names = successes.map((t) => name[t]).join("、");
      setMessage(
        (restore ? "已恢复 " : syncing ? "已同步 " : "已配置 ") +
          names +
          (restart.length
            ? "，请重启" +
              (restart.length === successes.length ? "" : " " + restart.map((t) => name[t]).join("、")) +
              "。"
            : next.codex.summary?.pending
              ? "，部分模型待确认"
              : "。"),
      );
    } else if (errors.some(authError)) setExpanded(true);
    setAction("");
  }
  const panelTitle = panel === "setup" ? "确认使用这个网关？" :
    panel === "settings" ? "设置" : panel === "models" ? "工具模型" : "恢复原配置？";
  const statusLabel = installed.some((t) => connected[t] && states[t].summary?.api_url === base)
    ? "已连接 CPA"
    : "已保存";
  const tip = adding
    ? additions.length > 1
      ? "仅新增 " + additions.length + " 个工具，已有配置保留"
      : "仅新增 " +
        additions.map((t) => name[t]).join("、") +
        "，保留 " +
        installed.map((t) => name[t]).join("、") +
        " 配置"
    : configured
      ? "关闭窗口后留在托盘，每 30 分钟同步一次。"
      : "配置前自动备份，可随时恢复。";
  const settingsButton = (
    <button
      type="button"
      className="endpoint"
      title={base + " · 设置"}
      aria-label="设置 API URL 和自动更新"
      disabled={busy || !loaded}
      onClick={() => {
        setDraft(base);
        setInvalid("");
        setPanel("settings");
      }}
    >
      <span>{base.replace(/^https?:\/\//, "")}</span>
      <Icon name="settings" />
    </button>
  );
  return (
    <main>
      <header>
        <div className="mark" aria-hidden="true">
          <svg
            width="29"
            height="29"
            viewBox="0 0 32 32"
            fill="none"
            stroke="white"
            strokeWidth="3.4"
            strokeLinejoin="round"
            strokeLinecap="round"
          >
            <path d="m25 9-9-5L5 10v12l11 6 9-5" />
            <path d="m24 15-8-4-5 3v5l5 3 8-4" opacity=".65" />
          </svg>
        </div>
        <div>
          <strong>CPA</strong>
          <div className="version-line">
            Windows 客户端 ·
            <div className="version-box" ref={versionBox}>
              <button
                type="button"
                ref={versionButton}
                className="version-button"
                aria-label={"当前版本 v" + clientVersion + "，检查更新"}
                title="检查更新"
                aria-expanded={showVersion}
                aria-controls={showVersion ? "update-result" : undefined}
                disabled={!loaded || busy || checking}
                onClick={() => void checkUpdate("home")}
              >
                v{clientVersion}<Icon name="cycle" />
              </button>
              {showVersion && (
                <div className="update-result" id="update-result" role="group" aria-label="版本更新">
                  <div role="status" className={updateFailed ? "error" : ""}>
                    <Icon name={checking ? "cycle" : updateFailed ? "warning" : offered ? "upgrade" : "latest"} />
                    {checking ? "正在检查更新…" : updateFailed ? "无法检查更新" :
                      offered ? "发现新版本 v" + offered : "已是最新版本"}
                  </div>
                  <button type="button" className="update-close" title="关闭" aria-label="关闭" onClick={closeVersion}>
                    <Icon name="close" />
                  </button>
                  {!checking && (updateFailed || offered) && (
                    <>
                      <p>{updateFailed ? updateNote : editable ? "安装后 CPA 将自动重启。" : "请先完成或取消当前编辑。"}</p>
                      <div className="choices">
                        {offered && <button type="button" onClick={closeVersion}>稍后</button>}
                        <button type="button" className="confirm" disabled={!!offered && !editable}
                          onClick={() => void checkUpdate("home", offered)}>
                          {offered ? "安装并重启" : "重试"}
                        </button>
                      </div>
                    </>
                  )}
                </div>
              )}
            </div>
          </div>
        </div>
        <span className={"badge" + (current && !focusError && !adding ? " good" : "")}>
          <i />
          {focusError ? "需检查" : current && !adding ? "已配置" : "待配置"}
        </span>
      </header>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          if (ready) void run();
        }}
      >
        {folded ? (
          <div className="connection">
            <button
              type="button"
              aria-expanded="false"
              title="展开 Key 设置"
              aria-label="展开 Key 设置"
              disabled={busy}
              onClick={() => setExpanded(true)}
            >
              <Icon name={statusLabel === "已保存" ? "lock" : "check"} />
              {statusLabel}
            </button>
            {settingsButton}
            <button
              type="button"
              title="更换 Key"
              aria-label="更换 Key"
              disabled={busy}
              onClick={() => setExpanded(true)}
            >
              <Icon name="down" />
            </button>
          </div>
        ) : (
          <>
            <div className="key-label">
              <label htmlFor="api-key">API Key</label>
              {settingsButton}
              {configured && (
                <button
                  type="button"
                  title="收起并取消更改"
                  aria-label="收起并取消更改"
                  disabled={busy}
                  onClick={() => {
                    edit("");
                    setBase(savedURL);
                    setExpanded(false);
                  }}
                >
                  <Icon name="close" />
                </button>
              )}
            </div>
            <div className="input">
              <Icon name="key" />
              <input
                id="api-key"
                type="password"
                maxLength={2048}
                autoComplete="off"
                spellCheck={false}
                value={key}
                onChange={(e) => edit(e.target.value)}
                placeholder={configured && !changedURL ? "已加密保存，粘贴新 Key 可更换" : base === defaultURL ? "粘贴您的 CPA Key" : "粘贴此网关的 Key"}
                disabled={busy || !loaded}
              />
              {key ? (
                <button
                  type="button"
                  aria-label="清空输入"
                  title="清空输入"
                  onClick={() => edit("")}
                  disabled={busy}
                >
                  <Icon name="close" />
                </button>
              ) : (
                <Icon name="lock" />
              )}
            </div>
            <div className="hint" aria-live="polite">
              {token
                ? !chosen.length
                  ? "请勾选工具"
                  : checkingKey
                    ? "正在验证…"
                    : verifiedAny
                      ? "已连接 CPA"
                      : "验证未通过"
                : "仅保存在此 Windows 账户下"}
            </div>
          </>
        )}
        <div className="tools-head">
          <h2>选择工具</h2>
          {loaded && !states.codex.detected && !states.codex.configured && (
            <button
              type="button"
              title="打开 OpenAI 官方安装指南"
              onClick={() => void api.openGuide().catch((e) => setError(msg(e)))}
            >
              <Icon name="external" />
              安装 Codex
            </button>
          )}
          {visible.length < tools.length && (
            <button type="button" aria-expanded={more} onClick={() => setMore(!more)}>
              <Icon name="more" />
              {more ? "收起" : "更多工具"}
            </button>
          )}
          <button
            type="button"
            title="重新检测工具"
            aria-label="重新检测工具"
            disabled={busy || !loaded}
            onClick={recheck}
          >
            <Icon name="refresh" />
          </button>
        </div>
        <div className="tool-list">
          {(showAll ? tools : visible).map((t) => (
            <label key={t} className={"tool" + (selected[t] ? " selected" : "")}>
              <img
                className={"tool-icon " + t}
                alt=""
                src={"/tools/" + t + (t === "codex" || t === "claude" ? ".png" : ".svg")}
              />
              <b>{name[t]}</b>
              <em className={issues[t] ? "error" : ""}>
                {!loaded
                  ? "检测中"
                  : issues[t]
                    ? "需检查"
                    : states[t].configured
                      ? "已配置"
                      : states[t].detected
                        ? "已检测到"
                        : "可预配置"}
              </em>
              <input
                type="checkbox"
                checked={selected[t]}
                disabled={busy || !loaded}
                onChange={(e) => {
                  setSelected({ ...selected, [t]: e.target.checked });
                  setMessage("");
                  if (token) {
                    setVerified({});
                    setIssues({});
                  }
                }}
                aria-label={name[t]}
              />
            </label>
          ))}
        </div>
        <button
          type="button"
          className="catalog"
          disabled={!catalogs.length}
          onClick={() => setPanel("models")}
        >
          <span>{single?.model ?? "自动匹配模型"}</span>
          <span>
            {single && catalogs[0] === "codex" ? single.models.length + " 个可选模型" : "查看模型"}
            <Icon name="arrow" />
          </span>
        </button>
        <button className="primary" type="submit" disabled={!ready}>
          <Icon name={syncing ? "refresh" : "check"} />
          {action === "sync"
            ? "正在同步…"
            : action === "apply"
              ? "正在配置…"
              : syncing
                ? "同步模型"
                : configured && token
                  ? "更换 Key 并配置"
                  : "一键配置"}
        </button>
      </form>
      <div role="status" className={error || focusError ? "message error" : "message"}>
        {updating
          ? message
          : error || (adding && !focusError ? tip : [message, focusError].filter(Boolean).join(" · ") || tip)}
      </div>
      <footer>
        <span>
          <Icon name="shield" />
          {installed.length
            ? "上次同步 " + time(Math.max(...installed.map((t) => states[t].summary?.updated ?? 0)))
            : "自动备份"}
        </span>
        <button
          disabled={!configured || busy}
          onClick={() => {
            setRestoreSet(byTool((t) => installed.length === 1 && states[t].configured));
            setPanel("restore");
          }}
        >
          <Icon name="history" />
          恢复原配置
        </button>
      </footer>
      <dialog
        ref={dialog}
        onCancel={() => setPanel(null)}
        aria-label={panel === "models" ? "模型目录" : panel === "restore" ? "恢复配置确认" : panelTitle}
      >
        <div className="dialog-head">
          <b>{panelTitle}</b>
          <button title="关闭" aria-label="关闭" onClick={() => setPanel(null)}>
            <Icon name="close" />
          </button>
        </div>
        {panel === "setup" ? (
          <div className="preferences">
            <strong className="setup-address">{draft}</strong>
            <p>请核对服务商公布的地址。配置后，所选工具会将请求和相关项目内容发往这里。</p>
            <div className="choices">
              <button autoFocus onClick={() => setPanel(null)}>取消</button>
              <button className="confirm" onClick={() => {
                edit("");
                setSelected({ ...none });
                setVerified({});
                setExpanded(true);
                setBase(draft);
                setMessage("请填写该服务商的 Key，勾选要配置的工具。");
                setPanel(null);
              }}>确认地址</button>
            </div>
          </div>
        ) : panel === "settings" ? (
          <div className="preferences">
            <form
              onSubmit={(e) => {
                e.preventDefault();
                void saveURL();
              }}
            >
              <div className="pref-row">
                <label htmlFor="base-url">API URL</label>
                <button
                  type="button"
                  onClick={() => {
                    setDraft(defaultURL);
                    setInvalid("");
                  }}
                >
                  恢复默认
                </button>
              </div>
              <input
                id="base-url"
                autoComplete="off"
                spellCheck={false}
                value={draft}
                maxLength={1024}
                onChange={(e) => {
                  setDraft(e.target.value);
                  setInvalid("");
                }}
              />
              <small className={invalid ? "error" : ""} role="status">
                {invalid || "更换地址需重新输入 Key，一键配置后生效。"}
              </small>
              <div className="choices">
                <button className="confirm" disabled={!draft.trim()}>
                  确定
                </button>
              </div>
            </form>
            <div className="pref-row">
              <label>
                <input
                  type="checkbox"
                  checked={automatic}
                  onChange={(e) => {
                    const value = e.target.checked;
                    localStorage.setItem("cpa.autoUpdate", value ? "on" : "off");
                    setAutomatic(value);
                  }}
                />{" "}
                自动安装更新
              </label>
              <button
                type="button"
                disabled={checking || busy || draft !== base || !!(offered && (key || changedURL))}
                onClick={() => void checkUpdate("settings", offered)}
              >
                <Icon name="refresh" />
                {checking ? "检查中…" : offered ? "安装并重启" : "检查更新"}
              </button>
            </div>
            <small role="status">{updateNote || "启动后及每 6 小时检查，空闲时更新并重启。"}</small>
          </div>
        ) : panel === "models" ? (
          <>
            <ul>
              {catalogs.map((t) => {
                const s = info(t)!;
                return (
                  <li key={t} className="model-section">
                    <b>{name[t]}</b>
                    <small>
                      {s.api_url || base} ·{" "}
                      {t !== "claude" ? s.models.length + " 个可选模型" : "自动匹配 · 已通过计数检查"}
                    </small>
                    {s.models.map((id) => (
                      <div key={id}>
                        {id}
                        {id === s.model && <em>默认</em>}
                      </div>
                    ))}
                  </li>
                );
              })}
            </ul>
          </>
        ) : (
          <>
            <p>恢复所选工具接入 CPA 前的配置，并移除该工具保存的 Key。其他工具保持不变。</p>
            {installed.map((t) => (
              <label key={t} className="restore-tool">
                <input
                  type="checkbox"
                  checked={restoreSet[t]}
                  onChange={(e) => setRestoreSet({ ...restoreSet, [t]: e.target.checked })}
                />
                {name[t]}
              </label>
            ))}
            <div className="choices">
              <button onClick={() => setPanel(null)}>取消</button>
              <button
                className="confirm"
                disabled={!installed.some((t) => restoreSet[t])}
                onClick={() => run(true)}
              >
                确认恢复
              </button>
            </div>
          </>
        )}
      </dialog>
    </main>
  );
}
