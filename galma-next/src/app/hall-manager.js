import{HallStore}from"./hall-store.js";
import{RealtimeManager}from"./realtime-manager.js";
import{OverlayManager}from"./overlay-manager.js";

const TABLE_COLUMNS="id,owner_id,title,mode,status,player1_id,player2_id,spectators,settings,revision,created_at,updated_at";
const $=selector=>document.querySelector(selector);
const escapeHtml=value=>String(value??"").replace(/[&<>"']/g,char=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[char]));
const modeLabel=mode=>({m3x3:"3×3",m3x4:"3×4",tri:"Треугольник"}[mode]||mode||"Партия");

export class HallManager{
  #sessions;
  #store=new HallStore();
  #realtime=null;
  #overlay=OverlayManager;
  #active=false;
  #refreshTimer=null;
  #presenceTimer=null;
  #loading=false;
  #busy=false;
  #user=null;
  #selectedTable=null;
  #activeTableId=null;
  #profileLoads=new Set();
  #ratingLoads=new Set();
  #pendingRealtimeEvents=[];

  constructor(sessions){
    this.#sessions=sessions;
    this.#store.addEventListener("change",()=>this.#render());
    document.addEventListener("visibilitychange",()=>{
      if(this.#active&&!document.hidden){void this.#touchPresence();void this.refresh("visibility")}
    });
    window.addEventListener("hashchange",()=>this.syncRoute());
    this.#bind();
  }

  get store(){return this.#store}
  async syncRoute(){if((location.hash.slice(1)||"hall")==="hall")await this.activate();else this.deactivate()}

  async activate(){
    if(this.#active)return;
    const client=this.#sessions.client,session=this.#sessions.session;
    if(!client||!session?.user?.id)return;
    this.#active=true;this.#user=session.user;void this.#loadHeaderProfile();
    if(this.#activeTableId){const seated=this.#store.tables.find(row=>String(row.id)===this.#activeTableId);if(seated)this.#openTable(seated,"Вы вернулись к своему столу.")}
    this.#realtime=new RealtimeManager(client);
    this.#realtime.subscribeTables((event,payload)=>{
      this.#pendingRealtimeEvents.push({event,payload});
      this.#store.applyRealtime(event,payload);
      const row=event==="DELETE"?payload.old:payload.new;
      if(row)this.#hydrate([row.player1_id,row.player2_id,...(row.spectators||[])]);
    });
    await this.#touchPresence();
    await this.refresh("enter");
    if(!this.#active)return;
    this.#refreshTimer=setInterval(()=>{if(this.#active&&!document.hidden)void this.refresh("safety")},28000);
    this.#presenceTimer=setInterval(()=>{if(this.#active&&!document.hidden){void this.#touchPresence();void this.#loadOnlineRoster()}},60000);
  }

  deactivate(){
    if(!this.#active)return;
    this.#active=false;
    if(this.#refreshTimer)clearInterval(this.#refreshTimer);
    if(this.#presenceTimer)clearInterval(this.#presenceTimer);
    this.#refreshTimer=null;this.#presenceTimer=null;
    this.#realtime?.unsubscribe();this.#realtime=null;
  }

  async refresh(reason="manual"){
    if(!this.#active||this.#loading||document.hidden)return;
    this.#loading=true;
    const eventCursor=this.#pendingRealtimeEvents.length;
    try{
      const{data,error}=await this.#sessions.client.from("galma_tables")
        .select(TABLE_COLUMNS).neq("status","closed").order("created_at",{ascending:false});
      if(error)throw error;
      const arrivedDuringRead=this.#pendingRealtimeEvents.slice(eventCursor);
      this.#store.replaceTables(data||[]);
      arrivedDuringRead.forEach(({event,payload})=>this.#store.applyRealtime(event,payload));
      this.#pendingRealtimeEvents.splice(0,eventCursor+arrivedDuringRead.length);
      if(reason!=="safety")await this.#loadOnlineRoster();
      await this.#hydrate(this.#store.tables.flatMap(row=>[row.player1_id,row.player2_id,...(row.spectators||[])]));
      if(!this.#activeTableId){const uid=String(this.#user?.id||"");const seated=this.#store.tables.find(row=>String(row.player1_id||"")===uid||String(row.player2_id||"")===uid);if(seated)this.#openTable(seated,"Сервер восстановил вашу посадку за столом.")}
      const status=$("#hall-status");if(status)status.textContent="Зал обновлён";
      console.info("Galma Next hall sync",{reason,tables:(data||[]).length,players:this.#store.players.length});
    }catch(error){
      console.warn("Galma Next hall refresh failed:",error);
      const status=$("#hall-status");if(status)status.textContent="Связь с залом временно недоступна";
    }finally{this.#loading=false}
  }


  async #loadHeaderProfile(){
    const uid=String(this.#user?.id||"");if(!uid)return;
    try{
      const[profileResult,ratingResult]=await Promise.all([
        this.#sessions.client.from("profiles").select("nickname,display_name,avatar_value").eq("id",uid).maybeSingle(),
        this.#sessions.client.from("ratings").select("rating").eq("player_id",uid).eq("mode","total").maybeSingle()
      ]);
      if(profileResult.error)throw profileResult.error;
      if(ratingResult.error)throw ratingResult.error;
      const profile=profileResult.data||{},nick=profile.nickname||profile.display_name||(this.#user?.is_anonymous?"Гость":"Участник");
      const nickNode=$("#header-profile-nick"),ratingNode=$("#header-profile-rating"),avatarNode=$("#header-profile-avatar");
      if(nickNode)nickNode.textContent=nick;
      if(ratingNode)ratingNode.textContent=String(Number(ratingResult.data?.rating)||50);
      if(avatarNode){
        avatarNode.replaceChildren();
        if(profile.avatar_value){const img=document.createElement("img");img.src="../"+profile.avatar_value;img.alt="";avatarNode.append(img)}
        else avatarNode.textContent=nick.slice(0,1).toLocaleUpperCase("ru-RU");
      }
      const status=$("#session-status");if(status)status.textContent=this.#user?.is_anonymous?"Гость":"В клубе";
    }catch(error){console.warn("Galma header profile unavailable:",error)}
  }

  async #touchPresence(){
    if(this.#user?.is_anonymous)return;
    try{const{error}=await this.#sessions.client.rpc("galma_touch_presence");if(error)throw error}
    catch(error){console.warn("Galma presence heartbeat failed:",error)}
  }

  async #loadOnlineRoster(){
    if(this.#user?.is_anonymous)return;
    try{
      const cutoff=new Date(Date.now()-90000).toISOString();
      const{data,error}=await this.#sessions.client.from("profiles")
        .select("id,nickname,display_name,avatar_type,avatar_value,last_seen_at")
        .gte("last_seen_at",cutoff).order("last_seen_at",{ascending:false});
      if(error)throw error;
      this.#store.replacePlayers((data||[]).map(row=>({
        id:String(row.id),nickname:row.nickname||row.display_name||"Игрок",
        display_name:row.display_name||row.nickname||"Игрок",
        avatar_type:row.avatar_type||"e",avatar_value:row.avatar_value||null,
        last_seen_at:row.last_seen_at
      })));
    }catch(error){console.warn("Galma online roster unavailable:",error)}
  }

  async #hydrate(ids){
    const unique=[...new Set((ids||[]).filter(id=>id!==null&&id!==undefined&&id!=="").map(String))];
    if(!unique.length)return;
    const ownId=String(this.#user?.id||"");
    const profileIds=unique.filter(id=>id!==ownId&&!this.#store.getPlayer(id)?.profileLoaded&&!this.#profileLoads.has(id));
    const ratingIds=unique.filter(id=>!this.#store.getPlayer(id)?.ratingLoaded&&!this.#ratingLoads.has(id));
    if(!profileIds.length&&!ratingIds.length)return;
    profileIds.forEach(id=>this.#profileLoads.add(id));ratingIds.forEach(id=>this.#ratingLoads.add(id));
    try{
      const[profilesResult,ratingsResult]=await Promise.all([
        profileIds.length?this.#sessions.client.from("profiles").select("id,nickname,display_name,avatar_type,avatar_value").in("id",profileIds):Promise.resolve({data:[],error:null}),
        ratingIds.length?this.#sessions.client.from("ratings").select("player_id,rating").eq("mode","total").in("player_id",ratingIds):Promise.resolve({data:[],error:null})
      ]);
      if(profilesResult.error)throw profilesResult.error;if(ratingsResult.error)throw ratingsResult.error;
      const profiles=new Map((profilesResult.data||[]).map(row=>[String(row.id),row]));
      const ratings=new Map((ratingsResult.data||[]).map(row=>[String(row.player_id),Number(row.rating)||50]));
      const updates=[];
      for(const id of unique){
        const old=this.#store.getPlayer(id)||{id,nickname:id===ownId?"Вы":"Игрок"};
        const profile=profiles.get(id)||{};
        if(profileIds.includes(id))profile.profileLoaded=true;
        if(ratingIds.includes(id))profile.ratingLoaded=true;
        if(ratings.has(id))profile.rating=ratings.get(id);
        else if(ratingIds.includes(id))profile.rating=Number(old.rating)||50;
        updates.push({...old,...profile,id});
      }
      this.#store.upsertPlayers(updates);
    }catch(error){console.warn("Galma table player hydration failed:",error)}
    finally{profileIds.forEach(id=>this.#profileLoads.delete(id));ratingIds.forEach(id=>this.#ratingLoads.delete(id))}
  }

  #player(id){
    if(!id)return null;
    return this.#store.getPlayer(id)||(String(id)===String(this.#user?.id)?{id:this.#user.id,nickname:"Вы",rating:50}:{id,nickname:"Игрок",rating:50});
  }

  #avatar(player){
    if(!player)return'<span class="hall-avatar hall-avatar--empty">＋</span>';
    const content=player.avatar_value
      ?'<img src="../'+escapeHtml(player.avatar_value)+'" alt="">'
      :escapeHtml((player.nickname||"И").slice(0,1).toUpperCase());
    const rating=Number(player.rating)||50;const league=rating>=750?"league-first":rating>=450?"league-second":"league-third";
    return'<span class="hall-avatar '+league+'">'+content+"</span>";
  }

  #render(){
    const grid=$("#hall-tables");if(!grid)return;
    grid.replaceChildren();
    const tables=this.#store.tables;
    if(!tables.length)grid.innerHTML='<div class="empty-state"><div class="empty-state__title">Пока нет открытых столов</div><p class="empty-state__text">Создайте стол — и соперники увидят его здесь.</p></div>';
    for(const row of tables){
      const players=[this.#player(row.player1_id),this.#player(row.player2_id)];
      const card=document.createElement("article");card.className="hall-table-card";
      card.innerHTML='<header><b>'+escapeHtml(row.title||"Стол")+'</b><span>'+escapeHtml(modeLabel(row.mode))+'</span></header>'+
        '<div class="hall-table-card__players">'+players.map((player,index)=>
          (index?'<span class="hall-duel-mark" aria-hidden="true">✦</span>':"")+
          '<div class="hall-player">'+this.#avatar(player)+'<b>'+escapeHtml(player?.nickname||player?.display_name||"Место свободно")+'</b>'+(player?'<strong class="hall-player__rating">'+(Number(player.rating)||50)+'</strong>':"")+'</div>'
        ).join("")+'</div><footer><span class="hall-spectators" aria-label="Зрители"><span aria-hidden="true">◉</span> '+(row.spectators||[]).length+'</span><button class="button button--small" type="button" data-action="preview" data-id="'+escapeHtml(row.id)+'">Посмотреть</button></footer>';
      grid.append(card);
    }
    const onlinePlayers=this.#store.players.filter(player=>player.online);
    $("#hall-count").textContent=String(tables.length);
    $("#players-online").textContent=String(onlinePlayers.length);
    const online=$("#hall-online-players");
    if(online){
      online.replaceChildren();
      for(const player of onlinePlayers){
        const chip=document.createElement("span");chip.className="online-player";
        const avatar=player.avatar_value?'<img src="../'+escapeHtml(player.avatar_value)+'" alt="">':escapeHtml((player.nickname||"И").slice(0,1).toUpperCase());
        chip.innerHTML='<span class="online-player__avatar">'+avatar+'</span><b>'+escapeHtml(player.nickname||"Игрок")+'</b>';
        online.append(chip);
      }
    }
  }

  #bind(){
    document.addEventListener("click",event=>{
      const close=event.target.closest("[data-overlay-close]");
      if(close){this.#overlay.close(close.closest("dialog"));return}
      const action=event.target.closest("[data-action]");if(!action)return;
      switch(action.dataset.action){
        case"create":this.#overlay.open(document.getElementById("mCreate"));break;
        case"preview":this.#selectedTable=this.#store.tables.find(row=>String(row.id)===action.dataset.id);this.#renderPreview();break;
        case"join":void this.#join(action.dataset.id);break;
        case"leave":void this.#leave();break;
        case"back-hall":$("#table-screen").hidden=true;$("#hall-content").hidden=false;this.#activeTableId=null;break;
      }
    });
    $("#create-table-form")?.addEventListener("submit",event=>{event.preventDefault();void this.#create()});
  }

  #renderPreview(){
    const row=this.#selectedTable;if(!row)return;
    $("#preview-title").textContent=row.title||"Стол";
    $("#preview-description").textContent=modeLabel(row.mode)+" · "+(row.player1_id&&row.player2_id?"Оба места заняты":"Есть свободное место");
    $("#preview-join").disabled=Boolean(row.player1_id&&row.player2_id);
    $("#preview-join").dataset.id=String(row.id);
    this.#overlay.open(document.getElementById("table-preview"));
  }

  async #create(){
    if(this.#busy)return;
    const form=$("#create-table-form"),button=form.querySelector('[type="submit"]');
    const client=this.#sessions.client,uid=String(this.#user?.id||"");
    this.#busy=true;button.disabled=true;
    try{
      const mode=$("#create-mode").value,[timeSeconds,roundMinutes]=$("#create-time").value.split("|").map(Number);
      const color=Number($("#create-color").value),home=Number($("#create-home").value);
      const{data,error}=await client.rpc("galma_create_table",{
        p_mode:mode,p_time_seconds:timeSeconds,p_round_seconds:roundMinutes*60,
        p_home_limit:home,p_swap:true,p_min_rating:0,p_color:color,p_theme:"th-classic",
        p_title:"Стол · "+modeLabel(mode),p_diagonal:false
      });
      if(error)throw error;
      const id=String(data||"");if(!id)throw new Error("Сервер не вернул ID созданного стола");
      const{data:row,error:readError}=await client.from("galma_tables").select(TABLE_COLUMNS).eq("id",id).single();
      if(readError)throw readError;
      if(![row.player1_id,row.player2_id].some(value=>String(value||"")===uid))throw new Error("Сервер не подтвердил место создателя");
      this.#store.upsertTable(row);this.#overlay.close(document.getElementById("mCreate"));
      this.#openTable(row,"Сервер подтвердил создание и место игрока.");
    }catch(error){
      console.error("Galma Next create table failed:",error);
      $("#hall-status").textContent="Не удалось создать стол: "+(error.message||"ошибка сервера");
    }finally{this.#busy=false;button.disabled=false}
  }

  async #join(id){
    if(this.#busy)return;this.#busy=true;
    try{
      const client=this.#sessions.client,uid=String(this.#user.id);
      const{data,error}=await client.rpc("galma_join_table",{p_table_id:id,p_as_spectator:false});
      if(error)throw error;if(data?.status==="closed")throw new Error("Стол уже закрыт");
      const{data:row,error:readError}=await client.from("galma_tables").select(TABLE_COLUMNS).eq("id",id).single();
      if(readError)throw readError;
      if(![row.player1_id,row.player2_id].some(value=>String(value||"")===uid))throw new Error("Сервер не подтвердил посадку");
      this.#store.upsertTable(row);this.#overlay.close(document.getElementById("table-preview"));
      this.#openTable(row,"Сервер подтвердил вашу посадку.");
    }catch(error){
      console.error("Galma Next join table failed:",error);
      $("#hall-status").textContent="Не удалось подтвердить посадку: "+(error.message||"ошибка сервера");
      await this.refresh("join-recovery");
    }finally{this.#busy=false}
  }

  #openTable(row,message){
    $("#table-screen-title").textContent=row.title||"Стол";
    $("#table-screen-message").textContent=message;
    $("#table-screen-id").textContent=String(row.id);
    $("#hall-content").hidden=true;$("#table-screen").hidden=false;
    this.#activeTableId=String(row.id);
  }

  async #leave(){
    if(!this.#activeTableId||this.#busy)return;this.#busy=true;
    try{
      const id=this.#activeTableId,uid=String(this.#user.id);
      const{error}=await this.#sessions.client.rpc("galma_leave_table",{p_table_id:id});
      if(error)throw error;
      const{data,error:readError}=await this.#sessions.client.from("galma_tables")
        .select("id,player1_id,player2_id,spectators,status").eq("id",id).maybeSingle();
      if(readError)throw readError;
      const stillSeated=Boolean(data&&(
        String(data.player1_id||"")===uid||String(data.player2_id||"")===uid||
        (data.spectators||[]).some(value=>String(value)===uid)
      ));
      if(stillSeated)throw new Error("Сервер ещё не освободил ваше место");
      if(data)this.#store.upsertTable(data);else this.#store.removeTable(id);
      $("#table-screen").hidden=true;$("#hall-content").hidden=false;this.#activeTableId=null;
      await this.refresh("leave");
    }catch(error){
      console.error("Galma Next leave table failed:",error);
      $("#table-screen-message").textContent="Не удалось подтвердить выход: "+(error.message||"ошибка");
    }finally{this.#busy=false}
  }
}
