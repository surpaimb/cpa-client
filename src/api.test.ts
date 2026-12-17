import {expect,test,vi} from "vitest";
import {invoke} from "@tauri-apps/api/core";
import {verify,sync,apply} from "./api";
vi.mock("@tauri-apps/api/core",()=>({invoke:vi.fn()}));
test("limited IPC arguments, no target URL or arbitrary file paths",async()=>{
 await verify("fixture");await apply("fixture");await sync();
 expect(vi.mocked(invoke).mock.calls).toEqual([["verify",{key:"fixture"}],["apply",{key:"fixture"}],["sync_models"]]);
});
