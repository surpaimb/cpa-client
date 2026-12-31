import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { version } from "../package.json";
import userEvent from "@testing-library/user-event";
import { expect, test, vi, beforeEach } from "vitest";
import * as api from "./api";
import App from "./App";

const catalog = {
  api_url: "https://cpa.aishui.ren/v1",
  models: ["gpt-6.3-astra", "alt"],
  total: 3,
  model: "gpt-6.3-astra",
  updated: 1,
  changed: true,
  pending: false,
};
vi.mock("./api", () => ({
  toolStatus: vi.fn(),
  toolVerify: vi.fn(),
  toolApply: vi.fn(),
  toolSync: vi.fn(),
  toolRestore: vi.fn(),
  claudeStatus: vi.fn(),
  claudeVerify: vi.fn(),
  claudeApply: vi.fn(),
  claudeSync: vi.fn(),
  claudeRestore: vi.fn(),
  normalizeURL: vi.fn(),
  updates: vi.fn(),
  installUpdate: vi.fn(),
  status: vi.fn(),
  windowReady: vi.fn(async () => null),
  detectCodex: vi.fn(),
  openGuide: vi.fn(async () => {}),
  verify: vi.fn(),
  apply: vi.fn(),
  sync: vi.fn(),
  watch: vi.fn(() => () => {}),
  restore: vi.fn(),
}));
const claudeCatalog = { ...catalog, models: ["claude-sonnet"], model: "claude-sonnet" };
beforeEach(() => {
  vi.clearAllMocks();
  vi.mocked(api.toolStatus).mockResolvedValue({
    configured: false,
    detected: false,
    warning: null,
    summary: null,
  });
  vi.mocked(api.toolApply).mockResolvedValue(catalog);
  vi.mocked(api.claudeStatus).mockResolvedValue({
    configured: false,
    detected: false,
    summary: null,
    warning: null,
  });
  vi.mocked(api.claudeVerify).mockResolvedValue(claudeCatalog);
  vi.mocked(api.claudeApply).mockResolvedValue(claudeCatalog);
  vi.mocked(api.status).mockResolvedValue({
    configured: false,
    detected: true,
    summary: null,
    warning: null,
  });
  vi.mocked(api.verify).mockResolvedValue(catalog);
  vi.mocked(api.apply).mockResolvedValue(catalog);
  HTMLDialogElement.prototype.showModal = function () {
    this.setAttribute("open", "");
  };
  HTMLDialogElement.prototype.close = function () {
    this.removeAttribute("open");
  };
});
test("one credential, checked tools only, model count, restore", async () => {
  const u = userEvent.setup();
  render(<App />);
  await screen.findByText("已检测到");
  const button = screen.getByText("一键配置");
  expect(button).toBeDisabled();
  const input = screen.getByLabelText("API Key");
  expect(input).toHaveAttribute("type", "password");
  await u.type(input, "fixture");
  await screen.findByText("已连接 CPA");
  expect(screen.getByText("2 个可选模型")).toBeVisible();
  const check = screen.getByRole("checkbox");
  expect(check).toBeChecked();
  await u.click(check);
  expect(button).toBeDisabled();
  await u.click(check);
  await screen.findByText("已连接 CPA");
  await u.click(button);
  expect(api.apply).toHaveBeenCalledWith("fixture", catalog.api_url);
  await waitFor(() => expect(screen.queryByLabelText("API Key")).toBeNull());
  expect(screen.getByRole("checkbox")).not.toBeChecked();
  await u.click(screen.getByRole("checkbox"));
  expect(screen.getByText("同步模型")).toBeEnabled();
  await u.click(screen.getByText("恢复原配置"));
  expect(api.restore).not.toHaveBeenCalled();
  await u.click(screen.getByText("确认恢复"));
  expect(api.restore).toHaveBeenCalledTimes(1);
});
test("an invalid key never enables write", async () => {
  vi.mocked(api.verify).mockRejectedValue("Key 无效");
  const u = userEvent.setup();
  render(<App />);
  await screen.findByText("已检测到");
  await u.type(screen.getByLabelText("API Key"), "bad");
  await screen.findByText("Key 无效");
  expect(screen.getByText("一键配置")).toBeDisabled();
  expect(api.apply).not.toHaveBeenCalled();
});

