import {expect,test,vi} from "vitest";
import {invoke} from "@tauri-apps/api/core";
import {verify,sync,apply} from "./api";
vi.mock("@tauri-apps/api/core",()=>({invoke:vi.fn()}));
test("explicit API address only with a newly entered key, no paths or URL on sync",async()=>{
 const apiUrl="https://gateway.example/v1";
 await verify("fixture",apiUrl);await apply("fixture",apiUrl);await sync();
 expect(vi.mocked(invoke).mock.calls).toEqual([["verify",{key:"fixture",apiUrl}],["apply",{key:"fixture",apiUrl}],["sync_models"]]);
});
