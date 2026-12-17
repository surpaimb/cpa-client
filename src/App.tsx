import { useEffect, useState, useRef } from "react";
import * as api from "./api";
import type { Status, Summary } from "./types";
import "./styles.css";

const defaultURL="https://cpa.aishui.ren/v1";
const shapes = {
  settings: "M3 6h6m4 0h8M3 18h12m4 0h2M3 12h2m4 0h12M13 6a2 2 0 1 1-4 0 2 2 0 1 1 4 0M9 12a2 2 0 1 1-4 0 2 2 0 1 1 4 0M19 18a2 2 0 1 1-4 0 2 2 0 1 1 4 0",
  refresh: "M20 11a8 8 0 1 0-1.5 5M20 4v7h-7",
  history: "M3 11a9 9 0 1 1 2 7M3 5v6h6m3-4v5l3 2",
  key: "M14 13a5 5 0 1 0-3-3l-8 8v3h4v-3h3l4-5Zm3-6h.1",
  check: "m5 12 5 5 9-10",
  box: "m7 8 4 4-4 4m6 0h4M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2",
  close: "M6 6l12 12M18 6 6 18",
  lock: "M7 10V7a5 5 0 0 1 10 0v3M5 10h14v11H5zM12 14v3",
  external: "M14 4h6v6m0-6L10 14M9 5H5a1 1 0 0 0-1 1v13a1 1 0 0 0 1 1h13a1 1 0 0 0 1-1v-4",
  arrow: "m9 6 6 6-6 6",
  shield: "m12 2 8 3v6q0 7-8 11-8-4-8-11V5zM8 12l3 3 5-6",
};
function Icon({name}:{name:keyof typeof shapes}){
  return <svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><path d={shapes[name]}/></svg>
}
const msg = (e: unknown) => typeof e==="string" ? e : "无法完成操作，请重试";
const time = (secs:number)=>new Date(secs*1000).toLocaleTimeString("zh-CN",{hour:"2-digit",minute:"2-digit",hour12:false});
const notice=(s:Summary)=>s.pending?"部分模型暂时不可用，将在下次同步确认。":s.changed?"配置已更新，请完全退出并重启 Codex，打开新会话。":"模型目录已是最新。";

