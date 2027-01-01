import test from "node:test";
import assert from "node:assert/strict";
import { HallStore } from "../src/app/hall-store.js";

test("player store deduplicates by UUID and merges profile updates",()=>{
  const store=new HallStore();
  store.upsertPlayers([
    {id:"uuid-1",nickname:"Ари",rating:50},
    {id:"uuid-1",nickname:"Ари",rating:75}
  ]);
  assert.equal(store.players.length,1);
  assert.equal(store.getPlayer("uuid-1").rating,75);
  store.upsertPlayer({id:"uuid-1",avatar_value:"avatar.webp"});
  assert.equal(store.players.length,1);
  assert.equal(store.getPlayer("uuid-1").nickname,"Ари");
  assert.equal(store.getPlayer("uuid-1").avatar_value,"avatar.webp");
});

test("online roster refresh keeps UUID identity and marks absent players offline",()=>{
  const store=new HallStore();
  store.replacePlayers([{id:"uuid-1",nickname:"Ари"},{id:"uuid-2",nickname:"Бублик"}]);
  store.replacePlayers([{id:"uuid-2",nickname:"Бублик"}]);
  assert.equal(store.players.length,2);
  assert.equal(store.getPlayer("uuid-1").online,false);
  assert.equal(store.getPlayer("uuid-2").online,true);
});

test("Realtime INSERT and UPDATE replace the matching table in local store",()=>{
  const store=new HallStore();
  store.applyRealtime("INSERT",{new:{id:"table-1",status:"waiting",revision:1}});
  store.applyRealtime("UPDATE",{new:{id:"table-1",status:"challenge",revision:2}});
  assert.equal(store.tables.length,1);
  assert.equal(store.tables[0].revision,2);
  assert.equal(store.tables[0].status,"challenge");
});

test("Realtime DELETE removes table using only the primary key from old payload",()=>{
  const store=new HallStore();
  store.upsertTable({id:"table-1",status:"waiting"});
  store.applyRealtime("DELETE",{old:{id:"table-1"}});
  assert.equal(store.tables.length,0);
});

test("closed status removes table without requiring a DELETE event",()=>{
  const store=new HallStore();
  store.upsertTable({id:"table-1",status:"waiting"});
  store.applyRealtime("UPDATE",{new:{id:"table-1",status:"closed"}});
  assert.equal(store.tables.length,0);
});
