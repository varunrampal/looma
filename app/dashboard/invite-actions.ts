'use server';
import {identity} from '@/lib/auth';
import {tenant} from '@/lib/db';
import {businesses} from '@/lib/schema';
import {invitationMessage,deliverInvitation} from '@/lib/invite-mail';
import {eq,sql} from 'drizzle-orm';
import {z} from 'zod';
import {revalidatePath} from 'next/cache';
const uuid=z.string().uuid();
const err=(error:string)=>({ok:false as const,error});
export async function inviteStaff(form:FormData){
 const u=await identity();if(!u)return err('Sign in again');
 try{
  const bid=uuid.parse(form.get('businessId')),email=z.string().trim().email().max(254).parse(form.get('email')).toLowerCase(),role=z.enum(['staff','manager']).parse(form.get('role'));
  const message=await tenant(u.id,async tx=>{
   await tx.execute(sql`select set_config('looma.email',${u.email},true)`);
   const [b]=await tx.select().from(businesses).where(eq(businesses.id,bid));if(!b||b.ownerId!==u.id)throw new Error('Owner permission required');
   const message=invitationMessage(email,b.name,role);
   await tx.execute(sql`select looma.issue_invite(${bid}::uuid,${email},${role})`);return message;
  });
  const sent=await deliverInvitation(email,message);revalidatePath('/dashboard');return {ok:true as const,sent,mailto:message.mailto};
 }catch(e){const cause=(e as {cause?:{message?:string}})?.cause?.message;return err(['Wait one minute before resending','Daily invitation limit reached','Cannot invite yourself','Already a team member'].includes(cause||'')?cause!:'Could not create invitation. Check email and owner permissions.');}
}
export async function acceptInvitation(form:FormData){const u=await identity();if(!u)return err('Sign in again');try{await tenant(u.id,async tx=>{await tx.execute(sql`select set_config('looma.email',${u.email},true)`);await tx.execute(sql`select looma.accept_invite(${uuid.parse(form.get('inviteId'))}::uuid)`);});revalidatePath('/dashboard');return {ok:true as const};}catch{return err('Invitation unavailable, expired or already accepted. Check the signed-in email.');}}
export async function revokeInvitation(form:FormData){const u=await identity();if(!u)return err('Sign in again');try{await tenant(u.id,async tx=>{await tx.execute(sql`select looma.revoke_invite(${uuid.parse(form.get('inviteId'))}::uuid)`);});revalidatePath('/dashboard');return {ok:true as const};}catch{return err('Invitation unavailable or owner permission required.');}}
