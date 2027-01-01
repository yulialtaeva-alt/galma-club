import{SessionCoordinator}from "../auth/session-coordinator.js";
import{initRouter}from "./router.js";
import{OverlayManager}from "./overlay-manager.js";

const sessions=new SessionCoordinator();
window.galmaNext=Object.freeze({sessions,overlays:OverlayManager});
initRouter();

const status=document.querySelector("#session-status");
const dialog=document.querySelector("#auth-dialog");
const message=document.querySelector("#auth-message");
const authForm=document.querySelector("#login-form");
const nickname=document.querySelector("#auth-nickname");
const displayName=document.querySelector("#auth-display-name");
const password=document.querySelector("#auth-password");
const submit=document.querySelector("#auth-submit");
const registerTab=document.querySelector("#auth-register-tab");
const loginTab=document.querySelector("#auth-login-tab");
const registrationExtra=document.querySelector("#registration-extra");
const nicknameLabel=document.querySelector("#nickname-label");
const hint=document.querySelector("#auth-hint");
let authMode="reg",authBusy=false;

function setAuthMode(mode){
 authMode=mode;
 const registering=mode==="reg";
 registerTab.classList.toggle("is-active",registering);
 loginTab.classList.toggle("is-active",!registering);
 registerTab.setAttribute("aria-selected",String(registering));
 loginTab.setAttribute("aria-selected",String(!registering));
 registrationExtra.hidden=!registering;
 displayName.required=false;
 nicknameLabel.textContent=registering?"Какой ваш ник войдёт в историю клуба?":"Ваш ник";
 nickname.placeholder=registering?"Ваш никнейм":"Ваш ник";
 password.autocomplete=registering?"new-password":"current-password";
 hint.hidden=!registering;
 submit.textContent=registering?"Стать своим":"Войти в клуб";
 message.textContent="";
}
function setBusy(value,label){
 authBusy=value;submit.disabled=value;
 document.querySelector("#guest-login").disabled=value;
 submit.textContent=value?label:(authMode==="reg"?"Стать своим":"Войти в клуб");
}
function showError(error,stage){
 message.textContent=error?.userMessage||friendlyMessage(error,stage);
 console.error("Galma Next auth:",stage,error);
}
function friendlyMessage(error,stage){
 const detail=String(error?.message||"").toLowerCase();
 if(detail.startsWith("galma_timeout:"))return "Сервер не завершил операцию вовремя. Проверьте связь и попробуйте ещё раз.";
 if(detail.includes("anonymous")||detail.includes("disabled"))return "Гостевой доступ сейчас не включён на сервере клуба. Сообщи об этом администратору.";
 if(/invalid login credentials|invalid_credentials|invalid password/.test(detail))return "Неверный ник или пароль.";
 if(/already registered|user already exists/.test(detail))return "Этот аккаунт уже создан. Переключитесь на «Вход».";
 if(/duplicate key|unique constraint/.test(detail)||error?.code==="23505")return "Такой ник уже занят. Выберите другое имя.";
 if(/password.*(weak|short|least)|at least 6 characters/.test(detail))return "Пароль слишком короткий. Нужно не менее 6 символов.";
 if(/row-level security|permission denied|not allowed/.test(detail))return "Сервер отклонил сохранение профиля. Проверьте настройки доступа.";
 if(/fetch failed|failed to fetch|network|load failed|timeout/.test(detail))return "Не удалось связаться с сервером клуба. Проверьте интернет и попробуйте ещё раз.";
 return "Не удалось выполнить "+stage+". "+(error?.message||"Попробуйте ещё раз.");
}
document.querySelector("#auth-open").addEventListener("click",()=>{setAuthMode("log");OverlayManager.open(dialog)});
dialog.addEventListener("close",()=>OverlayManager.sync());
registerTab.addEventListener("click",()=>setAuthMode("reg"));
loginTab.addEventListener("click",()=>setAuthMode("log"));
authForm.addEventListener("submit",async event=>{
 event.preventDefault();if(authBusy)return;
 const nick=nickname.value.trim(),pass=password.value,name=displayName.value.trim();
 if(!nick){message.textContent="Введите ваш ник.";nickname.focus();return;}
 if(!pass){message.textContent="Введите пароль.";password.focus();return;}
 if(authMode==="reg"&&pass.length<6){message.textContent="Для регистрации пароль должен содержать не менее 6 символов.";password.focus();return;}
 if(authMode==="reg"&&nick.length>12){message.textContent="Ник должен содержать не более 12 символов.";nickname.focus();return;}
 setBusy(true,authMode==="reg"?"Создаём аккаунт…":"Входим…");
 try{
  if(authMode==="reg")await sessions.signUp(nick,name,pass);
  else await sessions.signIn(nick,pass);
  message.textContent="Вход выполнен.";
  OverlayManager.close(dialog);
 }catch(error){showError(error,authMode==="reg"?"регистрацию":"вход");}
 finally{setBusy(false);}
});
document.querySelector("#guest-login").addEventListener("click",async()=>{
 if(authBusy)return;
 setBusy(true,"Открываем гостевой доступ…");
 try{await sessions.signInAsGuest();message.textContent="Гостевой вход выполнен.";OverlayManager.close(dialog);}
 catch(error){showError(error,"гостевой вход");}
 finally{setBusy(false);}
});
sessions.addEventListener("ready",event=>{status.textContent=event.detail.session?(event.detail.session.user?.is_anonymous?"Гостевая сессия восстановлена":"Сессия восстановлена"):"Подключение не выполнено";});
sessions.addEventListener("sessionchange",event=>{const session=event.detail.session;status.textContent=session?(session.user?.is_anonymous?"Вы вошли инкогнито":"Вы вошли в клуб"):"Вы вышли из клуба";});
setAuthMode("reg");
sessions.initialize().catch(error=>{status.textContent="Сервис входа временно недоступен";console.error("Galma Next auth initialization failed",error)});