export class HallStore extends EventTarget{
  #tables=new Map();#players=new Map();
  get tables(){return [...this.#tables.values()]}
  get players(){return [...this.#players.values()]}
  getPlayer(id){return this.#players.get(String(id))||null}
  upsertPlayer(player){if(!player?.id)return false;const id=String(player.id);const old=this.#players.get(id)||{};this.#players.set(id,{...old,...player,id});this.#emit("players");return true}
  upsertPlayers(list){let changed=false;for(const player of list||[]){if(!player?.id)continue;const id=String(player.id);const old=this.#players.get(id)||{};this.#players.set(id,{...old,...player,id});changed=true}if(changed)this.#emit("players")}
  replaceTables(rows){this.#tables.clear();for(const row of rows||[])if(row?.id&&row.status!=="closed")this.#tables.set(String(row.id),row);this.#rebuildTablePlayers();this.#emit("tables")}
  applyRealtime(event,payload){const row=event==="DELETE"?payload?.old:payload?.new;if(!row?.id)return;const id=String(row.id);if(event==="DELETE"||row.status==="closed")this.#tables.delete(id);else this.#tables.set(id,row);this.#rebuildTablePlayers();this.#emit("tables",{event,id})}
  upsertTable(row){if(!row?.id)return;const id=String(row.id);if(row.status==="closed")this.#tables.delete(id);else this.#tables.set(id,row);this.#rebuildTablePlayers();this.#emit("tables",{id})}
  removeTable(id){this.#tables.delete(String(id));this.#rebuildTablePlayers();this.#emit("tables",{id:String(id)})}
  #rebuildTablePlayers(){const ids=new Set();for(const row of this.#tables.values()){for(const id of [row.player1_id,row.player2_id,...(Array.isArray(row.spectators)?row.spectators:[])])if(id)ids.add(String(id))}for(const id of [...this.#players.keys()])if(!ids.has(id))this.#players.delete(id)}
  #emit(kind,detail={}){this.dispatchEvent(new CustomEvent("change",{detail:{kind,...detail}}))}
}
