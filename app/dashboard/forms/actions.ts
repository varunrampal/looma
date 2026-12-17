'use server';
import {identity} from '@/lib/auth';
import {tenant} from '@/lib/db';
import {formServices,validId,validPrivacyUrl} from '@/lib/capture-helpers';
import {sql} from 'drizzle-orm';
import {revalidatePath} from 'next/cache';
export async function saveCaptureForm(fd:FormData){
 const u=await identity();if(!u)return {ok:false as const,error:'Sign in again.'};
 try{
  const val=(k:string,n:number)=>{const v=fd.get(k);if(typeof v!=='string'||v.length>n||v.includes('\0'))throw new Error('Invalid field');return v.trim();};
  const bid=val('businessId',36),fid=val('id',36),rev=Number(fd.get('revision')||0);if(!validId(bid)||(fid&&!validId(fid))||!Number.isSafeInteger(rev)||rev<0)throw new Error('Invalid form');
  const on=(k:string)=>fd.get(k)==='on';const title=val('title',120),description=val('description',500),color=val('color',7),privacyUrl=on('customPrivacy')?val('privacyUrl',500):'',privacyContact=val('privacyContact',254),services=formServices(val('services',2420));
  if(!title||!/^#[a-fA-F0-9]{6}$/.test(color)||!validPrivacyUrl(privacyUrl)||on('customPrivacy')&&!privacyUrl)return {ok:false as const,error:'Enter a title, colour and services. If using your own notice, enter a valid HTTPS link.'};
  if(on('published')&&!privacyUrl&&(!on('privacyApproved')||!/^\S+@[^\s@,<>]+\.[^\s@,<>]+$/.test(privacyContact)||/[<>,]/.test(privacyContact)))return {ok:false as const,error:'Confirm your public contact email and review the built-in privacy notice before publishing.'};
  const cfg={title,description,color,privacyUrl,privacyContact,privacyApproved:on('privacyApproved'),services,askPhone:on('askPhone'),askPostal:on('askPostal'),askTiming:on('askTiming'),askDetails:on('askDetails'),marketingOptIn:on('marketingOptIn'),published:on('published'),notifyOwner:on('notifyOwner'),acknowledge:on('acknowledge')};
  const id=await tenant(u.id,async tx=>{await tx.execute(sql`select set_config('looma.email',${u.email},true)`);const r=await tx.execute(sql`select looma.save_capture_form(${fid||null}::uuid,${bid}::uuid,${JSON.stringify(cfg)}::jsonb,${rev}) as id`);const id=String(r.rows[0]?.id);await tx.execute(sql`select looma.set_capture_color_override(${id}::uuid,${bid}::uuid,${on('colorOverride')})`);return id;});
  revalidatePath('/dashboard/forms');revalidatePath('/f/'+id);return {ok:true as const,id};
 }catch{return {ok:false as const,error:'Could not save form. Check your owner permissions, fields or refresh if it changed.'};}
}