export default function App(){
  const [status,setStatus]=useState<Status>();
  const [key,setKey]=useState("");
  const [selected,setSelected]=useState(false);
  const [verified,setVerified]=useState<Summary>();
  const [action,setAction]=useState("");
  const [message,setMessage]=useState("");
  const [error,setError]=useState("");
  const [panel,setPanel]=useState<"models"|"restore"|"settings"|null>(null);
  const [base,setBase]=useState(defaultURL);
  const [draft,setDraft]=useState("");
  const [invalid,setInvalid]=useState("");
  const [automatic,setAutomatic]=useState(()=>localStorage.getItem("cpa.autoUpdate")!=="off");
  const [updateNote,setUpdateNote]=useState("");
  const [checking,setChecking]=useState(false);
  const [offered,setOffered]=useState<string|null>(null);
  const changedURL=base!==(status?.summary?.api_url??defaultURL);
  const updating=action==="install";
  const dialog=useRef<HTMLDialogElement>(null);
  const configured=!!status?.configured;
  const busy=!!action;
  const token=key.trim();
  const info=token ? verified : changedURL ? null : status?.summary;
  const idle=useRef(false);
  idle.current=!!status&&!busy&&!key&&!panel&&!changedURL&&automatic;
  const requesting=useRef(false);
  async function checkUpdate(manual:boolean){
    if(requesting.current||(!manual&&!idle.current))return;
    requesting.current=true;
    setChecking(true);
    try{
      const {latest,version}=await api.updates();
      setOffered(latest??null);
      if(!latest){setUpdateNote("已是最新版本 v"+version);return}
      setUpdateNote("可更新至 v"+latest);
      if(manual ? (offered!==latest||!canInstall.current) : !idle.current)return;
      setPanel(null);setAction("install");setMessage("正在安装 v"+latest+"，完成后自动重启…");
      try{await api.installUpdate(latest)}
      catch(e){setAction("");setMessage("");setError(msg(e));setUpdateNote(msg(e))}
    }catch(e){setOffered(null);setUpdateNote(msg(e))}
    finally{requesting.current=false;setChecking(false)}
  }
  const canInstall=useRef(false);
  canInstall.current=panel==="settings"&&!busy&&!key&&!changedURL&&draft===base;
  useEffect(()=>{
    if(!automatic)return;
    let next=Date.now()+15000;
    const timer=setInterval(()=>{
      if(Date.now()<next||!idle.current||requesting.current)return;
      next=Date.now()+6*3600000;
      void checkUpdate(false);
    },15000);
    return ()=>clearInterval(timer);
  },[automatic]);
  async function saveURL(){
    try{
      const next=await api.normalizeURL(draft);
      if(next!==base){
        edit("");setVerified(undefined);setBase(next);setError("");
        setMessage(next!==(status?.summary?.api_url??defaultURL)?"请重新输入此地址的 Key，配置后生效。":"");
      }
      setPanel(null);
    }catch(e){setInvalid(msg(e))}
  }

  useEffect(()=>{
    let live=true;
    let initialized=false;
    const initialize=()=>{
      if(initialized)return;
      api.status().then(s=>{
        if(!live||initialized)return;
        initialized=true;
        setBase(s.summary?.api_url??defaultURL);setStatus(s);setSelected(s.detected||s.configured);setError(s.warning??"");
      }).catch(e=>{if(live&&!initialized)setError(msg(e))});
    };
    initialize();
    const stop=api.watch(s=>{
      if(!live)return;
      if(!initialized){initialized=true;setBase(s.api_url??defaultURL);setSelected(true)}
      setStatus(prev=>({detected:prev?.detected??true,configured:true,summary:s,warning:null}));
      setMessage(notice(s));setError("");
    },e=>{if(live)setError(e)},initialize);
    return ()=>{live=false;stop()};
  },[]);
  useEffect(()=>{
    if(!token)return;
    let live=true;
    const timer=setTimeout(()=>api.verify(token,base).then(s=>{if(live)setVerified(s)}).catch(e=>{if(live)setError(msg(e))}),450);
    return ()=>{live=false;clearTimeout(timer)};
  },[token,base]);
  useEffect(()=>{if(panel)dialog.current?.showModal();else dialog.current?.close()},[panel]);
  const loaded=!!status;
  useEffect(()=>{
    // A native window alone does not guarantee that the WebView loaded and IPC works.
    if(loaded)void api.windowReady().catch(e=>setError(msg(e)));
  },[loaded]);
  async function recheck(){
    if(busy)return;
    setAction("detect");setMessage("");
    try{
      const detected=await api.detectCodex();
      setStatus(prev=>prev?{...prev,detected}:prev);
      if(detected)setSelected(true);
      else setMessage("未检测到 Codex，安装后请重新检测。");
    }catch(e){setError(msg(e))}finally{setAction("")}
  }
  function edit(s:string){
    if(s.trim()!==token){setVerified(undefined);setError("");setMessage("")}
    setKey(s);
  }
  async function run(kind:"apply"|"sync"|"restore"){
    if(busy || !status)return;
    setPanel(null);setAction(kind);setError("");setMessage("");
    try{
      if(kind==="restore"){
        await api.restore();setBase(defaultURL);
        setStatus({...status,configured:false,summary:null,warning:null});edit("");
        setMessage("已恢复原配置，请重新启动 Codex。");
      }else{
        const s=kind==="apply"?await api.apply(token,base):await api.sync();
        setStatus({...status,configured:true,summary:s,warning:null});edit("");setMessage(notice(s));
      }
    }catch(e){setError(msg(e))}finally{setAction("")}
  }
  const ready=!!token&&!!verified&&selected&&!!status;
  const current=configured&&!token&&!changedURL;
  return <main>
    <header>
      <div className="mark" aria-hidden="true"><svg width="29" height="29" viewBox="0 0 32 32" fill="none" stroke="white" strokeWidth="3.4" strokeLinejoin="round" strokeLinecap="round"><path d="m25 9-9-5L5 10v12l11 6 9-5"/><path d="m24 15-8-4-5 3v5l5 3 8-4" opacity=".65"/></svg></div>
      <div><strong>CPA</strong><small>Windows 客户端</small></div>
      <span className={"badge"+(current&&!error?" good":"")}><i/>{current?(error?"需检查":"已配置"):"未应用"}</span>
    </header>
    <form onSubmit={e=>{e.preventDefault();if(ready)void run("apply")}}>
      <div className="key-label"><label htmlFor="api-key">API Key</label>
        <button type="button" className="endpoint" title={base+" · 设置"} aria-label="设置 API URL 和自动更新"
          disabled={busy||!status} onClick={()=>{setDraft(base);setInvalid("");setPanel("settings")}}>
          <span>{base.replace(/^https:\/\//,"")}</span><Icon name="settings"/>
        </button>
      </div>
      <div className="input"><Icon name="key"/>
        <input id="api-key" type="password" maxLength={2048} autoComplete="off" spellCheck={false}
          value={key} onChange={e=>edit(e.target.value)} placeholder={configured&&!changedURL?"已加密保存，粘贴新 Key 可更换":"粘贴您的 CPA Key"} disabled={busy||!status}/>
        {key?<button type="button" aria-label="清空输入" title="清空输入" onClick={()=>edit("")} disabled={busy}><Icon name="close"/></button>:<Icon name="lock"/>}
      </div>
      <div className="hint" aria-live="polite">{token?(verified?"已连接 CPA":error?"验证未通过":"正在验证…"):"仅保存在此 Windows 账户下"}</div>
      <div className="tools-head">
        <h2>选择工具</h2>
        {status?.detected===false&&<>
          <button type="button" title="打开 OpenAI 官方安装指南" onClick={()=>void api.openGuide().catch(e=>setError(msg(e)))}><Icon name="external"/>安装 Codex</button>
          <button type="button" title="重新检测 Codex" aria-label="重新检测 Codex" disabled={busy} onClick={recheck}><Icon name="refresh"/></button>
        </>}
      </div>
      <label className={"tool"+(selected?" selected":"")}>
        <span className="tool-icon"><Icon name="box"/></span>
        <span><b>Codex</b><small>桌面端 / CLI</small></span>
        <em>{status?(status.detected?"已检测到":"未检测到，可预配置"):"检测中"}</em>
        <input type="checkbox" checked={selected} disabled={busy} onChange={e=>setSelected(e.target.checked)} aria-label="Codex"/>
      </label>
      <button type="button" className="catalog" disabled={!info} onClick={()=>setPanel("models")}>
        <span>{info?info.model:"默认模型"}</span><span>{info?info.models.length+" 个可选模型":"自动匹配"}<Icon name="arrow"/></span>
      </button>
      {current?<button className="primary" type="button" disabled={busy||!selected} onClick={()=>run("sync")}><Icon name="refresh"/>{action==="sync"?"正在同步…":"同步模型"}</button>:
        <button className="primary" type="submit" disabled={!ready||busy}><Icon name="check"/>{action==="apply"?"正在配置…":configured?"更换 Key 并配置":"一键配置"}</button>}
    </form>
    <div role="status" className={error?"message error":"message"}>{updating?message:error||message||(configured?"关闭窗口后留在托盘，每 30 分钟同步一次。":"配置前自动备份，可随时恢复。")}</div>
    <footer>
      <span><Icon name="shield"/>{status?.summary?"上次同步 "+time(status.summary.updated):"CPA"}</span>
      <button disabled={!configured||busy} onClick={()=>setPanel("restore")}><Icon name="history"/>恢复原配置</button>
    </footer>
    <dialog ref={dialog} onCancel={()=>setPanel(null)} aria-label={panel==="settings"?"设置":panel==="models"?"模型目录":"恢复配置确认"}>
      <div className="dialog-head"><b>{panel==="settings"?"设置":panel==="models"?"Codex 模型":"恢复原配置？"}</b><button title="关闭" aria-label="关闭" onClick={()=>setPanel(null)}><Icon name="close"/></button></div>
      {panel==="settings"?<div className="preferences">
        <form onSubmit={e=>{e.preventDefault();void saveURL()}}>
          <div className="pref-row"><label htmlFor="base-url">API URL</label>
            <button type="button" onClick={()=>{setDraft(defaultURL);setInvalid("")}}>恢复默认</button></div>
          <input id="base-url" autoComplete="off" spellCheck={false} value={draft} maxLength={1024}
            onChange={e=>{setDraft(e.target.value);setInvalid("")}}/>
          <small className={invalid?"error":""} role="status">{invalid||"更换地址需重新输入 Key，一键配置后生效。"}</small>
          <div className="choices"><button className="confirm" disabled={!draft.trim()}>确定</button></div>
        </form>
        <div className="pref-row">
          <label><input type="checkbox" checked={automatic} onChange={e=>{
            const value=e.target.checked;
            localStorage.setItem("cpa.autoUpdate",value?"on":"off");setAutomatic(value)
          }}/> 自动安装更新</label>
          <button type="button" disabled={checking||busy||draft!==base||!!(offered&&(key||changedURL))} onClick={()=>void checkUpdate(true)}>
            <Icon name="refresh"/>{checking?"检查中…":offered?"安装并重启":"检查更新"}</button>
        </div>
        <small role="status">{updateNote||"启动后及每 6 小时检查，空闲时更新并重启。"}</small>
      </div>:panel==="models"?<>
        <small>共同步 {info?.total} 条记录，以下模型可在 Codex 中选择。</small>
        <ul>{info?.models.map(id=><li key={id}>{id}{id===info.model&&<em>默认</em>}</li>)}</ul>
      </>:<>
        <p>还原接入 CPA 前的 Codex 配置，并移除此客户端保存的 Key 和模型目录。其他设置会保留。</p>
        <div className="choices"><button onClick={()=>setPanel(null)}>取消</button><button className="confirm" onClick={()=>run("restore")}>确认恢复</button></div>
      </>}
    </dialog>
  </main>
}
