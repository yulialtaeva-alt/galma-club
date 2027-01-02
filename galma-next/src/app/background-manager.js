const image=()=>document.getElementById("galma-hall-background-image");
const landscape=window.matchMedia("(orientation: landscape) and (min-width: 768px)");
function render(){const target=image();if(!target)return;const source=landscape.matches?target.dataset.landscape:target.dataset.portrait;if(source&&target.getAttribute("src")!==source)target.setAttribute("src",source)}
if(typeof landscape.addEventListener==="function")landscape.addEventListener("change",render);else landscape.addListener(render);
export const BackgroundManager=Object.freeze({
 showAuth(){document.body.classList.remove("is-club");render()},
 showClub(){document.body.classList.add("is-club");render()}
});
