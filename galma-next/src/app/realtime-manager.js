export class RealtimeManager{
  #client;#channel=null;#tableHandler=null;
  constructor(client){this.#client=client}
  subscribeTables(handler){if(this.#channel)return false;this.#tableHandler=handler;const channel=this.#client.channel("galma-next-hall-tables");
    for(const event of ["INSERT","UPDATE","DELETE"])channel.on("postgres_changes",{event,schema:"public",table:"galma_tables"},payload=>this.#tableHandler?.(event,payload));
    this.#channel=channel;channel.subscribe(status=>{if(status==="CHANNEL_ERROR"||status==="TIMED_OUT")console.warn("Galma Hall Realtime status:",status)});return true}
  unsubscribe(){if(!this.#channel)return;const channel=this.#channel;this.#channel=null;this.#tableHandler=null;this.#client.removeChannel(channel)}
}
