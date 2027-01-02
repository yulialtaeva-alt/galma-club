import{SessionCoordinator}from "../auth/session-coordinator.js";
import{BackgroundManager}from "./background-manager.js";
import{initRouter}from "./router.js";
import{HallManager}from "./hall-manager.js";
async function mountComponent(id,path){
 const target=document.getElementById(id);
 if(!target)throw new Error("Galma component mount is missing: "+id);
 const response=await fetch(new URL(path,import.meta.url),{cache:"no-cache"});
 if(!response.ok)throw new Error("Cannot load Galma component "+path+" (HTTP "+response.status+")");
 target.innerHTML=await response.text();
}
await Promise.all([
 mountComponent("auth-background-mount","../../components/auth-background.html"),
 mountComponent("hall-background-mount","../../components/hall-background.html"),
 mountComponent("auth-mount","../../components/auth.html"),
 mountComponent("header-mount","../../components/header.html")
]);
BackgroundManager.showAuth();
const sessions=new SessionCoordinator();const hall=new HallManager(sessions);window.galmaNext=Object.freeze({sessions,hall});
const $=id=>document.getElementById(id),message=$("auth-message"),submit=$("btnAuthGo"),guestAccept=$("guest-accept");
let mode="reg",busy=false;
function clearError(){message.hidden=true;message.textContent="";if(window.galmaAuthDiagnostics)window.galmaAuthDiagnostics.lastHttpError=null}
function setMode(next){mode=next;const reg=mode==="reg";$("authTabReg").classList.toggle("active",reg);$("authTabLog").classList.toggle("active",!reg);$("authNickLabel").textContent=reg?"Какой ваш ник войдёт в историю клуба?":"Ваш ник";$("regExtra").hidden=!reg;$("authPassHint").hidden=!reg;$("inPass").autocomplete=reg?"new-password":"current-password";submit.textContent=reg?"Стать своим":"Войти в клуб";clearError()}
function setBusy(value,label){busy=value;submit.disabled=value;$("guest-open").disabled=value;guestAccept.disabled=value;submit.textContent=value?label:(mode==="reg"?"Стать своим":"Войти в клуб")}
function diagnostics(error,stage){const d=window.galmaAuthDiagnostics||{},h=d.lastHttpError,lines=["Этап: "+stage];if(error?.code)lines.push("Код: "+error.code);if(error?.status||error?.statusCode)lines.push("HTTP: "+(error.status||error.statusCode));if(error?.message)lines.push("Сообщение: "+error.message);if(error?.details)lines.push("Детали: "+error.details);if(error?.hint)lines.push("Подсказка: "+error.hint);if(h){lines.push("Последний HTTP-ответ: "+h.method+" "+h.path+" · "+h.status+" · "+h.durationMs+" мс");if(h.body)lines.push("Ответ сервера: "+h.body)}else if(d.last?.outcome==="network_error")lines.push("Сеть: "+d.last.outcome+" · "+(d.last.errorName||"ошибка")+" · "+d.last.durationMs+" мс");return lines.join("\n")}
function showError(error,stage){message.textContent="Не удалось выполнить "+stage+".\n"+diagnostics(error,stage);message.hidden=false;console.error("Galma Next auth failure",stage,error,window.galmaAuthDiagnostics)}
function dismissSessionSplash(){const splash=$("session-loading");if(!splash||splash.hidden)return;const bar=$("session-loading-bar");if(bar)bar.style.width="100%";splash.classList.add("is-leaving");setTimeout(()=>{splash.hidden=true;splash.classList.remove("is-leaving")},360)}
function entered(result,guest=false){BackgroundManager.showClub();dismissSessionSplash();$("auth-screen").hidden=true;$("club-shell").hidden=false;$("session-status").textContent=guest?"Вы вошли инкогнито":"Вы вошли в клуб";const session=result?.session||result?.data?.session;if(session)console.info("Galma Next session established",{userId:session.user?.id,isAnonymous:session.user?.is_anonymous});void hall.syncRoute()}
initRouter(route=>{if(route==="hall")void hall.activate();else hall.deactivate()});
$("authTabReg").addEventListener("click",()=>setMode("reg"));$("authTabLog").addEventListener("click",()=>setMode("log"));
$("authPassToggle").addEventListener("click",()=>{const input=$("inPass"),visible=input.type==="password";input.type=visible?"text":"password";$("authPassToggle").innerHTML=visible?"🙈":'<img src="../galma_eye.webp" alt="">';$("authPassToggle").setAttribute("aria-label",visible?"Скрыть пароль":"Показать пароль")});
submit.addEventListener("click",async()=>{if(busy)return;const nick=$("inNick").value.trim(),pass=$("inPass").value,name=$("inName").value.trim();if(!nick){message.textContent="Введите ваш ник.";message.hidden=false;return}if(!pass){message.textContent="Введите пароль.";message.hidden=false;return}if(mode==="reg"&&pass.length<6){message.textContent="Для регистрации пароль должен содержать не менее 6 символов.";message.hidden=false;return}if(mode==="reg"&&["ари","ari","морти","morty"].includes(nick.toLocaleLowerCase("ru-RU"))){message.textContent="Ники Ари и Морти принадлежат администрации клуба и недоступны для регистрации.";message.hidden=false;return}clearError();setBusy(true,mode==="reg"?"Создаём аккаунт…":"Входим…");try{const result=mode==="reg"?await sessions.signUp(nick,name,pass):await sessions.signIn(nick,pass);if(mode==="reg"&&!result.session){message.textContent="Аккаунт и профиль созданы, но Supabase не выдал сессию. Если включено подтверждение email, подтвердите адрес и затем войдите.";message.hidden=false;return}entered(result)}catch(error){showError(error,mode==="reg"?"регистрация":"вход")}finally{setBusy(false)}});
$("guest-open").addEventListener("click",()=>{$("mGuestRules").hidden=false});
$("guest-register").addEventListener("click",()=>{$("mGuestRules").hidden=true;setMode("reg")});
guestAccept.addEventListener("click",async()=>{if(busy)return;clearError();setBusy(true,"Открываем гостевой доступ…");try{const result=await sessions.signInAsGuest();$("mGuestRules").hidden=true;entered(result,true)}catch(error){$("mGuestRules").hidden=true;showError(error,"гостевой вход")}finally{setBusy(false)}});
setMode("reg");setBusy(true,"Проверяем сессию…");(async()=>{try{const session=await sessions.restoreSession();if(session)entered({session},session.user?.is_anonymous===true);else{$("auth-screen").hidden=false;dismissSessionSplash()}}catch(error){$("auth-screen").hidden=false;dismissSessionSplash();showError(error,"восстановление сохранённой сессии")}finally{setBusy(false)}})();
