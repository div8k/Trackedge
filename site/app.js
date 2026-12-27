const SITE_CONFIG = {
  GITHUB_REPO_URL: "https://github.com/div8k/Trackedge",
  LATEST_RELEASE_URL: "https://github.com/div8k/Trackedge/releases/latest",
  DEMO_VIDEO_URL: "assets/demo.mp4",
  DEMO_VIDEO_POSTER: "assets/demo-poster.jpg",
  DEMO_CAPTIONS: "assets/demo.vtt",
  PREVIEW_URL: "", // Optional separate silent loop. Defaults to the full movie.
  VERSION: "v1.0.0",
  MIN_MACOS: "macOS 13.0+",
  SHA256_PLACEHOLDER: "", // Use only the published ZIP's SHA-256.
  ISSUES_URL: "https://github.com/div8k/Trackedge/issues",
  MEASURED_FOOTPRINT: ""
};

const cfg = SITE_CONFIG, $ = s => document.querySelector(s), all = s => [...document.querySelectorAll(s)];
all("[data-repo]").forEach(a => a.href = cfg.GITHUB_REPO_URL + a.dataset.repo);
all("[data-release]").forEach(a => a.href = cfg.LATEST_RELEASE_URL);
all("[data-issues]").forEach(a => a.href = cfg.ISSUES_URL);
$("[data-os]").textContent = cfg.MIN_MACOS;
if (cfg.MEASURED_FOOTPRINT) $("#metrics").textContent = cfg.MEASURED_FOOTPRINT;
const zip = "Trackedge-" + cfg.VERSION + ".zip";
$("#archive").textContent = zip;
$("#verify").textContent = "cd ~/Downloads && shasum -a 256 " + zip;
$("#hash").textContent = /^[a-f0-9]{64}$/i.test(cfg.SHA256_PLACEHOLDER)
  ? "SHA-256 " + cfg.SHA256_PLACEHOLDER : "Use SHA256SUMS.txt from the same release.";
$("#clone").textContent = "git clone " + cfg.GITHUB_REPO_URL + ".git Trackedge\ncd Trackedge\nswift test\nopen Trackedge.xcodeproj";
function bar() { $("header").classList.toggle("raised", scrollY > 0); }
addEventListener("scroll", bar, {passive:true});
bar();

const dialog = $("dialog"), full = $("#full"), loop = $("#loop"), motion = matchMedia("(prefers-reduced-motion: reduce)");
let paused = motion.matches, visible = false;
function sync() {
  if (paused || !visible || dialog.open || document.hidden) loop.pause();
  else loop.play().catch(() => { if (visible && !dialog.open && !document.hidden) { paused = true; label(); } });
  label();
}
function label() {
  $("#pause").textContent = paused ? "▶" : "Ⅱ";
  $("#pause").setAttribute("aria-label", paused ? "Play preview" : "Pause preview");
}
loop.onerror = () => {
  loop.hidden = $(".transport").hidden = true;
  $(".fallback").hidden = false;
};
loop.muted = true;
loop.poster = full.poster = cfg.DEMO_VIDEO_POSTER;
loop.src = cfg.PREVIEW_URL || cfg.DEMO_VIDEO_URL;
full.src = cfg.DEMO_VIDEO_URL;
const captions = document.createElement("track");
Object.assign(captions,{kind:"captions",label:"English",srclang:"en",src:cfg.DEMO_CAPTIONS});
full.append(captions);
loop.onloadedmetadata = () => {
  if (!cfg.PREVIEW_URL && isFinite(loop.duration)) $("#duration").textContent = "· " + Math.round(loop.duration) + "s";
};
new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; sync(); }).observe(loop);
motion.onchange = () => { paused = motion.matches; sync(); };
document.addEventListener("visibilitychange", sync);
$("#pause").onclick = () => { paused = !paused; sync(); };
$("#play").onclick = () => {
  dialog.showModal();
  sync();
  full.currentTime = 0;
  full.play().catch(() => {});
};
dialog.onclose = () => { full.pause(); $("#play").focus({preventScroll:true}); sync(); };
dialog.onclick = e => { if (e.target === dialog) dialog.close(); };

