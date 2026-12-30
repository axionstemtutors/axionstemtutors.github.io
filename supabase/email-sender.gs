// Sends Axion's queued emails from the Gmail account that owns this script.
// Setup: paste into script.google.com, choose "setup" in the toolbar, click Run, allow access.
const SUPABASE_URL = 'https://fwrznpwvvkvliixqfiqt.supabase.co';
const PUBLIC_KEY = 'sb_publishable_Fdr3cQMzs1A0zQAn59KvSw_f0lG3Y7s';

function setup() {
  const props = PropertiesService.getScriptProperties();
  let secret = props.getProperty('SECRET');
  if (!secret) { secret = Utilities.getUuid() + Utilities.getUuid(); props.setProperty('SECRET', secret); }
  const hash = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, secret, Utilities.Charset.UTF_8)
    .map(b => ('0' + (b & 255).toString(16)).slice(-2)).join('');
  ScriptApp.getProjectTriggers().forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('sendQueued').timeBased().everyMinutes(5).create();
  Logger.log('Send this code to Claude: ' + hash);
}

function rpc(name, body) {
  const r = UrlFetchApp.fetch(SUPABASE_URL + '/rest/v1/rpc/' + name, {
    method: 'post', contentType: 'application/json', headers: { apikey: PUBLIC_KEY }, payload: JSON.stringify(body) });
  const text = r.getContentText();
  return text ? JSON.parse(text) : null;
}

function sendQueued() {
  const secret = PropertiesService.getScriptProperties().getProperty('SECRET');
  const list = rpc('email_batch', { p_secret: secret }) || [];
  list.slice(0, MailApp.getRemainingDailyQuota()).forEach(m => {
    MailApp.sendEmail({ to: m.to_email, subject: m.subject, body: m.body, name: 'Axion STEM Tutors' });
    rpc('email_sent', { p_secret: secret, p_ids: [m.id] });
  });
}