test("the tray retry can recover the UI after a startup lock", async () => {
  vi.mocked(api.status).mockRejectedValueOnce("正在配置，请稍后重试");
  render(<App />);
  await screen.findByText("正在配置，请稍后重试");
  const onSync = vi.mocked(api.watch).mock.calls[0][0];
  act(() => onSync(catalog));
  expect(screen.getByText("同步模型")).toBeEnabled();
  expect(screen.getByRole("checkbox")).toBeChecked();
  expect(screen.getByText("2 个可选模型")).toBeVisible();
});

test("startup shows install guide for missing Codex and supports rechecking without writes", async () => {
  vi.mocked(api.status).mockResolvedValueOnce({
    configured: false,
    detected: false,
    summary: null,
    warning: null,
  });
  vi.mocked(api.detectCodex).mockResolvedValueOnce(false).mockResolvedValueOnce(true);
  const u = userEvent.setup();
  render(<App />);
  const guide = await screen.findByRole("button", { name: "安装 Codex" });
  expect(api.windowReady).toHaveBeenCalledTimes(1);
  expect(screen.getByRole("checkbox")).not.toBeChecked();
  await u.click(guide);
  expect(api.openGuide).toHaveBeenCalledTimes(1);
  const again = screen.getByRole("button", { name: "重新检测工具" });
  await u.click(again);
  expect(await screen.findByText("未检测到 Codex，安装后请重新检测。")).toBeVisible();
  await u.click(again);
  expect(await screen.findByText("已检测到")).toBeVisible();
  expect(screen.getByRole("checkbox")).toBeChecked();
  expect(screen.queryByText("安装 Codex")).toBeNull();
  expect(api.apply).not.toHaveBeenCalled();
});

