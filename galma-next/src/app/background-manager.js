const image=document.getElementById("galma-app-bg-image");
if(!image)throw new Error("Galma background image element is missing");
const clubLandscape=window.matchMedia("(orientation: landscape) and (min-width: 768px)");
let mode="auth";
function render(){
  const source=mode==="club"
    ?(clubLandscape.matches?image.dataset.clubLandscapeSrc:image.dataset.clubPortraitSrc)
    :image.dataset.authSrc;
  if(source&&image.getAttribute("src")!==source)image.setAttribute("src",source);
}
if(typeof clubLandscape.addEventListener==="function")clubLandscape.addEventListener("change",render);
else clubLandscape.addListener(render);
render();
export const BackgroundManager=Object.freeze({
  showAuth(){mode="auth";document.body.classList.remove("is-club");render()},
  showClub(){mode="club";document.body.classList.add("is-club");render()}
});
