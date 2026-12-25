import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const DIRS: [number, number][] = [[-1,0],[1,0],[0,-1],[0,1]];
type Move = { from: { r:number; c:number }; to: { r:number; c:number } };
type Board = number[][];

function fail(message: string, status=400) {
  return new Response(JSON.stringify({ error: message }), {
    status, headers: { ...cors, "Content-Type": "application/json" },
  });
}
function key(r:number,c:number){ return r+","+c; }
function homeSets(){
  const p1S=new Set<string>(),p1T=new Set<string>(),p2S=new Set<string>(),p2T=new Set<string>();
  for(let r=5;r<8;r++)for(let c=0;c<4;c++){p1S.add(key(r,c));p2T.add(key(r,c));}
  for(let r=0;r<3;r++)for(let c=4;c<8;c++){p2S.add(key(r,c));p1T.add(key(r,c));}
  return {p1S,p1T,p2S,p2T};
}
function legalMoves(board:Board,side:number):Move[]{
  const out:Move[]=[];
  for(let r=0;r<8;r++)for(let c=0;c<8;c++)if(board[r][c]===side){
    const seen=new Set<string>([key(r,c)]),dest=new Set<string>();
    for(const [dr,dc] of DIRS){const nr=r+dr,nc=c+dc;if(nr>=0&&nr<8&&nc>=0&&nc<8&&board[nr][nc]===0)dest.add(key(nr,nc));}
    const walk=(x:number,y:number)=>{
      for(const [dr,dc] of DIRS){
        const mr=x+dr,mc=y+dc,jr=x+2*dr,jc=y+2*dc,k=key(jr,jc);
        if(jr<0||jr>=8||jc<0||jc>=8||!board[mr]?.[mc]||board[jr][jc]!==0||seen.has(k))continue;
        seen.add(k);dest.add(k);walk(jr,jc);
      }
    };
    walk(r,c);
    for(const d of dest){const [tr,tc]=d.split(",").map(Number);out.push({from:{r,c},to:{r:tr,c:tc}});}
  }
  return out;
}
function applyMove(board:Board,m:Move):Board{
  const next=board.map(row=>row.slice());
  next[m.to.r][m.to.c]=next[m.from.r][m.from.c];next[m.from.r][m.from.c]=0;return next;
}
function movesFrom(board:Board,side:number,r:number,c:number):Move[]{
  const result:Move[]=[],seen=new Set<string>([key(r,c)]),dest=new Set<string>();
  for(const [dr,dc] of DIRS){const nr=r+dr,nc=c+dc;if(nr>=0&&nr<8&&nc>=0&&nc<8&&board[nr][nc]===0)dest.add(key(nr,nc));}
  const walk=(x:number,y:number)=>{
    for(const [dr,dc] of DIRS){const mr=x+dr,mc=y+dc,jr=x+2*dr,jc=y+2*dc,k=key(jr,jc);
      if(jr<0||jr>=8||jc<0||jc>=8||!board[mr]?.[mc]||board[jr][jc]!==0||seen.has(k))continue;
      seen.add(k);dest.add(k);walk(jr,jc);
    }
  };
  walk(r,c);for(const d of dest){const [tr,tc]=d.split(",").map(Number);result.push({from:{r,c},to:{r:tr,c:tc}});}return result;
}
function evaluate(board:Board):number{
  const h=homeSets(),{p1S,p2S,p1T,p2T}=h;
  let pIn=0,bIn=0,pDone=0,bDone=0,pTrapped=0,pMobile=0,pExitMoves=0,bExitMoves=0,bTrapped=0,bMobile=0,homePerimeter=0,botHomePerimeter=0,botGateBlocked=0,bDistance=0;
  const perimeter=new Set<string>(),botPerimeter=new Set<string>();
  for(const k of p1S){const [r,c]=k.split(",").map(Number);for(const [dr,dc] of DIRS){const nr=r+dr,nc=c+dc,z=key(nr,nc);if(nr>=0&&nr<8&&nc>=0&&nc<8&&!p1S.has(z))perimeter.add(z);}}
  for(const k of p2S){const [r,c]=k.split(",").map(Number);for(const [dr,dc] of DIRS){const nr=r+dr,nc=c+dc,z=key(nr,nc);if(nr>=0&&nr<8&&nc>=0&&nc<8&&!p2S.has(z))botPerimeter.add(z);}}
  for(let r=0;r<8;r++)for(let c=0;c<8;c++){
    const v=board[r][c],k=key(r,c);
    if(v===1){if(p1S.has(k))pIn++;if(p1T.has(k))pDone++;if(botPerimeter.has(k))botGateBlocked++;}
    if(v===2){if(p2S.has(k))bIn++;if(p2T.has(k))bDone++;if(perimeter.has(k))homePerimeter++;if(botPerimeter.has(k))botHomePerimeter++;
      let nearest=99;for(const t of p2T){const [tr,tc]=t.split(",").map(Number);nearest=Math.min(nearest,Math.abs(r-tr)+Math.abs(c-tc));}bDistance+=nearest;
    }
  }
  for(let r=0;r<8;r++)for(let c=0;c<8;c++)if(board[r][c]===1&&p1S.has(key(r,c))){
    const exits=movesFrom(board,1,r,c).filter(m=>!p1S.has(key(m.to.r,m.to.c)));pExitMoves+=exits.length;if(exits.length)pMobile++;else pTrapped++;
  }
  for(let r=0;r<8;r++)for(let c=0;c<8;c++)if(board[r][c]===2&&p2S.has(key(r,c))){
    const exits=movesFrom(board,2,r,c).filter(m=>!p2S.has(key(m.to.r,m.to.c)));bExitMoves+=exits.length;if(exits.length)bMobile++;else bTrapped++;
  }
  return pIn*430+pTrapped*560-pMobile*320-pExitMoves*135+homePerimeter*245
    -bIn*390+bExitMoves*92+bMobile*115-bTrapped*460+botHomePerimeter*105-botGateBlocked*210
    +bDone*360-pDone*390-bDistance*145;
}
function shouldEscape(board:Board,history:any[]):boolean{
  const p1S=homeSets().p1S;let inside=0,mobile=0;
  for(let r=0;r<8;r++)for(let c=0;c<8;c++)if(board[r][c]===1&&p1S.has(key(r,c))){
    inside++;if(movesFrom(board,1,r,c).some(m=>!p1S.has(key(m.to.r,m.to.c))))mobile++;
  }
  const outside=12-inside,botMoves=history.filter(x=>Number(x?.side)===2).length;
  return outside>=3||(outside>=2&&botMoves>=8)||(outside>=1&&botMoves>=14&&mobile>=2);
}
function gatePressure(board:Board,gates:string[][],attacker:number,defender:number):number{
  let pressure=0,threatenedSides=0,blocked=0,threatened=0;
  for(const side of gates){let sidePressure=0;
    for(const cell of side){const [r,c]=cell.split(",").map(Number),occupant=board[r]?.[c]||0;
      if(occupant===attacker){sidePressure+=155;blocked++;continue;}if(occupant===defender)continue;
      let a=0,d=0;for(const [dr,dc] of DIRS){const nr=r+dr,nc=c+dc;if(nr<0||nr>=8||nc<0||nc>=8)continue;if(board[nr][nc]===attacker)a++;else if(board[nr][nc]===defender)d++;}
      const net=a-d;if(net>0){sidePressure+=42+Math.min(3,net-1)*24;threatened++;}
    }
    if(sidePressure>0){threatenedSides++;pressure+=sidePressure;}
  }
  if(threatenedSides===2)pressure+=145;
  return pressure+Math.min(3,blocked)*35+Math.min(4,threatened)*18;
}
function escapePressure(board:Board):number{
  const {p2S,p2T}=homeSets();let inside=0,done=0,distance=0,interference=0;
  for(let r=0;r<8;r++)for(let c=0;c<8;c++)if(board[r][c]===2){
    const k=key(r,c);if(p2S.has(k))inside++;if(p2T.has(k))done++;
    let nearest=99;for(const t of p2T){const [tr,tc]=t.split(",").map(Number);nearest=Math.min(nearest,Math.abs(r-tr)+Math.abs(c-tc));}distance+=nearest;
  }
  for(const cell of ['4,0','4,1','4,2','4,3','5,4','6,4','7,4']){const [r,c]=cell.split(",").map(Number);if(board[r][c]===2)interference+=55;}
  return -inside*310+done*520-distance*115+interference;
}
function strategicPressure(board:Board,history:any[]):number{
  const whiteGates=[['4,0','4,1','4,2','4,3'],['5,4','6,4','7,4']];
  const blackGates=[['3,4','3,5','3,6','3,7'],['0,3','1,3','2,3']];
  const attack=gatePressure(board,whiteGates,2,1),defend=gatePressure(board,blackGates,1,2);
  if(shouldEscape(board,history))return attack*.45-defend;
  let keyPressure=0;const botMoves=history.filter(x=>Number(x?.side)===2).length;
  if(botMoves<30)for(const cell of ['4,0','4,1','7,4','6,4']){
    const [r,c]=cell.split(",").map(Number),occupant=board[r][c];
    if(occupant===2)keyPressure+=390;else if(occupant===1)keyPressure-=170;else{
      let own=0,opp=0;for(const [dr,dc] of DIRS){const nr=r+dr,nc=c+dc;if(nr<0||nr>=8||nc<0||nc>=8)continue;if(board[nr][nc]===2)own++;else if(board[nr][nc]===1)opp++;}
      keyPressure+=Math.max(0,own-opp)*72;
    }
  }
  return attack-defend+keyPressure;
}
function positionScore(board:Board,history:any[]):number{
  return evaluate(board)+(shouldEscape(board,history)?escapePressure(board):strategicPressure(board,history));
}
function search(board:Board,side:number,depth:number,alpha:number,beta:number,history:any[]):number{
  if(depth<=0)return positionScore(board,history);
  const all=legalMoves(board,side).map(m=>({m,board:applyMove(board,m)}));
  if(!all.length)return side===2?-1000000:1000000;
  all.sort((a,b)=>side===2?positionScore(b.board,history)-positionScore(a.board,history):positionScore(a.board,history)-positionScore(b.board,history));
  const selected=all.slice(0,side===1?3:2);let best=side===2?-Infinity:Infinity;
  for(const item of selected){const score=search(item.board,side===2?1:2,depth-1,alpha,beta,history);
    if(side===2){best=Math.max(best,score);alpha=Math.max(alpha,best);}else{best=Math.min(best,score);beta=Math.min(beta,best);}if(beta<=alpha)break;
  }
  return best;
}
function pairExitBonus(board:Board,move:Move):number{
  const ownHome=homeSets().p2S,from=key(move.from.r,move.from.c),to=key(move.to.r,move.to.c);
  if(!ownHome.has(from)||ownHome.has(to))return 0;
  let nearest=99,hasEscaped=false;
  for(let r=0;r<8;r++)for(let c=0;c<8;c++)if(board[r][c]===2&&!ownHome.has(key(r,c))){hasEscaped=true;nearest=Math.min(nearest,Math.abs(r-move.to.r)+Math.abs(c-move.to.c));}
  if(hasEscaped&&nearest<=3)return Math.max(0,105-nearest*24);
  let follow=0;for(const cell of ownHome){if(cell===from)continue;const [r,c]=cell.split(",").map(Number);if(movesFrom(board,2,r,c).some(m=>!ownHome.has(key(m.to.r,m.to.c))&&Math.abs(m.to.r-move.to.r)+Math.abs(m.to.c-move.to.c)<=2))follow++;}
  return Math.min(65,follow*22);
}
function hash36(value:string):string{
  let h=2166136261;for(let i=0;i<value.length;i++){h^=value.charCodeAt(i);h=Math.imul(h,16777619);}return (h>>>0).toString(36);
}
function actionKey(board:Board,move:Move):string{
  return hash36(board.map(row=>row.join("")).join("")+"|"+key(move.from.r,move.from.c)+">"+key(move.to.r,move.to.c));
}
function generalizedDefenseKey(board:Board,move:Move,history:any[]):string{
  const {p2S}=homeSets();
  const fromZone=p2S.has(key(move.from.r,move.from.c))?"home":"outside";
  const toZone=p2S.has(key(move.to.r,move.to.c))?"home":"outside";
  const last=history[history.length-1];
  let attack=false;
  if(Number(last?.side)===1){
    const [r,c]=String(last.to||"").split(",").map(Number);
    if(Number.isInteger(r)&&Number.isInteger(c)&&r>=0&&r<8&&c>=0&&c<8){
      attack=(r===3&&c>=4)||(c===3&&r<=2);
      if(!attack)for(const [dr,dc] of DIRS){
        const nr=r+dr,nc=c+dc;
        if(nr>=0&&nr<8&&nc>=0&&nc<8&&board[nr][nc]===2)attack=true;
      }
    }
  }
  return "g"+hash36("gros-defense|"+(attack?"attack":"quiet")+"|"+fromZone+">"+toZone+"|"+key(move.to.r,move.to.c));
}
function learnedPenalty(row:any):number{
  if(!row)return 0;const w=Math.max(0,Number(row.weight_sum)||0);
  const regret=Math.max(0,Math.min(1,(Number(row.regret_sum)||0)/Math.max(w,1e-9)));
  const reward=Math.max(0,Math.min(1,(Number(row.reward_sum)||0)/Math.max(w,1e-9)));
  return Math.max(-80,Math.min(180,(regret-reward*.65)*100*Math.min(1,w/3)));
}
function sameMove(a:any,from:string,to:string){return String(a?.from||"")+" > "+String(a?.to||"")===from+" > "+to;}