test("changing gateway clears the previous input and verifies only a fresh key", async () => {
  const u = userEvent.setup();
  const other = "https://alt.example/v1";
  vi.mocked(api.status).mockResolvedValueOnce({
    configured: true,
    detected: true,
    summary: catalog,
    warning: null,
  });
  vi.mocked(api.normalizeURL).mockResolvedValueOnce(other);
  render(<App />);
  await screen.findByText("已保存");
  expect(screen.queryByLabelText("API Key")).toBeNull();
  await u.click(screen.getByLabelText("展开 Key 设置"));
  const input = screen.getByLabelText("API Key");
  await u.click(screen.getByRole("checkbox", { name: "Codex" }));
  await u.type(input, "old");
  await screen.findByText("已连接 CPA");
  await u.click(screen.getByRole("button", { name: "设置 API URL 和自动更新" }));
  const url = screen.getByLabelText("API URL");
  await u.clear(url);
  await u.type(url, other);
  await u.click(screen.getByRole("button", { name: "确定" }));
  await waitFor(() => expect(input).toHaveValue(""));
  expect(api.verify).toHaveBeenCalledTimes(1);
  expect(api.apply).not.toHaveBeenCalled();
  vi.mocked(api.verify).mockResolvedValueOnce({ ...catalog, api_url: other });
  vi.mocked(api.apply).mockResolvedValueOnce({ ...catalog, api_url: other });
  expect(screen.getByRole("checkbox", { name: "Codex" })).not.toBeChecked();
  await u.click(screen.getByRole("checkbox", { name: "Codex" }));
  await u.type(input, "fresh");
  await screen.findByText("已连接 自定义");
  expect(api.verify).toHaveBeenLastCalledWith("fresh", other);
  await u.click(screen.getByRole("button", { name: /^一键配置/ }));
  expect(api.apply).not.toHaveBeenCalled();
  await u.click(screen.getByText("确认配置"));
  expect(api.apply).toHaveBeenCalledWith("fresh", other);
  await waitFor(() => expect(screen.getByText("一键配置")).toBeDisabled());
});
const versionButton = () => screen.getByRole("button", { name: "当前版本 v" + version + "，检查更新" });
test("version is local, repeated manual checks never install, and a changed release requires new consent", async () => {
  const u = userEvent.setup();
  vi.mocked(api.updates).mockResolvedValue({ version, latest: "1.0.0" });
  vi.mocked(api.installUpdate).mockResolvedValueOnce(undefined);
  render(<App />);
  await screen.findByText("已检测到");
  expect(versionButton()).toHaveTextContent("v" + version);
  expect(api.updates).not.toHaveBeenCalled();
  versionButton().focus();
  await u.keyboard("{Enter}");
  await screen.findByText("发现新版本 v1.0.0");
  await u.click(screen.getByText("稍后"));
  expect(versionButton()).toHaveFocus();
  await u.click(versionButton());
  await screen.findByText("发现新版本 v1.0.0");
  vi.mocked(api.updates).mockResolvedValue({ version, latest: "1.0.1" });
  await u.click(screen.getByText("安装并重启"));
  await screen.findByText("发现新版本 v1.0.1");
  expect(api.installUpdate).not.toHaveBeenCalled();
  await u.click(screen.getByText("安装并重启"));
  expect(api.installUpdate).toHaveBeenCalledExactlyOnceWith("1.0.1");
  expect(api.apply).not.toHaveBeenCalled();
});
test("failed version checks can retry, keep the current version and close with Escape", async () => {
  const u = userEvent.setup();
  vi.mocked(api.updates).mockRejectedValueOnce("网络中断").mockResolvedValueOnce({ version, latest: null });
  render(<App />);
  await screen.findByText("已检测到");
  await u.click(versionButton());
  await screen.findByText("网络中断");
  expect(versionButton()).toBeVisible();
  await u.click(screen.getByText("重试"));
  await screen.findByText("已是最新版本");
  await u.keyboard("{Escape}");
  expect(versionButton()).toHaveAttribute("aria-expanded", "false");
  expect(api.installUpdate).not.toHaveBeenCalled();
});
test("a pending check is single-flight and cannot install over an edited key", async () => {
  const u = userEvent.setup();
  let finish!: () => void;
  vi.mocked(api.updates).mockReturnValueOnce(new Promise((resolve) => {
    finish = () => resolve({ version, latest: "1.0.0" });
  }));
  render(<App />);
  await screen.findByText("已检测到");
  await u.type(screen.getByLabelText("API Key"), "fixture");
  await u.click(versionButton());
  expect(versionButton()).toBeDisabled();
  expect(screen.getByText("正在检查更新…")).toBeVisible();
  await act(async () => finish());
  expect(screen.getByText("安装并重启")).toBeDisabled();
  expect(api.updates).toHaveBeenCalledTimes(1);
  expect(api.installUpdate).not.toHaveBeenCalled();
});
test("Later defers startup installation until the next automatic cycle", async () => {
  vi.useFakeTimers();
  try {
    vi.mocked(api.updates).mockResolvedValue({ version, latest: "1.0.0" });
    await act(async () => { render(<App />); });
    await act(async () => { fireEvent.click(versionButton()); });
    fireEvent.click(screen.getByText("稍后"));
    await act(async () => { await vi.advanceTimersByTimeAsync(15000); });
    expect(api.installUpdate).not.toHaveBeenCalled();
    await act(async () => { await vi.advanceTimersByTimeAsync(6 * 3600000); });
    expect(api.installUpdate).toHaveBeenCalledExactlyOnceWith("1.0.0");
  } finally {
    vi.useRealTimers();
  }
});
test("update checks use no gateway or credentials", async () => {
  const u = userEvent.setup();
  vi.mocked(api.updates).mockResolvedValue({ version: "0.2.5", latest: "0.3.0" });
  vi.mocked(api.installUpdate).mockRejectedValueOnce("签名不匹配");
  render(<App />);
  await screen.findByText("已检测到");
  await u.click(screen.getByRole("button", { name: "设置 API URL 和自动更新" }));
  await u.click(screen.getByText("检查更新"));
  await screen.findByText("可更新至 v0.3.0");
  expect(api.installUpdate).not.toHaveBeenCalled();
  await u.click(screen.getByText("安装并重启"));
  await screen.findByText("签名不匹配");
  expect(api.installUpdate).toHaveBeenCalledWith("0.3.0");
  expect(api.apply).not.toHaveBeenCalled();
});

