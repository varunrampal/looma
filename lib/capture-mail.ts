import 'server-only';
import {captureMailResult,type SubmissionResult} from './capture-db';
export async function notifyCapture(result:SubmissionResult,origin:URL){
 if(!result.receiptId)return;const id=result.receiptId;
 const tasks=([['owner',result.ownerEmail],['customer',result.customerEmail]] as const).map(async ([kind,to])=>{
 if(!to)return;let outcome:'sent'|'failed'|'skipped'='skipped';const key=process.env.RESEND_API_KEY,from=process.env.INVITE_FROM_EMAIL;
 if(key&&from){try{const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:`Bearer ${key}`,'Content-Type':'application/json','Idempotency-Key':`capture/${id}/${kind}`},body:JSON.stringify({from,to:[to],subject:kind==='owner'?'New Looma enquiry':'We received your enquiry',text:kind==='owner'?`A new enquiry is available in Looma. Sign in at ${new URL('/dashboard',origin).href} to review it.`:'Your enquiry was received. The business may contact you about your request. If you did not submit an enquiry, you can ignore this message.'}),signal:AbortSignal.timeout(8000)});outcome=r.ok?'sent':'failed';}catch{outcome='failed';}}
 try{await captureMailResult(id,kind,outcome);}catch{console.error('Capture mail status update failed');}
 });await Promise.all(tasks);
}
