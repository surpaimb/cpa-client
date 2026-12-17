import {act,render,screen,waitFor} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {expect,test,vi,beforeEach} from "vitest";
import * as api from "./api";
import App from "./App";

const catalog={api_url:"https://cpa.aishui.ren/v1",models:["gpt-6.3-astra","alt"],total:3,model:"gpt-6.3-astra",updated:1,changed:true,pending:false};
vi.mock("./api",()=>({normalizeURL:vi.fn(),updates:vi.fn(),installUpdate:vi.fn(),status:vi.fn(),windowReady:vi.fn(async()=>{}),detectCodex:vi.fn(),openGuide:vi.fn(async()=>{}),verify:vi.fn(),apply:vi.fn(),sync:vi.fn(),watch:vi.fn(()=>()=>{}),restore:vi.fn()}));
beforeEach(()=>{
 vi.clearAllMocks();
 vi.mocked(api.status).mockResolvedValue({configured:false,detected:true,summary:null,warning:null});
 vi.mocked(api.verify).mockResolvedValue(catalog);
 vi.mocked(api.apply).mockResolvedValue(catalog);
 HTMLDialogElement.prototype.showModal=function(){this.setAttribute("open","")};
 HTMLDialogElement.prototype.close=function(){this.removeAttribute("open")};
});
test("one credential, checked tools only, model count, restore",async()=>{
 const u=userEvent.setup(); render(<App/>);
 await screen.findByText("已检测到");
 const button=screen.getByText("一键配置");
 expect(button).toBeDisabled();
 const input=screen.getByLabelText("API Key");
 expect(input).toHaveAttribute("type","password");
 await u.type(input,"fixture");
 await screen.findByText("已连接 CPA");
 expect(screen.getByText("2 个可选模型")).toBeVisible();
 const check=screen.getByRole("checkbox");expect(check).toBeChecked();
 await u.click(check);expect(button).toBeDisabled();
 await u.click(check);await u.click(button);
 expect(api.apply).toHaveBeenCalledWith("fixture",catalog.api_url);
 await waitFor(()=>expect(input).toHaveValue(""));
 expect(screen.getByText("同步模型")).toBeEnabled();
 await u.click(screen.getByText("恢复原配置"));expect(api.restore).not.toHaveBeenCalled();
 await u.click(screen.getByText("确认恢复"));expect(api.restore).toHaveBeenCalledTimes(1);
});
test("an invalid key never enables write",async()=>{
 vi.mocked(api.verify).mockRejectedValue("Key 无效");
 const u=userEvent.setup();render(<App/>);await screen.findByText("已检测到");await u.type(screen.getByLabelText("API Key"),"bad");
 await screen.findByText("Key 无效");
 expect(screen.getByText("一键配置")).toBeDisabled();expect(api.apply).not.toHaveBeenCalled();
});

test("the tray retry can recover the UI after a startup lock",async()=>{
 vi.mocked(api.status).mockRejectedValueOnce("正在配置，请稍后重试");
 render(<App/>);
 await screen.findByText("正在配置，请稍后重试");
 const onSync = vi.mocked(api.watch).mock.calls[0][0];
 act(()=>onSync(catalog));
 expect(screen.getByText("同步模型")).toBeEnabled();
 expect(screen.getByRole("checkbox")).toBeChecked();
 expect(screen.getByText("2 个可选模型")).toBeVisible();
});

test("startup shows install guide for missing Codex and supports rechecking without writes",async()=>{
 vi.mocked(api.status).mockResolvedValueOnce({configured:false,detected:false,summary:null,warning:null});
 vi.mocked(api.detectCodex).mockResolvedValueOnce(false).mockResolvedValueOnce(true);
 const u=userEvent.setup();render(<App/>);
 const guide=await screen.findByRole("button",{name:"安装 Codex"});
 expect(api.windowReady).toHaveBeenCalledTimes(1);
 expect(screen.getByRole("checkbox")).not.toBeChecked();
 await u.click(guide);
 expect(api.openGuide).toHaveBeenCalledTimes(1);
 const again=screen.getByRole("button",{name:"重新检测 Codex"});
 await u.click(again);
 expect(await screen.findByText("未检测到 Codex，安装后请重新检测。")).toBeVisible();
 await u.click(again);
 expect(await screen.findByText("已检测到")).toBeVisible();
 expect(screen.getByRole("checkbox")).toBeChecked();
 expect(screen.queryByText("安装 Codex")).toBeNull();
 expect(api.apply).not.toHaveBeenCalled();
});

test("changing gateway clears the previous input and verifies only a fresh key",async()=>{
 const u=userEvent.setup();const other="https://alt.example/v1";
 vi.mocked(api.status).mockResolvedValueOnce({configured:true,detected:true,summary:catalog,warning:null});
 vi.mocked(api.normalizeURL).mockResolvedValueOnce(other);
 render(<App/>);await screen.findByText("已检测到");
 const input=screen.getByLabelText("API Key");
 await u.type(input,"old");
 await screen.findByText("已连接 CPA");
 await u.click(screen.getByRole("button",{name:"设置 API URL 和自动更新"}));
 const url=screen.getByLabelText("API URL");
 await u.clear(url);await u.type(url,other);await u.click(screen.getByRole("button",{name:"确定"}));
 await waitFor(()=>expect(input).toHaveValue(""));
 expect(api.verify).toHaveBeenCalledTimes(1);
 expect(api.apply).not.toHaveBeenCalled();
 vi.mocked(api.verify).mockResolvedValueOnce({...catalog,api_url:other});
 vi.mocked(api.apply).mockResolvedValueOnce({...catalog,api_url:other});
 await u.type(input,"fresh");await screen.findByText("已连接 CPA");
 expect(api.verify).toHaveBeenLastCalledWith("fresh",other);
 await u.click(screen.getByRole("button",{name:"更换 Key 并配置"}));
 expect(api.apply).toHaveBeenCalledWith("fresh",other);
 await screen.findByText("同步模型");
});
test("update checks use no gateway or credentials",async()=>{
 const u=userEvent.setup();
 vi.mocked(api.updates).mockResolvedValue({version:"0.2.5",latest:"0.3.0"});
 vi.mocked(api.installUpdate).mockRejectedValueOnce("签名不匹配");
 render(<App/>);await screen.findByText("已检测到");
 await u.click(screen.getByRole("button",{name:"设置 API URL 和自动更新"}));
 await u.click(screen.getByText("检查更新"));
 await screen.findByText("可更新至 v0.3.0");
 expect(api.installUpdate).not.toHaveBeenCalled();
 await u.click(screen.getByText("安装并重启"));
 await screen.findByText("签名不匹配");
 expect(api.installUpdate).toHaveBeenCalledWith("0.3.0");
 expect(api.apply).not.toHaveBeenCalled();
});
