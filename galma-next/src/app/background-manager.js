const image=document.getElementById("galma-app-bg-image");
if(!image)throw new Error("Galma background image element is missing");
const compact=window.matchMedia("(max-width: 1100px)");
const portrait=window.matchMedia("(orientation: portrait)");
let mode="auth";
function render(){
  const source=mode==="club"
    ?(compact.matches?(portrait.matches?image.dataset.clubPortraitSrc:image.dataset.clubLandscapeSrc):image.dataset.authSrc)
    :image.dataset.authSrc;
  if(source&&image.getAttribute("src")!==source)image.setAttribute("src",source);
}
function listen(query){
  if(typeof query.addEventListener==="function")query.addEventListener("change",render);
  else query.addListener(render);
}
listen(compact);
listen(portrait);
render();
export const BackgroundManager=Object.freeze({
  showAuth(){mode="auth";document.body.classList.remove("is-club");render()},
  showClub(){mode="club";document.body.classList.add("is-club");render()}
});