test("add Claude Code with a native saved key and independently restore only Claude", async () => {
  const u = userEvent.setup();
  vi.mocked(api.status).mockResolvedValueOnce({
    configured: true,
    detected: true,
    summary: catalog,
    warning: null,
  });
  vi.mocked(api.claudeStatus).mockResolvedValueOnce({
    configured: false,
    detected: true,
    summary: null,
    warning: null,
  });
  render(<App />);
  await screen.findByText("已保存");
  expect(screen.queryByLabelText("API Key")).toBeNull();
  expect(screen.getByLabelText("Claude Code")).not.toBeChecked();
  await u.click(screen.getByLabelText("Claude Code"));
  await u.click(screen.getByText("一键配置"));
  await waitFor(() => expect(screen.getByText("一键配置")).toBeDisabled());
  expect(api.claudeApply).toHaveBeenCalledWith(null, catalog.api_url);
  expect(api.apply).not.toHaveBeenCalled();
  expect(api.sync).not.toHaveBeenCalled();
  expect(screen.getByText("已连接 CPA")).toBeVisible();
  await u.click(screen.getByText("恢复原配置"));
  const confirm = screen.getByText("确认恢复");
  expect(confirm).toBeDisabled();
  const boxes = screen.getAllByRole("checkbox", { name: "Claude Code" });
  await u.click(boxes[boxes.length - 1]);
  await u.click(confirm);
  expect(api.claudeRestore).toHaveBeenCalledOnce();
  expect(api.restore).not.toHaveBeenCalled();
  expect(screen.queryByLabelText("API Key")).toBeNull();
});
test("only Claude selected works without Codex catalog and reopens after auth failure", async () => {
  const u = userEvent.setup();
  render(<App />);
  await screen.findByText("已检测到");
  await u.click(screen.getByText("更多工具"));
  await u.click(screen.getByLabelText("Codex"));
  await u.click(screen.getByLabelText("Claude Code"));
  await u.type(screen.getByLabelText("API Key"), "fixture");
  await screen.findByText("已连接 CPA");
  await u.click(screen.getByText("一键配置"));
  await waitFor(() => expect(screen.getByText("一键配置")).toBeDisabled());
  expect(api.claudeApply).toHaveBeenCalledWith("fixture", catalog.api_url);
  expect(api.verify).not.toHaveBeenCalled();
  expect(api.apply).not.toHaveBeenCalled();
  expect(screen.queryByLabelText("API Key")).toBeNull();
  act(() => vi.mocked(api.watch).mock.calls[0][4]("Key 无效或已停用"));
  expect(await screen.findByLabelText("API Key")).toHaveValue("");
  expect(screen.getByText(/Claude Code · Key 无效/)).toBeVisible();
});
test("one tool can succeed while another rejects the protocol", async () => {
  const u = userEvent.setup();
  vi.mocked(api.claudeStatus).mockResolvedValueOnce({
    configured: false,
    detected: true,
    summary: null,
    warning: null,
  });
  vi.mocked(api.claudeVerify).mockRejectedValueOnce("计数接口不可用");
  render(<App />);
  await screen.findByText("Claude Code");
  await u.type(screen.getByLabelText("API Key"), "fixture");
  await screen.findByText(/计数接口不可用/);
  await u.click(screen.getByText("一键配置"));
  await screen.findByText(/已配置 Codex.*计数接口不可用/);
  expect(api.claudeApply).not.toHaveBeenCalled();
  expect(api.apply).toHaveBeenCalledOnce();
});

test("Hermes must be explicitly selected on first detection", async () => {
  vi.mocked(api.toolStatus).mockImplementation(async (tool) => ({
    configured: false, detected: tool === "hermes", summary: null, warning: null,
  }));
  render(<App />);
  const box = await screen.findByRole("checkbox", { name: "Hermes Agent" });
  expect(box).not.toBeChecked();
  expect(document.querySelector('img[src="/tools/hermes.png"]')).toBeTruthy();
  expect(api.toolApply).not.toHaveBeenCalled();
});

