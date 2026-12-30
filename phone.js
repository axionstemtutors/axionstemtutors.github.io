// Shows a phone number as 571-623-7842 while it is typed.
function dashPhone(input){
  input.addEventListener('input',()=>{
    let d=input.value.replace(/\D/g,'');
    if(d.length===11&&d[0]==='1')d=d.slice(1);
    d=d.slice(0,10);
    input.value=[d.slice(0,3),d.slice(3,6),d.slice(6)].filter(Boolean).join('-');
  });
}
