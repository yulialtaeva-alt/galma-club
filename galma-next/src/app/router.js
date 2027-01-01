const pages={
  hall:["Главный зал","Игровой зал будет подключён отдельным этапом. Здесь сохраняется место для привычной ленты игровых столов."],
  observatory:["Обсерватория","Разбор позиций и записи партий будут перенесены отдельным этапом."],
  lounge:["Клубная гостиная","Общий чат и беседы будут подключены отдельным этапом."],
  tournaments:["Турниры","Клубные состязания будут перенесены отдельным этапом."],
  championships:["Чемпионаты","Раздел доступен после отдельного подключения."],
  history:["История клуба","Люди, события и достижения будут перенесены отдельным этапом."],
  rating:["Топ-20","Рейтинг участников будет перенесён отдельным этапом."],
  rules:["Правила клуба","Форматы и регламент будут перенесены отдельным этапом."],
  support:["Поддержка клуба","Вопросы и помощь будут подключены отдельным этапом."],
  headquarters:["Штаб клуба","Административный раздел."]
};

export function initRouter(){
  const drawer=document.querySelector("#sideMenu");
  const backdrop=document.querySelector("#drawer-backdrop");
  const openButton=document.querySelector("#menu-open");
  const closeButton=document.querySelector("#menu-close");
  const view=document.querySelector("#section-view");
  if(!drawer||!backdrop||!openButton||!closeButton||!view)return;

  let returnFocus=null;
  function setMenuOpen(open){
    drawer.hidden=!open;
    backdrop.hidden=!open;
    drawer.setAttribute("aria-hidden",String(!open));
    openButton.setAttribute("aria-expanded",String(open));
    document.body.classList.toggle("nav-open",open);
    if(open){
      returnFocus=document.activeElement;
      closeButton.focus();
    }else if(returnFocus instanceof HTMLElement){
      returnFocus.focus();
    }
  }

  function render(){
    const requested=location.hash.slice(1)||"hall";
    const key=Object.hasOwn(pages,requested)?requested:"hall";
    const [title,description]=pages[key];
    drawer.querySelectorAll("[data-route]").forEach(link=>{
      const active=link.dataset.route===key;
      link.classList.toggle("active",active);
      if(active)link.setAttribute("aria-current","page");
      else link.removeAttribute("aria-current");
    });
    const box=document.createElement("div");
    box.className="hall-placeholder";
    const eyebrow=document.createElement("span");
    eyebrow.className="eyebrow";
    eyebrow.textContent=key==="hall"?"ГЛАВНЫЙ ЗАЛ":"РАЗДЕЛ КЛУБА";
    const heading=document.createElement("h1");
    heading.textContent=title;
    const paragraph=document.createElement("p");
    paragraph.textContent=description;
    box.append(eyebrow,heading,paragraph);
    if(key!=="hall"){
      const badge=document.createElement("span");
      badge.className="status-pill";
      badge.textContent="Перенос раздела";
      box.append(badge);
    }
    view.replaceChildren(box);
  }

  openButton.addEventListener("click",()=>setMenuOpen(true));
  closeButton.addEventListener("click",()=>setMenuOpen(false));
  backdrop.addEventListener("click",()=>setMenuOpen(false));
  drawer.addEventListener("click",event=>{
    const link=event.target.closest("[data-route]");
    if(!link)return;
    event.preventDefault();
    const destination=link.getAttribute("href");
    setMenuOpen(false);
    if(destination===location.hash)render();
    else location.hash=destination;
  });
  document.addEventListener("keydown",event=>{
    if(drawer.hidden)return;
    if(event.key==="Escape"){
      event.preventDefault();
      setMenuOpen(false);
      return;
    }
    if(event.key!=="Tab")return;
    const focusable=[...drawer.querySelectorAll('a[href]:not([hidden]),button:not([disabled]):not([hidden])')];
    if(!focusable.length)return;
    const first=focusable[0],last=focusable[focusable.length-1];
    if(event.shiftKey&&document.activeElement===first){
      event.preventDefault();
      last.focus();
    }else if(!event.shiftKey&&document.activeElement===last){
      event.preventDefault();
      first.focus();
    }
  });
  window.addEventListener("hashchange",render);
  render();
}