test("adds detected tools using the saved connection and leaves both originals alone", async () => {
  const u = userEvent.setup();
  const saved = { configured: true, detected: true, summary: catalog, warning: null };
  vi.mocked(api.status).mockResolvedValueOnce(saved);
  vi.mocked(api.claudeStatus).mockResolvedValueOnce(saved);
  vi.mocked(api.toolStatus).mockResolvedValue({ ...saved, configured: false, summary: null });
  render(<App />);
  await screen.findByText("已保存");
  for (const name of ["OpenCode", "OpenClaw", "Pi", "Hermes Agent"]) {
    const checkbox = screen.getByRole("checkbox", { name });
    expect(checkbox).not.toBeChecked();
    await u.click(checkbox);
  }
  await screen.findByText(/仅新增 4/);
  expect(screen.queryByLabelText("API Key")).not.toBeInTheDocument();
  await u.click(screen.getByText("一键配置"));
  await screen.findByText(/Hermes Agent 会从本机/);
  expect(api.toolApply).not.toHaveBeenCalled();
  await u.click(screen.getByText("确认配置"));
  await waitFor(() => expect(api.toolApply).toHaveBeenCalledTimes(4));
  for (const t of ["opencode", "openclaw", "pi", "hermes"])
    expect(api.toolApply).toHaveBeenCalledWith(t, null, catalog.api_url);
  for (const fn of [api.apply, api.claudeApply, api.sync, api.claudeSync]) expect(fn).not.toHaveBeenCalled();
});

test.each([true, false])("provider address requires explicit confirmation (%s)", async (accept) => {
  const u = userEvent.setup();
  const base = "https://test.example.com/partner/v1";
  vi.mocked(api.windowReady).mockResolvedValueOnce(base);
  vi.mocked(api.status).mockResolvedValue({
    configured: true, detected: true, summary: catalog, warning: null,
  });
  render(<App />);
  await screen.findByText("确认使用这个网关？");
  expect(screen.getByText(base)).toBeVisible();
  expect(api.verify).not.toHaveBeenCalled();
  await u.click(screen.getByRole("button", {name: accept ? "确认地址" : "取消"}));
  if (accept) {
    const input = screen.getByLabelText("API Key");
    expect(input).toHaveValue("");
    expect(screen.getByRole("checkbox", {name: /Codex/})).not.toBeChecked();
    await u.click(screen.getByRole("checkbox", {name: /Codex/}));
    await u.type(input, "fixture");
    await waitFor(() => expect(api.verify).toHaveBeenCalledWith("fixture", base));
    expect(api.verify).toHaveBeenCalledTimes(1);
  } else {
    expect(screen.queryByLabelText("API Key")).not.toBeInTheDocument();
    expect(api.verify).not.toHaveBeenCalled();
  }
  expect(api.apply).not.toHaveBeenCalled();
  expect(api.sync).not.toHaveBeenCalled();
});

const etherGate = "https://ethergate.cn/v1";
const infistar = "https://infistar.cc/v1";
const api88 = "https://api.88api.net/v1";
const existing = (url: string) => ({
  detected: true, configured: true, summary: { ...catalog, api_url: url }, warning: null,
});

async function selectGateway(u: ReturnType<typeof userEvent.setup>, url: string) {
  await u.click(screen.getByLabelText("选择服务商"));
  const option = screen.getAllByRole("menuitemradio").find((item) => item.getAttribute("value") === url);
  expect(option).toBeDefined();
  await u.click(option!);
}

test("presets keep CPA first and EtherGate second and render the same logo in both states", async () => {
  const u = userEvent.setup();
  render(<App />);
  await screen.findByText("已检测到");
  const picker = screen.getByRole("button", { name: "选择服务商" });
  expect(picker).toHaveValue(catalog.api_url);
  await u.click(picker);
  const entries = screen.getAllByRole("menuitemradio");
  expect(entries.map((o) => o.getAttribute("value")))
    .toEqual([catalog.api_url, etherGate, api88, infistar, "custom"]);
  const icons = entries.slice(0, 4).map((o) => o.querySelector("img")?.getAttribute("src"));
  expect(icons).toEqual([expect.stringContaining("icon.png"), "/providers/ethergate.svg",
    "/providers/88api.png", "/providers/infistar.png"]);
  expect(entries[0]).toHaveAttribute("aria-checked", "true");
  expect(entries[0]).toHaveFocus();
  await u.keyboard("{Escape}");
  for (const [i, url] of [etherGate, api88, infistar, catalog.api_url].entries()) {
    await selectGateway(u, url);
    expect(picker).toHaveTextContent(url);
    expect(picker.querySelector("img")).toHaveAttribute("src", icons[(i + 1) % 4]);
    await u.click(picker);
    const current = screen.getByRole("menuitemradio", { checked: true });
    expect(current).toHaveTextContent(new URL(url).host);
    expect(current).toHaveFocus();
    await u.keyboard("{Escape}");
    expect(picker).toHaveFocus();
  }
  expect(api.apply).not.toHaveBeenCalled();
});

