export const SUPABASE_CONFIG=Object.freeze({url:"https://xglxikkyjmbtyctybvfq.supabase.co",publishableKey:"sb_publishable_v4G7FdiuHr987h6dEBPyNA_tiUNwSpj",proxyBase:"https://galma-api.vercel.app/api/proxy"});
window.galmaAuthDiagnostics={last:null,lastHttpError:null};
export async function proxiedSupabaseFetch(input,init={}){
 const origin=new URL(SUPABASE_CONFIG.url).origin;let target=input;
 if(typeof Request!=="undefined"&&input instanceof Request){const u=new URL(input.url);if(u.origin===origin)target=new Request(SUPABASE_CONFIG.proxyBase+u.pathname+u.search,input)}
 else{const u=new URL(String(input),location.href);if(u.origin===origin)target=SUPABASE_CONFIG.proxyBase+u.pathname+u.search}
 const started=Date.now(),url=typeof target==="string"?target:target.url;
 try{const response=await fetch(target,init);if(response.status>=400){let body="";try{body=(await response.clone().text()).slice(0,1800)}catch{}const u=new URL(url,location.href);window.galmaAuthDiagnostics.lastHttpError={method:String(init.method||(target instanceof Request?target.method:"GET")).toUpperCase(),path:u.pathname+u.search,status:response.status,durationMs:Date.now()-started,body}}
 if(/\/auth\/v1\/token(?:[?]|$)/.test(url))window.galmaAuthDiagnostics.last={outcome:"response",status:response.status,durationMs:Date.now()-started};return response}
 catch(error){window.galmaAuthDiagnostics.last={outcome:"network_error",errorName:String(error?.name||"Error"),durationMs:Date.now()-started};throw error}
}