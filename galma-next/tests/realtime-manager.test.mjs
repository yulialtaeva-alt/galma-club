import test from "node:test";
import assert from "node:assert/strict";
import { RealtimeManager } from "../src/app/realtime-manager.js";

test("one Realtime channel subscribes to INSERT, UPDATE and DELETE",()=>{
  const handlers=[];
  let subscribedName="";
  let subscribedStatus="";
  const channel={
    on(type,filter,callback){handlers.push({type,filter,callback});return this},
    subscribe(callback){callback("SUBSCRIBED");return this}
  };
  const removed=[];
  const client={
    channel(name){subscribedName=name;return channel},
    removeChannel(value){removed.push(value)}
  };
  const manager=new RealtimeManager(client);
  const events=[];
  assert.equal(manager.subscribeTables((event,payload)=>events.push({event,payload})),true);
  assert.equal(manager.subscribeTables(()=>{}),false);
  assert.equal(subscribedName,"galma-next-hall-tables");
  assert.deepEqual(handlers.map(x=>x.filter.event),["INSERT","UPDATE","DELETE"]);
  for(const item of handlers){
    assert.equal(item.filter.schema,"public");
    assert.equal(item.filter.table,"galma_tables");
    item.callback({new:{id:"table-1"},old:{id:"table-1"}});
  }
  assert.deepEqual(events.map(x=>x.event),["INSERT","UPDATE","DELETE"]);
  manager.unsubscribe();
  assert.equal(removed.length,1);
});
