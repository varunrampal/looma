'use server';
import {identity,auth} from '@/lib/auth';
import {tenant} from '@/lib/db';
import {businesses,leads,members,activity} from '@/lib/schema';
import {leadInput,label,uuid,revision,stages,quoteToCents} from '@/lib/crm';
import {and,eq,sql} from 'drizzle-orm';
import {z} from 'zod';
import {revalidatePath} from 'next/cache';
import {timeZones} from '@/lib/experience';
import {redirect} from 'next/navigation';
import type {NodePgDatabase} from 'drizzle-orm/node-postgres';
type Tx=Parameters<Parameters<NodePgDatabase['transaction']>[0]>[0];
async function role(tx:Tx,bid:string,actor:string){const [b]=await tx.select().from(businesses).where(eq(businesses.id,bid));if(!b)throw new Error('Company unavailable');if(b.ownerId===actor)return 'owner';const [m]=await tx.select().from(members).where(and(eq(members.businessId,bid),eq(members.userId,actor)));if(!m)throw new Error('Company unavailable');return m.role;}
function safeError(e:unknown){if(e instanceof z.ZodError)return e.issues[0]?.message||'Invalid input';if(e instanceof Error&&['Company unavailable','Owner permission required','Lead changed or unavailable. Refresh and try again.','Cannot add yourself','Archived leads must be restored before editing'].includes(e.message))return e.message;const error=e as {code?:unknown;cause?:{code?:unknown}}|null;
const code=error?.cause?.code??error?.code;
if(code==='P0031')return 'Company access is restricted. Contact Looma to reactivate.';if(code==='P0032')return 'Your company limit has been reached.';
console.error('CRM operation failed',e instanceof Error?e.name:'unknown','SQLSTATE:',typeof code==='string'&&/^[0-9A-Z]{5}$/.test(code)?code:'unavailable');return 'Operation failed. Check permissions or refresh and try again.';}
async function mutate(fn:(tx:Tx,actor:string)=>Promise<void>){const u=await identity();if(!u)return {ok:false as const,error:'Sign in again'};try{await tenant(u.id,tx=>fn(tx,u.id));revalidatePath('/dashboard');return {ok:true as const};}catch(e){return {ok:false as const,error:safeError(e)};}}
export async function createBusiness(form:FormData){return mutate(async(tx,actor)=>{await tx.insert(businesses).values({name:label.parse(form.get('name')),ownerId:actor});});}
export async function saveLead(form:FormData){return mutate(async(tx,actor)=>{const {quote,followUp,...data}=leadInput.parse(Object.fromEntries(form));await role(tx,data.businessId,actor);const values={...data,quoteCents:quoteToCents(quote),followUp:followUp||null};const id=form.get('id');if(!id){
 // Explicit column list: Drizzle's default INSERT can include protected columns even when DEFAULT is used.
 await tx.execute(sql`INSERT INTO looma.leads
 (business_id,name,service,email,phone,address,priority,quote_cents,currency,follow_up,notes,stage)
 VALUES (${values.businessId},${values.name},${values.service},${values.email},${values.phone},${values.address},${values.priority},${values.quoteCents},${values.currency},${values.followUp},${values.notes},${values.stage})`);
 return;
}const {businessId,...patch}=values;const [row]=await tx.update(leads).set(patch).where(and(eq(leads.id,uuid.parse(id)),eq(leads.businessId,businessId),eq(leads.revision,revision.parse(form.get('revision'))),sql`${leads.archivedAt} is null`)).returning({id:leads.id});if(!row)throw new Error('Lead changed or unavailable. Refresh and try again.');});}
export async function moveLead(form:FormData){return mutate(async(tx,actor)=>{const bid=uuid.parse(form.get('businessId'));await role(tx,bid,actor);const [row]=await tx.update(leads).set({stage:z.enum(stages).parse(form.get('stage'))}).where(and(eq(leads.businessId,bid),eq(leads.id,uuid.parse(form.get('id'))),eq(leads.revision,revision.parse(form.get('revision'))),sql`${leads.archivedAt} is null`)).returning({id:leads.id});if(!row)throw new Error('Lead changed or unavailable. Refresh and try again.');});}
export async function archiveLead(form:FormData){return mutate(async(tx,actor)=>{const bid=uuid.parse(form.get('businessId'));if(await role(tx,bid,actor)!=='owner')throw new Error('Owner permission required');const restore=z.enum(['yes','no']).parse(form.get('restore'))==='yes';const [row]=await tx.update(leads).set({archivedAt:restore?null:new Date()}).where(and(eq(leads.businessId,bid),eq(leads.id,uuid.parse(form.get('id'))),eq(leads.revision,revision.parse(form.get('revision'))),restore?sql`${leads.archivedAt} is not null`:sql`${leads.archivedAt} is null`)).returning({id:leads.id});if(!row)throw new Error('Lead changed or unavailable. Refresh and try again.');});}
export async function setMember(form:FormData){return mutate(async(tx,actor)=>{const bid=uuid.parse(form.get('businessId'));if(await role(tx,bid,actor)!=='owner')throw new Error('Owner permission required');const userId=z.string().trim().min(1).max(200).parse(form.get('userId'));if(userId===actor)throw new Error('Cannot add yourself');const access=z.enum(['staff','manager','remove']).parse(form.get('role'));if(access==='remove')await tx.delete(members).where(and(eq(members.businessId,bid),eq(members.userId,userId)));else await tx.update(members).set({role:access}).where(and(eq(members.businessId,bid),eq(members.userId,userId)));});}
export async function getHistory(businessId:string,leadId:string){const u=await identity();if(!u)return {ok:false as const,error:'Sign in again'};try{const rows=await tenant(u.id,async tx=>{const bid=uuid.parse(businessId),id=uuid.parse(leadId);await role(tx,bid,u.id);return tx.select().from(activity).where(and(eq(activity.businessId,bid),eq(activity.leadId,id))).orderBy(sql`${activity.createdAt} desc`,sql`${activity.id} desc`).limit(100);});return {ok:true as const,rows:rows.map(r=>({...r,createdAt:r.createdAt.toISOString()}))};}catch(e){return {ok:false as const,error:safeError(e)};}}
export async function logout(){await auth().signOut();redirect('/login');}