test("gateway keyboard selection, cancel, click away and custom settings do not submit the form", async () => {
  const u = userEvent.setup();
  render(<App />);
  await screen.findByText("已检测到");
  const picker = screen.getByLabelText("选择服务商");
  picker.focus();
  await u.keyboard("{ArrowDown}{ArrowDown}{Enter}");
  expect(picker).toHaveTextContent("EtherGate");
  expect(picker).toHaveValue(etherGate);
  await u.keyboard("{Enter}{ArrowDown}{Escape}");
  expect(picker).toHaveValue(etherGate);
  expect(screen.queryByRole("menu")).toBeNull();
  await u.click(picker);
  await u.click(screen.getByLabelText("API Key"));
  expect(screen.queryByRole("menu")).toBeNull();
  await u.click(picker);
  await u.keyboard("{End}{Enter}");
  expect(screen.getByLabelText("API URL")).toBeVisible();
  expect(picker).toHaveValue(etherGate);
  expect(api.apply).not.toHaveBeenCalled();
  expect(api.verify).not.toHaveBeenCalled();
});

test.each([[etherGate, "EtherGate"], [api88, "88API"], [infistar, "无限星河"]])("configures only Claude at %s", async (url, label) => {
  const u = userEvent.setup();
  vi.mocked(api.status).mockResolvedValueOnce(existing(catalog.api_url));
  vi.mocked(api.claudeStatus).mockResolvedValueOnce(existing(catalog.api_url));
  vi.mocked(api.claudeVerify).mockResolvedValueOnce({ ...claudeCatalog, api_url: url });
  vi.mocked(api.claudeApply).mockResolvedValueOnce({ ...claudeCatalog, api_url: url });
  render(<App />);
  const select = await screen.findByLabelText("选择服务商");
  await screen.findByText("已保存");
  expect(select).toHaveValue(catalog.api_url);
  await selectGateway(u, url);
  expect(screen.getAllByRole("checkbox").every((c) => !(c as HTMLInputElement).checked)).toBe(true);
  await u.type(screen.getByLabelText("API Key"), "fixture");
  await u.click(screen.getByRole("checkbox", { name: "Claude Code" }));
  await screen.findByText("已连接 " + label);
  await u.click(screen.getByText("一键配置"));
  expect(api.claudeApply).not.toHaveBeenCalled();
  expect(api.claudeVerify).toHaveBeenCalledWith("fixture", url);
  expect(api.verify).not.toHaveBeenCalled();
  await u.click(screen.getByText("取消"));
  expect(api.claudeApply).not.toHaveBeenCalled();
  await u.click(screen.getByText("一键配置"));
  await u.click(screen.getByText("确认配置"));
  await screen.findByText("已配置 · " + label);
  expect(select).toHaveValue(url);
  expect(screen.getByRole("checkbox", { name: "Claude Code" })).not.toBeChecked();
  expect(screen.getByText("已配置 · CPA")).toBeVisible();
  expect(api.claudeApply).toHaveBeenCalledWith("fixture", url);
  expect(api.apply).not.toHaveBeenCalled();
  expect(screen.queryByLabelText("API Key")).toBeNull();
  vi.mocked(api.claudeStatus).mockResolvedValueOnce(existing(catalog.api_url));
  await u.click(screen.getByLabelText("恢复 Claude Code 原配置"));
  expect(screen.getByText("Claude Code → CPA")).toBeVisible();
  await u.click(screen.getByText("确认恢复"));
  await waitFor(() => expect(screen.getAllByText("已配置 · CPA")).toHaveLength(2));
  expect(api.claudeRestore).toHaveBeenCalledOnce();
  expect(api.restore).not.toHaveBeenCalled();
});

