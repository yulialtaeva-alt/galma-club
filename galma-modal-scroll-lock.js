(function(){
 if(window.__galmaGlobalModalBackgroundLockV2)return;
 window.__galmaGlobalModalBackgroundLockV2=true;
 var startY=0;
 function activeModal(target){
  if(!(target instanceof Element))return null;
  var nodes=document.querySelectorAll('.modal-bg:not(.hidden),#mZebraWelcome,#mMademWelcome,#mMidnightWelcome,#mGrosWelcome,#mRybaPilaWelcome,#mCloakGiftWelcome,#galmaFirstRegistrationSalute,.chat-overlay:not(.hidden),body.galma-hq-open #mAdminPanel,body.galma-gambit-open #vClub.galma-gambit-open');
  for(var i=nodes.length-1;i>=0;i--)if(nodes[i].contains(target))return nodes[i];
  return null;
 }
 function canScroll(el){
  if(!el||el.scrollHeight<=el.clientHeight+1)return false;
  var oy=getComputedStyle(el).overflowY;
  return oy==='auto'||oy==='scroll';
 }
 function scrollArea(target,modal){
  var el=target instanceof Element?target:null;
  while(el){
   if(canScroll(el))return el;
   if(el===modal)break;
   el=el.parentElement;
  }
  return null;
 }
 function blocked(target,delta){
  var modal=activeModal(target);if(!modal||!delta)return false;
  var area=scrollArea(target,modal);
  /* No internal scroll area: keep the page behind the modal locked. */
  if(!area)return true;
  /* Positive delta moves content down; negative delta moves it up. */
  if(delta>0)return area.scrollTop+area.clientHeight>=area.scrollHeight-1;
  if(delta<0)return area.scrollTop<=0;
  return false;
 }
 document.addEventListener('touchstart',function(e){if(e.touches&&e.touches.length===1)startY=e.touches[0].clientY;},{capture:true,passive:true});
 document.addEventListener('touchmove',function(e){
  if(!e.cancelable||!e.touches||e.touches.length!==1)return;
  var delta=startY-e.touches[0].clientY;
  if(blocked(e.target,delta))e.preventDefault();
 },{capture:true,passive:false});
 document.addEventListener('wheel',function(e){
  if(blocked(e.target,e.deltaY))e.preventDefault();
 },{capture:true,passive:false});
})();
