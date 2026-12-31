import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import type { Summary, Status } from "./types";

export const normalizeURL = (apiUrl: string) => invoke<string>("normalize_api_url", { apiUrl });
export const updates = () => invoke<{ version: string; latest: string | null }>("check_update");
export const installUpdate = (version: string) => invoke<void>("install_update", { version });
export const windowReady = () => invoke<string | null>("window_ready");
export const detectCodex = () => invoke<boolean>("detect_codex");
export const openGuide = () => invoke<void>("open_codex_guide");
export const status = () => invoke<Status>("status");
export const verify = (key: string, apiUrl: string) => invoke<Summary>("verify", { key, apiUrl });
export const apply = (key: string | null, apiUrl: string) => invoke<Summary>("apply", { key, apiUrl });
export const sync = () => invoke<Summary>("sync_models");
export const restore = () => invoke<void>("restore");
export const claudeStatus = () => invoke<Status>("claude_status");
export const claudeVerify = (key: string, apiUrl: string) =>
  invoke<Summary>("claude_verify", { key, apiUrl });
export const claudeApply = (key: string | null, apiUrl: string) =>
  invoke<Summary>("claude_apply", { key, apiUrl });
export const claudeSync = () => invoke<Summary>("claude_sync");
export const claudeRestore = () => invoke<void>("claude_restore");
export type Extra = "opencode" | "openclaw" | "pi" | "hermes"
  | "desktop" | "gemini" | "grok" | "mcode" | "kimi" | "dsh" | "agy" | "omp" | "copilot" | "workbuddy" | "codebuddy" | "zcode" | "qoder" | "stepcode";
export const toolStatus = (tool: Extra) => invoke<Status>("tool_status", { tool });
export const toolVerify = (tool: Extra, key: string, apiUrl: string) => invoke<Summary>("tool_verify", { tool, key, apiUrl });
export const toolApply = (tool: Extra, key: string | null, apiUrl: string) =>
  invoke<Summary>("tool_apply", { tool, key, apiUrl });
export const toolSync = (tool: Extra) => invoke<Summary>("tool_sync", { tool });
export const toolRestore = (tool: Extra) => invoke<void>("tool_restore", { tool });
export function watch(
  onSync: (s: Summary) => void,
  onError: (e: string) => void,
  onIdle: () => void,
  onClaude: (s: Summary) => void,
  onClaudeError: (e: string) => void,
  onTool: (t: Extra, s: Summary) => void,
  onToolError: (t: Extra, e: string) => void,
) {
  const subscriptions = [
    listen<Summary>("cpa-synced", (e) => onSync(e.payload)),
    listen<string>("cpa-paused", (e) => onError(e.payload)),
    listen<Summary>("claude-synced", (e) => onClaude(e.payload)),
    listen<string>("claude-paused", (e) => onClaudeError(e.payload)),
    listen<[Extra, Summary]>("tool-synced", (e) => onTool(...e.payload)),
    listen<[Extra, string]>("tool-paused", (e) => onToolError(...e.payload)),
    listen("cpa-idle", onIdle),
  ];
  return () => subscriptions.forEach((p) => void p.then((off) => off()));
}
