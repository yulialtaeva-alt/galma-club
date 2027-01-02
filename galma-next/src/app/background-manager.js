const image=()=>document.getElementById("galma-hall-background-image");
const landscape=window.matchMedia("(orientation: landscape) and (min-width: 768px)");
function render(){
 const target=image();
 if(target){
  const source=landscape.matches?target.dataset.landscape:target.dataset.portrait;
  if(source&&target.getAttribute("src")!==source)target.setAttribute("src",source);
 }
 const auth=document.getElementById("galma-auth-background-image");
 if(auth&&!document.body.classList.contains("is-club")&&auth.getAttribute("src")!=="../hall.webp")auth.setAttribute("src","../hall.webp");
}
if(typeof landscape.addEventListener==="function")landscape.addEventListener("change",render);else landscape.addListener(render);
window.addEventListener("orientationchange",()=>setTimeout(render,200));
export const BackgroundManager=Object.freeze({
 showAuth(){document.body.classList.remove("is-club");render()},
 showClub(){document.body.classList.add("is-club");render()}
});
