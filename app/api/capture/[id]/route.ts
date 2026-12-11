import {NextResponse} from 'next/server';
import {publicForm,captureSubmit} from '@/lib/capture-db';
import {captureConfig,visitorIP,verifyChallenge,boundedJSON,hashCapture} from '@/lib/capture-security';
import {validateCapture,validId,fingerprintPayload} from '@/lib/capture-helpers';
import {notifyCapture} from '@/lib/capture-mail';
export const runtime='nodejs';
export const dynamic='force-dynamic';
export const maxDuration=30;
const reply=(status:number,message:string)=>NextResponse.json({message},{status,headers:{'Cache-Control':'no-store',...(status===429?{'Retry-After':'600'}:{})}});
export async function POST(request:Request,{params}:{params:Promise<{id:string}>}){
 const {id}=await params;if(!validId(id))return reply(404,'Form unavailable.');
 try{
  const cfg=captureConfig();if(request.headers.get('origin')!==cfg.origin.origin)return reply(403,'Open the hosted form to submit.');
  let input:unknown;try{input=await boundedJSON(request);}catch{return reply(400,'Invalid enquiry.');}
  const form=await publicForm(id);if(!form)return reply(404,'Form unavailable.');
  let validated;try{validated=validateCapture(input,form);}catch{return reply(400,'Check the fields and refresh if the form changed.');}
  const ip=visitorIP(request,cfg.testing);if(!await verifyChallenge(validated.token,ip,cfg))return reply(403,'Verification failed. Please complete the challenge again.');
  const p=validated.payload;
  const result=await captureSubmit(id,form.revision,p,hashCapture(cfg.hashKey,'ip',ip),hashCapture(cfg.hashKey,'dedup',fingerprintPayload(p)),hashCapture(cfg.hashKey,'email',p.email));
  if(result.status==='limited')return reply(429,'Too many enquiries. Please try again later.');
  if(result.status==='unavailable')return reply(409,'Form changed. Refresh and try again.');
  if(result.status==='invalid')return reply(400,'Check the enquiry fields.');
  if(result.status==='created')await notifyCapture(result,cfg.origin);
  // Do not expose IDs, recipients, or whether a previous enquiry matched.
  return reply(200,'Thank you. Your enquiry has been received.');
 }catch{console.error('Public capture request failed');return reply(503,'Enquiry service temporarily unavailable. Please try again.');}
}