type GrosTeacherReplay={initial_board:number[][];moves:any[];outcome:string;move_count:number};
type GrosTeacherCandidate={board:Board;opponentMoves:Move[];reply:Move};
let grosTeacherCache:{loadedAt:number;candidates:GrosTeacherCandidate[]}|null=null;

function parseReplayMove(raw:any):Move|null{
  const parse=(value:any)=>{
    const match=String(value||"").match(/^([0-7]),([0-7])$/);
    return match?{r:Number(match[1]),c:Number(match[2])}:null;
  };
  const from=parse(raw?.from),to=parse(raw?.to);
  return from&&to?{from,to}:null;
}
function rotateAndSwapBoard(board:Board):Board{
  const out=Array.from({length:8},()=>Array(8).fill(0));
  for(let r=0;r<8;r++)for(let c=0;c<8;c++){
    const value=Number(board[r][c])||0;
    out[7-r][7-c]=value===1?2:value===2?1:0;
  }
  return out;
}
function rotateMove(move:Move):Move{
  return {from:{r:7-move.from.r,c:7-move.from.c},to:{r:7-move.to.r,c:7-move.to.c}};
}
function boardFingerprint(board:Board):string{
  return board.map(row=>row.join("")).join("");
}
function boardSimilarity(a:Board,b:Board):number{
  let samePieces=0;
  for(let r=0;r<8;r++)for(let c=0;c<8;c++)
    if(Number(a[r][c])!==0&&Number(a[r][c])===Number(b[r][c]))samePieces++;
  return samePieces;
}
function matchingHumanSuffix(current:Move[],teacher:Move[]):number{
  const max=Math.min(4,current.length,teacher.length);
  for(let n=max;n>=1;n--){
    let same=true;
    for(let i=1;i<=n;i++){
      const a=current[current.length-i],b=teacher[teacher.length-i];
      if(!a||!b||key(a.from.r,a.from.c)!==key(b.from.r,b.from.c)||
         key(a.to.r,a.to.c)!==key(b.to.r,b.to.c)){same=false;break;}
    }
    if(same)return n;
  }
  return 0;
}
function buildGrosTeacherBook(rows:GrosTeacherReplay[]):GrosTeacherCandidate[]{
  const candidates:GrosTeacherCandidate[]=[];
  for(const replay of rows){
    const initial=replay?.initial_board as Board;
    if(!Array.isArray(initial)||initial.length!==8||initial.some(row=>!Array.isArray(row)||row.length!==8))continue;
    if(!Array.isArray(replay.moves))continue;

    // Gros was side 1 in these games. Convert his replies into side 2,
    // while his former opponent's moves become side 1.
    let teacherBoard:Board=initial.map(row=>row.map(value=>Number(value)||0));
    const teacherOpponentMoves:Move[]=[];
    for(const raw of replay.moves){
      const original=parseReplayMove(raw);
      if(!original)break;
      const originalSide=Number(raw?.side);

      if(originalSide===2){
        const opponentMove=legalMoves(teacherBoard,2).find(m=>
          key(m.from.r,m.from.c)===key(original.from.r,original.from.c)&&
          key(m.to.r,m.to.c)===key(original.to.r,original.to.c));
        if(!opponentMove)break;
        teacherBoard=applyMove(teacherBoard,opponentMove);
        teacherOpponentMoves.push(rotateMove(opponentMove));
        continue;
      }

      if(originalSide===1){
        const grosMove=legalMoves(teacherBoard,1).find(m=>
          key(m.from.r,m.from.c)===key(original.from.r,original.from.c)&&
          key(m.to.r,m.to.c)===key(original.to.r,original.to.c));
        if(!grosMove)break;
        if(teacherOpponentMoves.length){
          candidates.push({
            board:rotateAndSwapBoard(teacherBoard),
            opponentMoves:teacherOpponentMoves.slice(),
            reply:rotateMove(grosMove)
          });
        }
        teacherBoard=applyMove(teacherBoard,grosMove);
        continue;
      }
      break;
    }
  }
  return candidates;
}
async function findGrosTeacherMove(board:Board,history:any[],serviceClient:any):Promise<Move|null>{
  const now=Date.now();
  if(!grosTeacherCache||now-grosTeacherCache.loadedAt>60000){
    let rows:GrosTeacherReplay[]=[];
    try{
      const {data:teacher,error:teacherError}=await serviceClient.from("profiles")
        .select("id").eq("nickname","Gros").maybeSingle();
      if(!teacherError&&teacher?.id){
        const {data:replays,error:replayError}=await serviceClient.from("galma_home_blocker_replays")
          .select("initial_board,moves,outcome,move_count")
          .eq("user_id",teacher.id).eq("bot_key","galma_home_blocker_3x4")
          .eq("mode","m3x4").eq("outcome","win")
          .gte("move_count",20).order("created_at",{ascending:false}).limit(12);
        if(!replayError)rows=(replays||[]) as GrosTeacherReplay[];
      }
    }catch(error){console.warn("Gros teacher replay lookup failed:",error);}
    grosTeacherCache={loadedAt:now,candidates:buildGrosTeacherBook(rows)};
  }
  const candidates=grosTeacherCache.candidates;
  if(!candidates.length)return null;

  const currentHumanMoves:Move[]=history.filter((item:any)=>Number(item?.side)===1)
    .map((item:any)=>parseReplayMove(item)).filter((move:Move|null):move is Move=>Boolean(move));
  if(!currentHumanMoves.length)return null;
  const legalNow=legalMoves(board,2);
  const currentFingerprint=boardFingerprint(board);
  let best:Move|null=null,bestScore=-1;

  for(const candidate of candidates){
    const exact=boardFingerprint(candidate.board)===currentFingerprint;
    const suffix=matchingHumanSuffix(currentHumanMoves,candidate.opponentMoves);
    const similarity=boardSimilarity(board,candidate.board);
    const score=exact?10000:
      (suffix>=2&&similarity>=16?suffix*100+similarity:
       suffix===1&&similarity>=20?100+similarity:-1);
    if(score<=bestScore)continue;
    const legalCopy=legalNow.find(m=>
      key(m.from.r,m.from.c)===key(candidate.reply.from.r,candidate.reply.from.c)&&
      key(m.to.r,m.to.c)===key(candidate.reply.to.r,candidate.reply.to.c));
    if(legalCopy){best=legalCopy;bestScore=score;}
  }
  return best;
}
Deno.serve(async (req:Request)=>{
  if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
  if(req.method!=="POST")return fail("Method not allowed",405);
  const url=Deno.env.get("SUPABASE_URL")||"",anon=Deno.env.get("SUPABASE_ANON_KEY")||"",service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
  if(!url||!anon||!service)return fail("Server configuration unavailable",500);
  const auth=req.headers.get("Authorization")||"";
  if(!auth.startsWith("Bearer "))return fail("Authentication required",401);
  const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});
  const {data:userData,error:userError}=await userClient.auth.getUser();
  if(userError||!userData.user)return fail("Authentication required",401);

  let body:any;try{body=await req.json();}catch{return fail("Invalid JSON");}
  const tableId=String(body?.table_id||"");
  if(!/^[0-9a-f-]{36}$/i.test(tableId))return fail("A valid server table_id is required");

  const serviceClient=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:table,error:tableError}=await serviceClient.from("galma_tables").select("*").eq("id",tableId).maybeSingle();
  if(tableError)return fail("Server table lookup failed",503);
  if(!table)return fail("Server table not found",404);
  if(table.settings?.casper_bot!==true||table.mode!=="m3x4"||
     String(table.player1_id||"")!==String(userData.user.id)||table.player2_id!==null)
    return fail("This is not your Casper practice table",403);
  if(table.status!=="playing"||Number(table.state?.turn)!==2||table.state?.game_live!==true)
    return new Response(JSON.stringify({ignored:true,table}),{headers:{...cors,"Content-Type":"application/json"}});

  const board=table.state?.board as Board;
  if(!Array.isArray(board)||board.length!==8||board.some(row=>!Array.isArray(row)||row.length!==8||row.some(v=>![0,1,2].includes(v))))
    return fail("The server board is invalid",500);

  const matchId=String(table.state?.match_id||"");
  if(!matchId)return fail("Server match identifier is missing",500);
  const {data:journal,error:journalError}=await serviceClient.from("galma_table_moves")
    .select("seq,side,from_row,from_col,to_row,to_col")
    .eq("table_id",tableId).eq("match_id",matchId).order("seq",{ascending:true});
  if(journalError)return fail("Server move history unavailable",503);
  const history=(journal||[]).map((move:any)=>({
    seq:Number(move.seq)||0,
    side:Number(move.side)||0,
    from:key(Number(move.from_row),Number(move.from_col)),
    to:key(Number(move.to_row),Number(move.to_col))
  })).slice(-100);

  // First try to replay a legal Gros response when this opponent sequence or
  // exact position is present in his completed winning games. Otherwise the
  // established Casper search and Gros-memory weighting remain the fallback.
  const grosMove=await findGrosTeacherMove(board,history,serviceClient);
  if(grosMove){
    const {data:copied,error:copyError}=await serviceClient.rpc("galma_casper_submit_bot_move",{
      p_table_id:tableId,p_expected_revision:Number(table.revision),
      p_from_row:grosMove.from.r,p_from_col:grosMove.from.c,
      p_to_row:grosMove.to.r,p_to_col:grosMove.to.c
    });
    if(!copyError){
      return new Response(JSON.stringify({move:grosMove,source:"gros-copy",table:copied}),{
        headers:{...cors,"Content-Type":"application/json"}
      });
    }
    if(/outdated|revision|not casper turn/i.test(String(copyError.message||""))){
      const {data:latest}=await serviceClient.from("galma_tables").select("*").eq("id",tableId).maybeSingle();
      return new Response(JSON.stringify({ignored:true,table:latest||null}),{headers:{...cors,"Content-Type":"application/json"}});
    }
    console.warn("Gros-copy move was not committed; using Casper's regular strategy:",copyError);
  }

  const roots=legalMoves(board,2).map(m=>({m,board:applyMove(board,m)}))
    .sort((a,b)=>positionScore(b.board,history)-positionScore(a.board,history)).slice(0,6);

  if(!roots.length){
    const {data:finished,error:finishError}=await serviceClient.rpc("galma_casper_submit_bot_move",{
      p_table_id:tableId,p_expected_revision:Number(table.revision),
      p_from_row:null,p_from_col:null,p_to_row:null,p_to_col:null
    });
    if(finishError)return fail("Could not commit Casper's no-move result",409);
    return new Response(JSON.stringify({move:null,source:"server",table:finished}),{headers:{...cors,"Content-Type":"application/json"}});
  }

  const keys=[...roots.map(x=>actionKey(board,x.m)),...roots.map(x=>generalizedDefenseKey(board,x.m,history))];
  const {data:memory,error:memoryError}=await serviceClient.from("galma_home_blocker_strategy_memory")
    .select("action_key,regret_sum,reward_sum,weight_sum").in("action_key",keys);
  if(memoryError)return fail("Strategy memory unavailable",503);
  const memoryMap=new Map((memory||[]).map((row:any)=>[row.action_key,row]));
  const recent=history.filter((x:any)=>Number(x?.side)===2).slice(-4);
  const whiteHome=homeSets().p1S;let whiteInside=0,whiteTrapped=0;
  for(let r=0;r<8;r++)for(let c=0;c<8;c++)if(board[r][c]===1&&whiteHome.has(key(r,c))){
    whiteInside++;if(!movesFrom(board,1,r,c).some(m=>!whiteHome.has(key(m.to.r,m.to.c))))whiteTrapped++;
  }
  const blockadeHeld=whiteInside===12&&whiteTrapped===whiteInside;
  const scored=roots.map(root=>{
    const moveKey=key(root.m.from.r,root.m.from.c)+">"+key(root.m.to.r,root.m.to.c);
    const reverseKey=key(root.m.to.r,root.m.to.c)+">"+key(root.m.from.r,root.m.from.c);
    const repeated=recent.some(x=>String(x.from)+">"+String(x.to)===moveKey);
    const reversed=recent.some(x=>String(x.from)+">"+String(x.to)===reverseKey);
    const loopPenalty=blockadeHeld?0:((repeated?1800:0)+(reversed?1250:0));
    const exactPenalty=learnedPenalty(memoryMap.get(actionKey(board,root.m)));
    const generalPenalty=learnedPenalty(memoryMap.get(generalizedDefenseKey(board,root.m,history)))*0.7;
    return {move:root.m,score:search(root.board,1,2,-Infinity,Infinity,history)-exactPenalty-generalPenalty-loopPenalty+pairExitBonus(board,root.m)};
  }).sort((a,b)=>b.score-a.score);
  const bestScore=scored[0].score,near=scored.filter(x=>bestScore-x.score<=18);
  const boardKey=hash36(board.map(row=>row.join("")).join("")+"|"+history.length);
  let chosen=near[parseInt(boardKey,36)%near.length].move;
  const previous=recent[recent.length-1];
  if(!blockadeHeld&&previous&&String(previous.from)+">"+String(previous.to)===key(chosen.from.r,chosen.from.c)+">"+key(chosen.to.r,chosen.to.c)){
    chosen=scored.find(x=>String(previous.from)+">"+String(previous.to)!==key(x.move.from.r,x.move.from.c)+">"+key(x.move.to.r,x.move.to.c))?.move||chosen;
  }

  const {data:committed,error:commitError}=await serviceClient.rpc("galma_casper_submit_bot_move",{
    p_table_id:tableId,p_expected_revision:Number(table.revision),
    p_from_row:chosen.from.r,p_from_col:chosen.from.c,
    p_to_row:chosen.to.r,p_to_col:chosen.to.c
  });
  if(commitError){
    if(/outdated|revision|not casper turn/i.test(String(commitError.message||""))){
      const {data:latest}=await serviceClient.from("galma_tables").select("*").eq("id",tableId).maybeSingle();
      return new Response(JSON.stringify({ignored:true,table:latest||null}),{headers:{...cors,"Content-Type":"application/json"}});
    }
    return fail("Casper's move was not accepted by the server",409);
  }
  return new Response(JSON.stringify({move:chosen,source:"server",strategySamples:memory?.length||0,table:committed}),{
    headers:{...cors,"Content-Type":"application/json"}
  });
});
