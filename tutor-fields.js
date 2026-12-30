// Application helpers shared by signup.html and application.html.
const MAXWORDS=200,MINWHY=40,MINSUBJ=25;
const WHY_LABEL='What qualities would you bring to Axion that would help students grow?';
const QUESTIONS={
 'Math':'A 3rd grader says 1/8 is bigger than 1/4 because 8 is bigger than 4. How would you help them see why that is not right?',
 'Science':'A 4th grader says plants get their food from the soil. How would you help them understand how plants really get food?',
 'Computer science':'How would you explain what an algorithm is to a 3rd grader?'
};
const words=(t)=>(t.trim().match(/\S+/g)||[]).length;
function counter(area,min){
  const c=document.createElement('p');c.className='note';area.after(c);
  const update=()=>{const n=words(area.value);c.textContent=n+' / '+MAXWORDS+' words'+(n>MAXWORDS?' (too long)':n<min?' (at least '+min+', '+(min-n)+' more needed)':'');};
  area.addEventListener('input',update);update();
}
function buildQuestions(box){
  Object.entries(QUESTIONS).forEach(([subject,text])=>{
    const wrap=document.createElement('div');wrap.dataset.subject=subject;wrap.hidden=true;
    const id='q_'+subject.replace(/ /g,'_');
    const lab=document.createElement('label');lab.htmlFor=id;lab.textContent=subject+': '+text;
    const ta=document.createElement('textarea');ta.id=id;ta.maxLength=2000;
    wrap.appendChild(lab);wrap.appendChild(ta);box.appendChild(wrap);counter(ta,MINSUBJ);
  });
}
const checked=(name)=>Array.from(document.querySelectorAll('input[name='+name+']:checked')).map(b=>b.value);
function showQuestions(){
  const chosen=checked('subj');
  Array.from(document.getElementById('questions').children).forEach(d=>{d.hidden=!chosen.includes(d.dataset.subject);});
  document.getElementById('langbox').hidden=!chosen.includes('Computer science');
}
// Returns {error} or {row}.
function readApplication(){
  const val=(id)=>document.getElementById(id).value.trim();
  const subjects=checked('subj'),school=val('school'),why=val('why'),times=val('times'),city=val('city'),state=val('state').toUpperCase();
  if(!subjects.length)return {error:'Please choose at least one subject.'};
  if(school.length<2)return {error:'Please enter your high school.'};
  if(city.length<2||!/^[A-Z]{2}$/.test(state))return {error:'Please enter your high school\u2019s city and two-letter state.'};
  if(words(why)<MINWHY||words(why)>MAXWORDS)return {error:'Please answer the question about your qualities in '+MINWHY+' to '+MAXWORDS+' words.'};
  const answers={};
  for(const q of document.getElementById('questions').children){
    const k=q.dataset.subject;if(!subjects.includes(k))continue;
    const v=q.querySelector('textarea').value.trim();
    if(words(v)<MINSUBJ||words(v)>MAXWORDS)return {error:'Please answer the '+k+' question in '+MINSUBJ+' to '+MAXWORDS+' words.'};
    answers[k]=v;
  }
  if(!times)return {error:'Please tell us when you are free for an interview.'};
  const cs=subjects.includes('Computer science');
  return {row:{high_school:school,school_city:city,school_state:state,subjects,why,answers,interview_times:times,
    languages:cs?checked('lang'):[],other_languages:cs?val('otherlang'):''}};
}