const defaults = {Left:"Brightness",Right:"Volume",Top:"Keyboard light",Bottom:"Media"};
const roles = {
  Volume:"Adjust system volume in 16 steps. Hold ⇧⌥ for quarter steps where supported.",
  Brightness:"Adjust the built-in display. Swap sides or move this control to any edge.",
  "Keyboard light":"Adjust keyboard backlight. This option hides when no compatible backlight is detected.",
  Media:"Swipe once for previous or next. Enable double-tap for Play/Pause. The Music launch guard checks for a likely player.",
  Off:"This edge has no assigned gesture. Corner shortcuts remain independent."
};
const selected = {...defaults};
const zones = {Center:[84,55,432,280],Left:[0,97.5,36,237.9],Right:[564,97.5,36,237.9],
  Top:[84,0,432,23.4],Bottom:[84,366.6,432,23.4],
  "Top left":[0,0,84,54.6],"Top right":[516,0,84,54.6],
  "Bottom left":[0,335.4,84,54.6],"Bottom right":[516,335.4,84,54.6]};
const svg = tag => document.createElementNS("http://www.w3.org/2000/svg",tag);
const groups = {}, pickers = {};
function highlight(key) {
  for (const [name,g] of Object.entries(groups)) {
    g.classList.toggle("active",name===key);
    g.setAttribute("aria-pressed",name===key);
  }
  const action = selected[key];
  $("#explain").textContent = action ? key+" · "+ action +". "+roles[action] :
    key==="Center" ? "Center · Point, click, scroll and use your usual multi-finger gestures." :
      key+" corner · Double-tap for a shortcut or system action. Corners start disabled.";
}
function refresh(key) {
  for (const [edge,select] of Object.entries(pickers)) {
    select.value = selected[edge];
    groups[edge].setAttribute("aria-label",edge+" edge, "+selected[edge]);
    groups[edge].lastChild.textContent = selected[edge];
  }
  highlight(key);
}
for (const [key,box] of Object.entries(zones)) {
  const [x,y,w,h] = box, g = svg("g"), r = svg("rect"), t = svg("text");
  const vertical = w===36, corner = w===84;
  groups[key]=g;
  g.dataset.key=key;
  g.setAttribute("role","button");
  g.setAttribute("tabindex","0");
  g.setAttribute("aria-label",corner?key+" corner, disabled by default":key);
  for (const [attr,v] of Object.entries({x:x+2,y:y+2,width:w-4,height:h-4,rx:corner?19:10})) r.setAttribute(attr,v);
  t.setAttribute("transform","translate("+(x+w/2)+" "+(y+h/2)+") rotate("+(vertical?-90:0)+")");
  t.textContent = corner ? "×2" : "Point & scroll";
  g.append(r,t);
  g.onpointerenter = g.onfocus = g.onclick = () => highlight(key);
  g.onkeydown = e => { if ([" ","Enter"].includes(e.key)) { e.preventDefault(); highlight(key); } };
  $("#zones").append(g);
  if (!selected[key]) continue;
  const l=document.createElement("label"), select=document.createElement("select");
  pickers[key]=select;
  l.append(key,select);
  for (const role of Object.keys(roles)) select.add(new Option(role,role));
  select.onchange = () => { selected[key]=select.value; refresh(key); };
  select.onfocus = () => highlight(key);
  $("#assignments").append(l);
}
$("#swap").onclick = () => { [selected.Left,selected.Right]=[selected.Right,selected.Left]; refresh("Left"); };
$("#reset").onclick = () => { Object.assign(selected,defaults); refresh("Right"); };
refresh("Right");

const tabs = all('[role="tab"]');
tabs.forEach((tab,i) => {
  tab.onclick=()=> tabs.forEach(t=>{
    const active = t===tab;
    t.setAttribute("aria-selected",active);
    t.tabIndex=active?0:-1;
    document.getElementById(t.getAttribute("aria-controls")).hidden=!active;
  });
  tab.onkeydown=e=>{
    const next={ArrowLeft:1-i,ArrowRight:1-i,Home:0,End:1}[e.key];
    if(next===undefined)return;
    e.preventDefault();tabs[next].focus();tabs[next].click();
  };
});
for(const b of all("[data-copy]")){
  const original=b.textContent;
  let timer;
  b.setAttribute("aria-live","polite");
  b.onclick=async()=>{
    const id=b.dataset.copy;
    const text=id==="link"?location.href.split("#")[0]:document.getElementById(id).textContent;
    try { await navigator.clipboard.writeText(text); b.textContent="Copied"; }
    catch { window.prompt("Copy this text",text); }
    clearTimeout(timer);
    timer=setTimeout(()=>b.textContent=original,1600);
  };
}
