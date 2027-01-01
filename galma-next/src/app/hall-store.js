export class HallStore extends EventTarget{
  #tables=new Map();#players=new Map();
  get tables(){return [...this.#tables.values()]}
  get players(){return [...this.#players.values()]}
  getPlayer(id){return this.#players.get(String(id))||null}
  upsertPlayer(player){if(!player?.id)return false;const id=String(player.id);const old=this.#players.get(id)||{};this.#players.set(id,{...old,...player,id});this.#emit("players");return true}
  upsertPlayers(list){let changed=false;for(const player of list||[]){if(!player?.id)continue;const id=String(player.id);const old=this.#players.get(id)||{};this.#players.set(id,{...old,...player,id});changed=true}if(changed)this.#emit("players")}
  replaceTables(rows){this.#tables.clear();for(const row of rows||[])if(row?.id&&row.status!=="closed")this.#tables.set(String(row.id),row);this.#emit("tables")}
  applyRealtime(event,payload){const row=event==="DELETE"?payload?.old:payload?.new;if(!row?.id)return;const id=String(row.id);if(event==="DELETE"||row.status==="closed")this.#tables.delete(id);else this.#tables.set(id,row);this.#emit("tables",{event,id})}
  upsertTable(row){if(!row?.id)return;const id=String(row.id);if(row.status==="closed")this.#tables.delete(id);else this.#tables.set(id,row);this.#emit("tables",{id})}
  removeTable(id){this.#tables.delete(String(id));this.#emit("tables",{id:String(id)})}
  replacePlayers(list){const active=new Set();for(const player of list||[])if(player?.id){const id=String(player.id);active.add(id);const old=this.#players.get(id)||{};this.#players.set(id,{...old,...player,id,online:true})}for(const[id,player]of this.#players)if(!active.has(id))this.#players.set(id,{...player,online:false});this.#emit("players")}
  #emit(kind,detail={}){this.dispatchEvent(new CustomEvent("change",{detail:{kind,...detail}}))}
}