test("mixed startup restores CPA as the default and scopes saved credentials", async () => {
  const u = userEvent.setup();
  vi.mocked(api.status).mockResolvedValueOnce(existing(api88));
  vi.mocked(api.claudeStatus).mockResolvedValueOnce(existing(catalog.api_url));
  vi.mocked(api.claudeApply).mockResolvedValueOnce({ ...claudeCatalog, api_url: api88 });
  render(<App />);
  await screen.findByText("已保存");
  const select = screen.getByLabelText("选择服务商");
  expect(select).toHaveValue(catalog.api_url);
  await selectGateway(u, infistar);
  await u.type(screen.getByLabelText("API Key"), "discard");
  await selectGateway(u, api88);
  expect(screen.queryByLabelText("API Key")).toBeNull();
  await u.click(screen.getByRole("checkbox", { name: "Claude Code" }));
  await u.click(screen.getByText("一键配置"));
  expect(api.claudeApply).not.toHaveBeenCalled();
  await u.click(screen.getByText("确认配置"));
  await waitFor(() => expect(api.claudeApply).toHaveBeenCalledWith(null, api88));
  expect(api.claudeSync).not.toHaveBeenCalled();
  expect(api.claudeVerify).not.toHaveBeenCalled();
  expect(api.apply).not.toHaveBeenCalled();
  await selectGateway(u, catalog.api_url);
  expect(screen.queryByLabelText("API Key")).toBeNull();
  await selectGateway(u, infistar);
  expect(screen.getByLabelText("API Key")).toHaveValue("");
});

test("switching while verifying ignores stale results and clears the draft", async () => {
  const u = userEvent.setup();
  let finish!: (s: typeof catalog) => void;
  vi.mocked(api.verify).mockImplementationOnce(() => new Promise((resolve) => { finish = resolve; }));
  render(<App />);
  await screen.findByText("已检测到");
  await u.type(screen.getByLabelText("API Key"), "example");
  await waitFor(() => expect(api.verify).toHaveBeenCalledOnce());
  await selectGateway(u, api88);
  await act(async () => finish(catalog));
  expect(screen.getByLabelText("API Key")).toHaveValue("");
  expect(screen.getByLabelText("Codex")).not.toBeChecked();
  expect(screen.getByText("一键配置")).toBeDisabled();
  expect(screen.queryByText("已连接 CPA")).toBeNull();
  expect(api.apply).not.toHaveBeenCalled();
});

test("20 tools: search, distinguish both Buddy editions and configure only the checked one", async () => {
  const u = userEvent.setup();
  vi.mocked(api.status).mockResolvedValueOnce({configured: true, detected: true, summary: catalog, warning: null});
  vi.mocked(api.toolStatus).mockImplementation(async (tool) => ({
    configured: false, detected: tool === "workbuddy", summary: null, warning: null,
  }));
  render(<App />);
  const wb = await screen.findByRole("checkbox", { name: "WorkBuddy" });
  expect(wb).not.toBeChecked();
  await u.click(screen.getByText("更多工具"));
  expect(document.querySelectorAll(".tool-row").length).toBe(20);
  const search = screen.getByRole("searchbox", {name: "搜索工具"});
  await u.type(search, "BuDDy");
  expect(document.querySelectorAll(".tool-row").length).toBe(2);
  await u.click(screen.getByRole("checkbox", { name: "WorkBuddy" }));
  expect(screen.getByRole("checkbox", {name:"WorkBuddy Code"})).not.toBeChecked();
  await u.click(screen.getByText("收起"));
  await u.click(screen.getByText("一键配置"));
  await screen.findByText(/明文保存 Key/);
  expect(api.toolApply).not.toHaveBeenCalled();
  await u.click(screen.getByText("确认配置"));
  await waitFor(() => expect(api.toolApply).toHaveBeenCalledTimes(1));
  expect(api.toolApply).toHaveBeenCalledWith("workbuddy", null, catalog.api_url);
  expect(api.apply).not.toHaveBeenCalled();
});
