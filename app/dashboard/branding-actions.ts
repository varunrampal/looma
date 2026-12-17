'use server';
import {identity} from '@/lib/auth';
import {tenant} from '@/lib/db';
import {sql} from 'drizzle-orm';
import {revalidatePath} from 'next/cache';
import {validId} from '@/lib/capture-helpers';
export async function saveBusinessBranding(fd:FormData){
 const u=await identity();if(!u)return {ok:false as const,error:'Sign in again.'};
 const get=(k:string,n:number)=>{const v=fd.get(k);if(typeof v!=='string'||v.length>n||v.includes('\0'))throw new Error('Invalid branding');return v.trim();};
 try{
  const businessId=get('businessId',36),displayName=get('displayName',120),logoData=get('logoData',700000),brandColor=get('brandColor',7),theme=get('theme',10);
  if(!validId(businessId)||!/^#[0-9a-fA-F]{6}$/.test(brandColor)||!['clean','soft','bold'].includes(theme)||logoData&&!/^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/]+=*$/.test(logoData))return {ok:false as const,error:'Check the name, color, theme and logo file.'};
  await tenant(u.id,async tx=>{await tx.execute(sql`select set_config('looma.email',${u.email},true)`);await tx.execute(sql`select looma.save_business_branding(${businessId}::uuid,${JSON.stringify({displayName,logoData,brandColor,theme})}::jsonb)`);});
  revalidatePath('/dashboard/settings');revalidatePath('/dashboard/forms');revalidatePath('/f/[id]','page');return {ok:true as const};
 }catch{return {ok:false as const,error:'Could not save branding. Check owner access and try again.'};}
}