export async function withdrawConsent(form:FormData){return mutate(async(tx,actor)=>{const bid=uuid.parse(form.get('businessId'));if(await role(tx,bid,actor)!=='owner')throw new Error('Owner permission required');await tx.execute(sql`select looma.withdraw_capture_consent(${bid}::uuid,${uuid.parse(form.get('id'))}::uuid,${z.enum(['contact','marketing']).parse(form.get('kind'))},${revision.parse(form.get('revision'))})`);});}

export async function reviewLead(form:FormData){return mutate(async(tx,actor)=>{
 const bid=uuid.parse(form.get('businessId')),id=uuid.parse(form.get('id'));await role(tx,bid,actor);
 const [lead]=await tx.select({id:leads.id}).from(leads).where(and(eq(leads.id,id),eq(leads.businessId,bid),sql`${leads.captureFormId} is not null and ${leads.archivedAt} is null`));
 if(!lead)throw new Error('Lead changed or unavailable. Refresh and try again.');
 await tx.execute(sql`insert into looma.lead_reviews(lead_id,reviewer_id) values (${id}::uuid,${actor}) on conflict (lead_id) do nothing`);
});}
export async function setTimezone(form:FormData){return mutate(async(tx,actor)=>{
 const bid=uuid.parse(form.get('businessId'));if(await role(tx,bid,actor)!=='owner')throw new Error('Owner permission required');
 await tx.update(businesses).set({timezone:z.enum(timeZones).parse(form.get('timezone'))}).where(eq(businesses.id,bid));
});}
export async function getConsentReceipt(businessId:string,leadId:string){
 const u=await identity();if(!u)return {ok:false as const,error:'Sign in again'};
 try{const receipt=await tenant(u.id,async tx=>{const bid=uuid.parse(businessId),id=uuid.parse(leadId);if(await role(tx,bid,u.id)!=='owner')throw new Error('Owner permission required');const result=await tx.execute(sql`select contact_consent,marketing_consent,contact_text,marketing_text,privacy_url,privacy_notice,to_char(created_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') as received from looma.capture_receipts where business_id=${bid}::uuid and lead_id=${id}::uuid`);return (result.rows[0]||null) as {contact_consent:boolean;marketing_consent:boolean;contact_text:string;marketing_text:string;privacy_url:string;privacy_notice:string|null;received:string}|null;});return {ok:true as const,receipt};}catch(e){return {ok:false as const,error:safeError(e)};}
}
