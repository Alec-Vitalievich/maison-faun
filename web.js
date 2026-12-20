const $ = id => document.getElementById(id);
const {repo,bundle,file} = document.body.dataset;
const source = 'https://raw.githubusercontent.com/Alec-Vitalievich/'+repo+'/gh-pages/source.json';
const prefix = 'https://github.com/Alec-Vitalievich/'+repo+'/releases/download/';
$('address').textContent=source;
$('copy').onclick=async()=>{
  try { await navigator.clipboard.writeText(source); $('copy').textContent='Copied'; }
  catch { window.getSelection().selectAllChildren($('address')); $('copy').textContent='Select Copy from the menu'; }
};
$('bari').href='ashell://'+encodeURIComponent('baristore open source '+source);
async function check(){
  try {
    const response=await fetch(source,{cache:'no-store'});
    if(!response.ok) throw Error();
    const feed=await response.json();
    if(!feed.apps.length) return;
    const v=feed.apps.find(a=>a.bundleIdentifier===bundle).versions[0];
    if(!/^\d+\.\d+\.\d+$/.test(v.version)||v.downloadURL!==prefix+'v'+v.version+'/'+file||!(v.size>0))throw Error();
    $('status').textContent='Version '+v.version+' · '+(v.size/1048576).toFixed(1)+' MB. Open in BariStore to review the source and confirm installation.';
    $('bari').href='ashell://'+encodeURIComponent('baristore open sourceapp '+source+' '+bundle);
    $('bari').textContent='Open in BariStore →';
    $('ipa').href=v.downloadURL;
    $('ipa').hidden=false;
    $('build').hidden=true;
  } catch {
    $('status').textContent='The release feed is unavailable. Check GitHub Releases for a published IPA or build from source.';
    $('bari').href='https://github.com/Alec-Vitalievich/'+repo+'/releases';
    $('bari').textContent='GitHub Releases →';
  }
}
check();
if($('size')){
  let row=1;
  function draw(){
    const n=[80,84,88][$('size').selectedIndex];
    $('count').textContent=row;
    $('cue').textContent=['Cast on '+n+' stitches.','Knit 2, purl 2. Repeat '+n/4+' times.','Knit all '+n+' stitches.','Purl all '+n+' stitches.'][row-1];
    $('prev').disabled=row===1;
    $('next').textContent=row===4?'↺':'+';
    $('next').ariaLabel=row===4?'Start over':'Next row';
  }
  $('size').onchange=draw;
  $('prev').onclick=()=>{row=Math.max(1,row-1);draw()};
  $('next').onclick=()=>{row=row%4+1;draw()};
  draw();
}else{
  const poses=[['Butterfly','butterfly'],['Overhead reach','reach'],['Shoulder stretch','shoulder']];
  let move=0,left=10000,until=0,timer;
  function draw(){
    $('pose').src=poses[move][1]+'.png';
    $('pose').alt=$('cue').textContent=poses[move][0];
    $('count').textContent='0:'+String(Math.ceil(left/1000)).padStart(2,'0');
    $('position').textContent='Move '+(move+1)+' / 3';
    $('start').textContent=timer?'Pause':!left?'Replay':left<10000?'Resume':'Start timer';
  }
  function stop(){clearInterval(timer);timer=null}
  function select(index){stop();move=(index+3)%3;left=10000;draw()}
  $('prev').onclick=()=>select(move-1);
  $('next').onclick=()=>select(move+1);
  function tick(){
    left=Math.max(0,until-Date.now());
    if(!left){
      if(move<2){move++;until+=10000;left=Math.max(0,until-Date.now())}
      else stop();
    }
    draw();
  }
  $('start').onclick=()=>{
    if(timer){tick();stop()}
    else{if(!left)select(0);until=Date.now()+left;timer=setInterval(tick,200)}
    draw();
  };
  draw();
}
