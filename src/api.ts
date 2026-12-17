import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import type { Summary, Status } from "./types";

export const windowReady = () => invoke<void>("window_ready");
export const detectCodex = () => invoke<boolean>("detect_codex");
export const openGuide = () => invoke<void>("open_codex_guide");
export const status = () => invoke<Status>("status");
export const verify = (key: string) => invoke<Summary>("verify", { key });
export const apply = (key: string) => invoke<Summary>("apply", { key });
export const sync = () => invoke<Summary>("sync_models");
export const restore = () => invoke<void>("restore");
export function watch(onSync: (s: Summary) => void, onError: (e: string) => void, onIdle: () => void) {
  const subscriptions = [
    listen<Summary>("cpa-synced", e => onSync(e.payload)),
    listen<string>("cpa-paused", e => onError(e.payload)),
    listen("cpa-idle", onIdle)
  ];
  return () => subscriptions.forEach(p => void p.then(off => off()));
}
