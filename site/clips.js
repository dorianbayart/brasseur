// Vidéos : une seule joue à la fois, celle qui est à l'écran, sans le son. Avec « réduire les animations »,
// aucune ne part seule : le bouton la lance. Sans JavaScript, les contrôles du navigateur restent.
const calm = matchMedia("(prefers-reduced-motion: reduce)");
const clips = [...document.querySelectorAll("video[data-clip]")];
const held = new Set(); // mises en pause par le visiteur : elles ne repartent plus seules

function play(video) {
  for (const other of clips) if (other !== video) other.pause();
  video.play().catch(() => {});
}

const watcher = new IntersectionObserver((entries) => {
  for (const { target: video, isIntersecting } of entries) {
    if (!isIntersecting) video.pause();
    else if (!calm.matches && !held.has(video)) play(video);
  }
}, { threshold: 0.6 });

for (const video of clips) {
  const button = video.parentElement.querySelector("button.clip-toggle");
  video.controls = false;
  button.hidden = false;
  const show = () => {
    button.dataset.state = video.paused ? "paused" : "playing";
    button.setAttribute("aria-label", video.paused ? button.dataset.play : button.dataset.pause);
  };
  video.addEventListener("play", show);
  video.addEventListener("pause", show);
  show();
  button.addEventListener("click", () => {
    if (video.paused) { held.delete(video); play(video); }
    else { held.add(video); video.pause(); }
  });
  watcher.observe(video);
}
