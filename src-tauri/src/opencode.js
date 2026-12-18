// CPA OpenCode plugin. Keep credentials out of opencode.json and debug config.
import { execFileSync } from "node:child_process";

export const AishuiCPA = async () => ({
  "chat.headers": async ({ model, provider }, output) => {
    if (model.providerID !== "aishui-cpa") return;
    if (model.api?.url !== endpoint || (provider?.options?.baseURL ?? endpoint) !== endpoint ||
        model.api?.npm !== "@ai-sdk/openai-compatible") {
      throw new Error("CPA provider changed. Check your OpenCode configuration.");
    }
    const key = execFileSync(exe, ["--tool-auth", "opencode", tag], {
      encoding: "utf8", windowsHide: true, timeout: 10000, stdio: ["ignore", "pipe", "ignore"]
    }).trim();
    if (!key) throw new Error("CPA credential unavailable");
    output.headers.Authorization = "Bearer " + key;
  }
});
